import AppKit
import Darwin

// Finder's custom icon and the .app directory name are outside the sealed
// Contents. Change them only after the running app has saved and exited.
@MainActor enum ApplicationAppearance {
    static let helperArgument = "--apply-application-appearance"
    static let relaunchArgument = "--appearance-helper-pid"
    static let bundleIdentifier = "com.suwudu.desktop-pet.mac"

    struct Request: Codable {
        var source: URL
        var destination: URL
        var icon: ApplicationIcon
        var parentPID: Int32
        var previousIcon: String?
        var directory: URL
        var resultFile: URL
        var file: URL { directory.appendingPathComponent("request.json") }
        var imageFile: URL { directory.appendingPathComponent("icon.png") }
    }

    struct Failure: Codable {
        var selectedIcon: String
        var previousIcon: String?
        var message: String
    }

    static func destination(for icon: ApplicationIcon, source: URL = Bundle.main.bundleURL) -> URL {
        source.deletingLastPathComponent().appendingPathComponent(icon.title + ".app", isDirectory: true)
    }

    static func needsRestart(for icon: ApplicationIcon, source: URL = Bundle.main.bundleURL) -> Bool {
        source.standardizedFileURL != destination(for: icon, source: source).standardizedFileURL
    }

    static func validate(icon: ApplicationIcon, source: URL = Bundle.main.bundleURL) throws {
        let files = FileManager.default
        guard source.pathExtension == "app", (try? source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
              Bundle(url: source)?.bundleIdentifier == bundleIdentifier else {
            throw AppError.message("请打开桌宠应用后再切换应用外观。")
        }
        guard files.isWritableFile(atPath: source.path), files.isWritableFile(atPath: source.deletingLastPathComponent().path) else {
            throw AppError.message("当前应用所在位置不能修改。请将应用移到你可写入的“应用程序”文件夹后再试。")
        }
        let target = destination(for: icon, source: source)
        guard target.standardizedFileURL == source.standardizedFileURL || !files.fileExists(atPath: target.path) else {
            throw AppError.message("这个文件夹里已经有“\(icon.title).app”，请先移走或重命名那个应用，再重新保存。")
        }
    }

    static func prepare(icon: ApplicationIcon, previousIcon: String?, stateDirectory: URL,
                        source: URL = Bundle.main.bundleURL) throws -> Request {
        try validate(icon: icon, source: source)
        let directory = stateDirectory.appendingPathComponent(".appearance-change-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let request = Request(source: source, destination: destination(for: icon, source: source), icon: icon,
                              parentPID: getpid(), previousIcon: previousIcon, directory: directory,
                              resultFile: stateDirectory.appendingPathComponent("application-appearance-result.json"))
        do {
            try icon.pngData().write(to: request.imageFile, options: .atomic)
            try JSONEncoder().encode(request).write(to: request.file, options: .atomic)
            return request
        } catch {
            discard(request)
            throw error
        }
    }

    static func discard(_ request: Request) {
        try? FileManager.default.removeItem(at: request.directory)
    }

    static func startHelper(_ request: Request) throws {
        guard let executable = Bundle.main.executableURL else { throw AppError.message("无法重新打开应用。") }
        let process = Process()
        process.executableURL = executable
        process.arguments = [helperArgument, request.file.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    struct Applied {
        var source: URL
        var destination: URL
        var originalIcon: NSImage?

        func rollback() throws {
            if source != destination { try FileManager.default.moveItem(at: destination, to: source) }
            guard NSWorkspace.shared.setIcon(originalIcon, forFile: source.path, options: []) else {
                throw AppError.message("应用名称已恢复，但旧图标未能恢复。")
            }
        }
    }

    static func perform(_ request: Request, image: NSImage,
                        setIcon: ((NSImage, URL) -> Bool)? = nil) throws -> Applied {
        try validate(icon: request.icon, source: request.source)
        guard request.destination == destination(for: request.icon, source: request.source) else {
            throw AppError.message("应用外观切换信息无效。")
        }
        let files = FileManager.default
        let hadCustomIcon = files.fileExists(atPath: request.source.appendingPathComponent("Icon\r").path)
        let oldIcon = hadCustomIcon ? NSWorkspace.shared.icon(forFile: request.source.path) : nil
        let changedName = request.source != request.destination
        if changedName { try files.moveItem(at: request.source, to: request.destination) }
        let applied = Applied(source: request.source, destination: request.destination, originalIcon: oldIcon)
        let succeeded = setIcon?(image, request.destination)
            ?? NSWorkspace.shared.setIcon(image, forFile: request.destination.path, options: [])
        guard succeeded else {
            try applied.rollback()
            throw AppError.message("Finder 未能保存新图标，应用名称已恢复，请重新保存后再试。")
        }
        return applied
    }

    static func consumeFailure(in directory: URL) -> Failure? {
        let file = directory.appendingPathComponent("application-appearance-result.json")
        guard let data = try? Data(contentsOf: file), let failure = try? JSONDecoder().decode(Failure.self, from: data) else { return nil }
        try? FileManager.default.removeItem(at: file)
        return failure
    }

    private static func reopen(_ url: URL) throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [relaunchArgument, String(getpid())]
        var finished = false
        var failure: Error?
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { application, error in
            DispatchQueue.main.async {
                failure = error ?? (application == nil ? AppError.message("无法重新打开应用。") : nil)
                finished = true
            }
        }
        let deadline = Date().addingTimeInterval(20)
        while !finished, Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        guard finished else { throw AppError.message("重新打开应用超时，请在 Finder 中打开应用。") }
        if let failure { throw failure }
    }

    static func runHelper(requestFile: URL) {
        guard let data = try? Data(contentsOf: requestFile),
              let request = try? JSONDecoder().decode(Request.self, from: data),
              request.source == Bundle.main.bundleURL,
              request.file == requestFile, request.directory.lastPathComponent.hasPrefix(".appearance-change-"),
              request.directory.deletingLastPathComponent() == request.resultFile.deletingLastPathComponent(),
              request.parentPID > 1, request.parentPID != getpid() else { return }
        defer { discard(request) }
        // A cancelled/failed termination must never rename a live app.
        let deadline = Date().addingTimeInterval(60)
        while kill(request.parentPID, 0) == 0 || errno == EPERM {
            guard Date() < deadline else { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        var applied: Applied?
        do {
            guard let image = NSImage(contentsOf: request.imageFile) else { throw AppError.message("无法读取新图标。") }
            applied = try perform(request, image: image)
            try reopen(request.destination)
        } catch {
            var message = "应用外观切换失败：\(error.localizedDescription)"
            if let applied {
                do { try applied.rollback() }
                catch { message += "\n恢复旧名称失败：\(error.localizedDescription)" }
            }
            let failure = Failure(selectedIcon: request.icon.rawValue, previousIcon: request.previousIcon, message: message)
            if let data = try? JSONEncoder().encode(failure) { try? data.write(to: request.resultFile, options: .atomic) }
            let fallback = FileManager.default.fileExists(atPath: request.source.path) ? request.source : request.destination
            try? reopen(fallback)
        }
    }
}
