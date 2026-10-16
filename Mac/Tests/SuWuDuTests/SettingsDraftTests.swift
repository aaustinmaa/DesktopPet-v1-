import Testing
@testable import SuWuDu

struct SettingsDraftTests {
    @Test func editsStayLocalAndSavePreservesLivePositionAndMenuChanges() {
        let initial = Settings()
        var draft = SettingsDraft(initial)
        draft.value.focusMinutes = 40
        draft.value.codexModel = "chosen-model"
        #expect(initial.focusMinutes == 25)
        var live = initial
        live.windowX = 500
        live.wander = true
        let saved = draft.applying(to: live)
        #expect(saved.focusMinutes == 40)
        #expect(saved.codexModel == "chosen-model")
        #expect(saved.windowX == 500)
        #expect(saved.wander)
    }
    @Test func switchingCharacterUpdatesNameImmediatelyAndWhenSaved() {
        var draft = SettingsDraft(Settings())
        draft.value.skin = "shenqing"
        #expect(draft.value.petName == "沈青")
        #expect(draft.applying(to: Settings()).petName == "沈青")
        draft.value.skin = "suwudu"
        #expect(draft.value.petName == "苏无度")
        #expect(draft.applying(to: Settings()).petName == "苏无度")
    }
    @Test func unrelatedEditsPreserveTheLiveCharactersName() {
        var draft = SettingsDraft(Settings())
        draft.value.focusMinutes = 40
        var live = Settings()
        live.skin = "shenqing"
        let saved = draft.applying(to: live)
        #expect(saved.skin == "shenqing")
        #expect(saved.petName == "沈青")
    }
    @Test func appIconSelectionIsSavedIndependentlyFromCharacter() {
        var draft = SettingsDraft(Settings())
        draft.value.appIcon = "shenqing"
        let saved = draft.applying(to: Settings())
        #expect(saved.appIcon == "shenqing")
        #expect(saved.skin == "suwudu")
        #expect(saved.petName == "苏无度")
    }
}
