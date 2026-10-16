import Foundation
import Testing
@testable import SuWuDu

struct CharacterIdentityTests {
    @Test func skinIsTheOnlySourceOfTheCharactersName() {
        var settings = Settings()
        #expect(settings.petName == "苏无度")
        settings.skin = "shenqing"
        #expect(settings.petName == "沈青")
        settings.skin = "suwudu"
        #expect(settings.petName == "苏无度")
    }

    @Test func loadingLegacyCustomNameUsesSkinAndStopsPersistingTheName() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try DataStore(directory: directory)
        var data = AppData()
        data.settings.skin = "shenqing"
        var object = try #require(JSONSerialization.jsonObject(with: DataStore.encoder.encode(data)) as? [String: Any])
        var settings = try #require(object["settings"] as? [String: Any])
        settings["petName"] = "青青"
        object["settings"] = settings
        try JSONSerialization.data(withJSONObject: object).write(to: store.file)

        let loaded = try store.load().0
        #expect(loaded.settings.skin == "shenqing")
        #expect(loaded.settings.petName == "沈青")
        try store.save(loaded)
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: store.file)) as? [String: Any])
        let savedSettings = try #require(saved["settings"] as? [String: Any])
        #expect(savedSettings["petName"] == nil)
        #expect(try store.load().0.settings.petName == "沈青")
    }

    @Test func windowsImportIgnoresCustomNameAndKeepsCharacterIdentity() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source: [String: Any] = ["PetSkin": "shenqing", "PetName": "青青"]
        try JSONSerialization.data(withJSONObject: source).write(to: directory.appendingPathComponent("settings.json"))
        let imported = try WindowsImport.read(directory, into: AppData())
        #expect(imported.settings.skin == "shenqing")
        #expect(imported.settings.petName == "沈青")
    }
}
