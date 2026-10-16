import AppKit
import Testing
@testable import SuWuDu

struct ApplicationIconTests {
    @Test func availableIconsHaveStableValuesAndCharacterTitles() {
        #expect(ApplicationIcon.allCases.map(\.rawValue) == ["suwudu", "shenqing"])
        #expect(ApplicationIcon.allCases.map(\.id) == ["suwudu", "shenqing"])
        #expect(ApplicationIcon.allCases.map(\.title) == ["苏无度", "沈青"])
        #expect(ApplicationIcon(rawValue: "unknown") == nil)
    }

    @Test @MainActor func bundledIconsLoadWithoutChangingTheApplicationIcon() throws {
        for icon in ApplicationIcon.allCases {
            let image = try icon.image()
            #expect(image.isValid)
            #expect(image.size.width > 0)
            #expect(image.size.height > 0)
        }
    }

    @Test @MainActor func missingIconProducesAnActionableChineseError() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bundle")
        let contents = directory.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let info = ["CFBundleIdentifier": "test.missing-application-icon", "CFBundlePackageType": "BNDL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let bundle = try #require(Bundle(url: directory))
        #expect(ApplicationIcon.shenqing.resourceURL(in: bundle) == nil)
        do {
            _ = try ApplicationIcon.shenqing.image(in: bundle)
            Issue.record("缺少图标时应当报错。")
        } catch AppError.message(let message) {
            #expect(message.contains("沈青"))
            #expect(message.contains("图标"))
        } catch {
            Issue.record("应返回中文 AppError.message，实际为：\(error)")
        }
    }

    @Test func legacySettingsWithoutIconStillDecode() throws {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as? [String: Any])
        object.removeValue(forKey: "appIcon")
        let loaded = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(loaded.appIcon == nil)
        #expect((ApplicationIcon(rawValue: loaded.appIcon ?? "") ?? .suwudu) == .suwudu)
    }

    @Test func iconChoicePersistsIndependentlyOfTheCharacterSkin() throws {
        var settings = Settings()
        settings.skin = "suwudu"
        settings.appIcon = ApplicationIcon.shenqing.rawValue
        let loaded = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
        #expect(loaded.appIcon == "shenqing")
        #expect(loaded.skin == "suwudu")
        #expect(loaded.petName == "苏无度")
    }

    @Test func invalidIconChoiceReturnsToTheDefaultDuringNormalization() {
        var settings = Settings()
        settings.appIcon = "unknown"
        settings.normalize()
        #expect(settings.appIcon == nil)
        for icon in ApplicationIcon.allCases {
            settings.appIcon = icon.rawValue
            settings.normalize()
            #expect(settings.appIcon == icon.rawValue)
        }
    }
}
