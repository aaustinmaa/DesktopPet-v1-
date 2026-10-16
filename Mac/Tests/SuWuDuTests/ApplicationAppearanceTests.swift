import AppKit
import Testing
@testable import SuWuDu

@MainActor struct ApplicationAppearanceTests {
    @Test func bothIconsHaveTransparentMarginsAndRoundedCorners() throws {
        for icon in ApplicationIcon.allCases {
            let image = try icon.image()
            let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
            #expect(bitmap.pixelsWide == 1024)
            #expect(bitmap.pixelsHigh == 1024)
            for (x, y) in [(0, 0), (50, 512), (512, 50), (1023, 512), (512, 1023), (105, 105), (918, 918)] {
                #expect(try #require(bitmap.colorAt(x: x, y: y)).alphaComponent == 0)
            }
            #expect(try #require(bitmap.colorAt(x: 512, y: 512)).alphaComponent > 0.99)
        }
    }

    @Test func appFileNameFollowsIconAndDoesNotNeedToFollowThePet() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        #expect(ApplicationAppearance.destination(for: .shenqing, source: fixture.app).lastPathComponent == "沈青.app")
        #expect(ApplicationAppearance.destination(for: .suwudu, source: fixture.app).lastPathComponent == "苏无度.app")
        #expect(ApplicationAppearance.needsRestart(for: .shenqing, source: fixture.app))
        #expect(!ApplicationAppearance.needsRestart(for: .shenqing, source: fixture.root.appendingPathComponent("沈青.app", isDirectory: true)))
    }

    @Test func realFinderIconAndRenamePreserveSignedContents() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try runCodeSign(["--force", "--sign", "-", fixture.app.path])
        try runCodeSign(["--verify", "--strict", fixture.app.path])
        let executable = try Data(contentsOf: fixture.app.appendingPathComponent("Contents/MacOS/Probe"))
        let info = try Data(contentsOf: fixture.app.appendingPathComponent("Contents/Info.plist"))
        let seal = try Data(contentsOf: fixture.app.appendingPathComponent("Contents/_CodeSignature/CodeResources"))
        let request = fixture.request(.shenqing)
        _ = try ApplicationAppearance.perform(request, image: ApplicationIcon.shenqing.image())
        #expect(!FileManager.default.fileExists(atPath: fixture.app.path))
        #expect(FileManager.default.fileExists(atPath: request.destination.appendingPathComponent("Icon\r").path))
        #expect(try Data(contentsOf: request.destination.appendingPathComponent("Contents/MacOS/Probe")) == executable)
        #expect(try Data(contentsOf: request.destination.appendingPathComponent("Contents/Info.plist")) == info)
        #expect(try Data(contentsOf: request.destination.appendingPathComponent("Contents/_CodeSignature/CodeResources")) == seal)
        // Finder metadata is intentionally outside the sealed Contents. --strict
        // additionally rejects custom-icon resource forks; normal seal validation passes.
        try runCodeSign(["--verify", "--deep", request.destination.path])
        #expect(FileManager.default.displayName(atPath: request.destination.path).hasPrefix("沈青"))
    }

    @Test func anExistingDestinationIsNeverOverwrittenOrMovedInto() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let request = fixture.request(.shenqing)
        try FileManager.default.createDirectory(at: request.destination, withIntermediateDirectories: true)
        let marker = request.destination.appendingPathComponent("keep.txt")
        try Data("keep".utf8).write(to: marker)
        #expect(throws: (any Error).self) {
            try ApplicationAppearance.perform(request, image: NSImage(size: NSSize(width: 16, height: 16)))
        }
        #expect(try String(contentsOf: marker, encoding: .utf8) == "keep")
        #expect(FileManager.default.fileExists(atPath: fixture.app.path))
        #expect(!FileManager.default.fileExists(atPath: request.destination.appendingPathComponent(fixture.app.lastPathComponent).path))
    }

    @Test func aParentAliasIsAllowedButAnAppSymlinkIsNot() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let alias = fixture.root.appendingPathComponent("ParentAlias", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: fixture.root)
        try ApplicationAppearance.validate(icon: .shenqing, source: alias.appendingPathComponent("Original.app", isDirectory: true))
        let linkedApp = fixture.root.appendingPathComponent("Linked.app", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: linkedApp, withDestinationURL: fixture.app)
        #expect(throws: (any Error).self) { try ApplicationAppearance.validate(icon: .shenqing, source: linkedApp) }
    }

    @Test func aFinderIconFailureRollsBackTheFileName() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let request = fixture.request(.shenqing)
        #expect(throws: (any Error).self) {
            try ApplicationAppearance.perform(request, image: NSImage(size: NSSize(width: 16, height: 16)), setIcon: { _, _ in false })
        }
        #expect(FileManager.default.fileExists(atPath: fixture.app.path))
        #expect(!FileManager.default.fileExists(atPath: request.destination.path))
    }

    @Test func aFailedRelaunchCanRestoreTheOriginalNameAndIcon() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let request = fixture.request(.shenqing)
        let applied = try ApplicationAppearance.perform(request, image: ApplicationIcon.shenqing.image())
        try applied.rollback()
        #expect(FileManager.default.fileExists(atPath: fixture.app.path))
        #expect(!FileManager.default.fileExists(atPath: request.destination.path))
    }

    @Test func preparedJobContainsTheRenderedIconAndCanBeDiscarded() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let request = try ApplicationAppearance.prepare(icon: .shenqing, previousIcon: "suwudu", stateDirectory: fixture.root, source: fixture.app)
        let decoded = try JSONDecoder().decode(ApplicationAppearance.Request.self, from: Data(contentsOf: request.file))
        #expect(decoded.previousIcon == "suwudu")
        #expect(decoded.destination.lastPathComponent == "沈青.app")
        #expect(NSImage(contentsOf: request.imageFile)?.isValid == true)
        ApplicationAppearance.discard(request)
        #expect(!FileManager.default.fileExists(atPath: request.directory.path))
    }

    @Test func failureIsConsumedOnceAndRetainsThePreviousSelection() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let failure = ApplicationAppearance.Failure(selectedIcon: "shenqing", previousIcon: "suwudu", message: "切换失败")
        try JSONEncoder().encode(failure).write(to: fixture.root.appendingPathComponent("application-appearance-result.json"))
        let loaded = try #require(ApplicationAppearance.consumeFailure(in: fixture.root))
        #expect(loaded.selectedIcon == "shenqing")
        #expect(loaded.previousIcon == "suwudu")
        #expect(loaded.message == "切换失败")
        #expect(ApplicationAppearance.consumeFailure(in: fixture.root) == nil)
    }

    private func runCodeSign(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    @MainActor private struct Fixture {
        let root: URL
        var app: URL { root.appendingPathComponent("Original.app", isDirectory: true) }
        init() throws {
            root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
            let executable = app.appendingPathComponent("Contents/MacOS/Probe")
            try Data(contentsOf: URL(fileURLWithPath: "/usr/bin/true")).write(to: executable)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
            let info = ["CFBundleIdentifier": ApplicationAppearance.bundleIdentifier, "CFBundleName": "Original",
                        "CFBundleExecutable": "Probe", "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: app.appendingPathComponent("Contents/Info.plist"))
        }
        func request(_ icon: ApplicationIcon) -> ApplicationAppearance.Request {
            .init(source: app, destination: ApplicationAppearance.destination(for: icon, source: app), icon: icon,
                  parentPID: ProcessInfo.processInfo.processIdentifier, previousIcon: nil,
                  directory: root.appendingPathComponent(".appearance-change-fixture", isDirectory: true),
                  resultFile: root.appendingPathComponent("application-appearance-result.json"))
        }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }
}
