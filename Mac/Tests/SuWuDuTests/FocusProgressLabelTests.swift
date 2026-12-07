import Foundation
import Testing
@testable import SuWuDu

final class FocusProgressLabelTests {
    @MainActor private func model(remaining: Double?, sessions: Int, target: Int) throws -> (AppModel, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var data = AppData()
        if let remaining { data.focus = FocusRun(startedAt: Date(), planned: 25, remaining: remaining) }
        var day = JournalDay(date: FocusAccounting.key(Date()), target: target)
        day.sessions = (0..<sessions).map { _ in FocusSession() }
        day.sessions.append(FocusSession(countsTowardGoal: false))
        data.journal = [day]
        return (AppModel(store: try DataStore(directory: directory), loaded: data), directory)
    }

    @Test @MainActor func testMicrobreakBubbleShowsRemainingTimeAndTodayTally() throws {
        let (model, directory) = try model(remaining: 1100.4, sessions: 3, target: 8)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(model.focusProgressLabel == "番茄钟剩余 18:21\n今日已完成 3/8 个番茄钟")
        #expect(model.todayProgress.count == 3)
        #expect(model.todayProgress.target == 8)
    }

    @Test @MainActor func testTallyOmitsTargetWhenNoneIsSet() throws {
        let (model, directory) = try model(remaining: 59, sessions: 0, target: 0)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(model.focusProgressLabel == "番茄钟剩余 0:59\n今日已完成 0 个番茄钟")
    }
}
