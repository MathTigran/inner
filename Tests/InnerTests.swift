import SwiftData
import XCTest

@testable import Inner

final class InnerTests: XCTestCase {
  func testReplyPreferenceInBothLanguages() {
    for (title, choice) in [
      ("Just venting", ReplyPreference.listen), ("Просто выговориться", ReplyPreference.listen),
      ("Advice welcome", ReplyPreference.advice), ("Буду рад совету", ReplyPreference.advice),
    ] {
      let text = choice.message("  A hard day. 🌧  ", title: title)
      XCTAssertEqual(text, "[\(title)]\n\nA hard day. 🌧")
      let parsed = ReplyPreference.split(text)
      XCTAssertEqual(parsed.preference, choice)
      XCTAssertEqual(parsed.body, "A hard day. 🌧")
      XCTAssertTrue(choice.message(" \n ", title: title).isEmpty)
    }
  }

  func testOrdinaryDiscussionHasNoAutomaticHeading() {
    for text in ["A normal post", "[Unknown]\n\nMessage", "[Just venting]", "[Advice welcome] This is a quote"] {
      XCTAssertEqual(ReplyPreference.discussion.message(text, title: "Open discussion"), text)
      XCTAssertEqual(ReplyPreference.split(text).preference, .discussion)
      XCTAssertEqual(ReplyPreference.split(text).body, text)
    }
  }

  func testTranscriptPreservesNotes() {
    let transcript = "Сегодня хороший день."
    let combined = TranscriptMerge.append(transcript, to: "Morning")
    XCTAssertEqual(combined, "Morning\n\n" + transcript)
    XCTAssertEqual(TranscriptMerge.append(transcript, to: combined), combined)
    XCTAssertEqual(TranscriptMerge.append(transcript, to: " "), transcript)
  }

  func testTranscriptionDefaultsToLocal() async throws {
    let service = TinyASRService()
    do {
      _ = try await service.transcribe(file: URL.temporaryDirectory.appending(path: UUID().uuidString), language: "en")
      XCTFail("Missing audio must produce an error")
    } catch TranscriptionError.invalidAudio {}
  }
  @MainActor func testJournalFollowUpUsesSavedLocalContext() throws {
    let s = try Store(temporary: true)
    let now = Date()
    let note = JournalEntry()
    note.bodyText = "Yesterday was terrible"
    note.created = now.adding(days: -1)
    s.db.insert(note)
    XCTAssertFalse(
      s.journalGuide(now: now).prompt(draft: "", step: 0).question.contains("yesterday"))
    note.draft = false
    s.profile.relaxation = "Reading, yoga"
    try s.db.save()
    let guide = s.journalGuide(now: now)
    XCTAssertTrue(guide.prompt(draft: "", step: 0).question.contains("yesterday"))
    XCTAssertEqual(guide.prompt(draft: "", step: 0).personal, "Reading")
    XCTAssertTrue(guide.prompt(draft: "I feel better", step: 0).question.contains("changed"))
    XCTAssertEqual(guide.prompt(draft: "I might hurt myself", step: 0).question, dangerText)
    s.remove(note)
    XCTAssertFalse(
      s.journalGuide(now: now).prompt(draft: "", step: 0).question.contains("yesterday"))
  }
  @MainActor func testDemoAndCleanup() throws {
    let store = try Store(demo: true)
    let db = store.db
    XCTAssertEqual(Set(db.all(DailyCheckIn.self).map(\.day)).count, 21)
    XCTAssertEqual(db.all(BehavioralExperiment.self).filter { $0.decision.isEmpty }.count, 1)
    XCTAssertTrue(db.all(PodcastEpisode.self).isEmpty)
    XCTAssertEqual(db.all(WeeklyReport.self).count, 2)
    let memory = try XCTUnwrap(db.all(PersonalMemory.self).first)
    let old = memory.sources.count
    let entry = try XCTUnwrap(db.all(JournalEntry.self).first { memory.sources.contains($0.id) })
    store.remove(entry)
    XCTAssertEqual(memory.sources.count, old - 1)
    XCTAssertNoThrow(try JSONSerialization.jsonObject(with: db.export()))
    try db.erase()
    XCTAssertTrue(db.all(ExperimentLog.self).isEmpty)
    XCTAssertTrue(db.all(WeekendActivity.self).isEmpty)
    XCTAssertTrue(db.all(JournalEntry.self).isEmpty)
  }
  @MainActor func testRelaunchAndDayUniqueness() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    func open() throws -> ModelContainer {
      let config = ModelConfiguration(
        schema: schema, url: dir.appending(path: "test.store"), cloudKitDatabase: .none)
      return try ModelContainer(for: schema, configurations: [config])
    }
    do {
      let c = try open()
      let db = c.mainContext
      let j = JournalEntry()
      j.bodyText = "Relaunch"
      j.draft = false
      db.insert(j)
      for value in [2, 5] {
        let check = DailyCheckIn()
        check.day = Date().key
        check.values = [value, 3, 3, 3]
        check.contextNote = "Finished my project"
        db.insert(check)
        try db.save()
      }
    }
    let reopened = try open()
    XCTAssertEqual(reopened.mainContext.all(JournalEntry.self).first?.bodyText, "Relaunch")
    XCTAssertEqual(reopened.mainContext.all(DailyCheckIn.self).count, 1)
    XCTAssertEqual(
      reopened.mainContext.all(DailyCheckIn.self).first?.contextNote, "Finished my project")
  }
  @MainActor func testPersonalWeekend() throws {
    let store = try Store(temporary: true)
    store.profile.relaxation = "Reading, yoga"
    store.profile.hobbies = "Painting"
    store.profile.favorites = "Jazz"
    let plan = store.plan(goal: feelings[0])
    XCTAssertTrue(plan.activities.contains { $0.title.hasSuffix("Reading") })
    XCTAssertTrue(plan.activities.contains { $0.title.hasSuffix("Jazz") })
    XCTAssertTrue(
      store.plan(goal: feelings[2]).activities.contains { $0.title.hasSuffix("Painting") })
  }
  @MainActor func testTrial() throws {
    let s = try Store(temporary: true)
    let x = BehavioralExperiment()
    s.db.insert(x)
    let now = Date()
    x.log(now).done = true
    x.log(now).note = "one"
    XCTAssertEqual(x.count, 1)
    XCTAssertEqual(x.logs.count, 1)
    XCTAssertEqual(x.created.midnight.adding(days: 7), x.end)
    XCTAssertEqual(average([]), "–")
  }
  func testSafety() async throws {
    let ai = MockAIService(t: { $0 })
    for text in ["I may hurt myself", "хочу убить себя"] {
      let result = try await ai.analyze(text)
      XCTAssertTrue(result.danger)
      XCTAssertTrue(result.memory.isEmpty)
    }
    XCTAssertThrowsError(try Answer(summary: "", category: 11).validate())
  }
}
