import SwiftData
import XCTest
import UIKit

@testable import Inner

final class InnerTests: XCTestCase {
  @MainActor func testPrivateVentSymbolAndOfflineAssets() throws {
    XCTAssertNotNil(UIImage(systemName: PrivateVentButton.icon))
    for name in ["en-ru-uk.tzf", "silero_vad.onnx"] {
      let url = try XCTUnwrap(Bundle.main.resourceURL).appending(path: name)
      XCTAssertTrue(FileManager.default.isReadableFile(atPath: url.path), name)
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      XCTAssertGreaterThan(size, 1_000_000, name)
    }
  }

  func testVentQuestionsAreOptionalAndDistinct() {
    XCTAssertNil(VentIntent.listen.question)
    let questions = VentIntent.allCases.compactMap(\.question)
    XCTAssertEqual(Set(questions).count, 3)
    XCTAssertFalse(questions.contains(""))
  }

  @MainActor func testReturnCardUsesPreviousSevenCalendarDays() {
    let today = Date().midnight
    func entry(_ date: Date, draft: Bool = false) -> JournalEntry {
      let note = JournalEntry()
      note.created = date
      note.draft = draft
      return note
    }
    let start = today.adding(days: -7)
    let excluded = [
      entry(today), entry(today.adding(days: 1)), entry(start.addingTimeInterval(-1)),
      entry(today.addingTimeInterval(-1), draft: true),
    ]
    XCTAssertNil(JournalEntry.recentForReview(in: excluded, now: today))
    let weekAgo = entry(start)
    XCTAssertEqual(JournalEntry.recentForReview(in: excluded + [weekAgo], now: today)?.id, weekAgo.id)
    let last = entry(today.addingTimeInterval(-2))
    let mixed = excluded + [weekAgo, last, entry(today.adding(days: -1))]
    XCTAssertEqual(JournalEntry.recentForReview(in: mixed, now: today)?.id, last.id)
  }

  @MainActor func testReviewSkipsAnsweredNotesAndPreservesFollowUpsOnDelete() throws {
    let store = try Store(temporary: true)
    let today = Date().midnight
    let original = JournalEntry()
    original.created = today.adding(days: -2)
    original.draft = false
    let reply = JournalEntry()
    reply.created = today.adding(days: -1)
    reply.followUpTo = original.id
    reply.bodyText = "I took a break."
    let entries = [original, reply]
    XCTAssertEqual(JournalEntry.recentForReview(in: entries, now: today)?.id, original.id)
    reply.draft = false
    XCTAssertNil(JournalEntry.recentForReview(in: entries, now: today))
    XCTAssertEqual(reply.archive["followUpTo"] as? String, original.id.uuidString)
    store.db.insert(original)
    store.db.insert(reply)
    try store.db.save()
    store.remove(original)
    let remaining = store.db.all(JournalEntry.self)
    XCTAssertEqual(remaining.map(\.id), [reply.id])
    XCTAssertNil(reply.followUpTo)
    XCTAssertTrue(reply.archive["followUpTo"] is NSNull)
    XCTAssertEqual(reply.bodyText, "I took a break.")
  }

  @MainActor func testWalkSummaryIgnoresSkippedAndInvalidAnswers() {
    func check(_ walked: Bool?, _ energy: Int) -> DailyCheckIn {
      let c = DailyCheckIn()
      c.walked = walked
      c.values = [3, energy, 3, 3]
      return c
    }
    let unknown = check(nil, 5)
    XCTAssertTrue(unknown.archive["walked"] is NSNull)
    XCTAssertTrue(JSONSerialization.isValidJSONObject(unknown.archive))
    let incomplete = check(false, 3)
    incomplete.values = []
    let first = [unknown, check(true, 4), check(true, 2), check(false, 3), check(false, 6), incomplete]
    XCTAssertFalse(WalkSummary(first).canCompare)
    let other = check(false, 1)
    XCTAssertEqual(other.archive["walked"] as? Bool, false)
    let summary = WalkSummary(first + [other])
    XCTAssertTrue(summary.canCompare)
    XCTAssertEqual(summary.withWalk, [4, 2])
    XCTAssertEqual(summary.withoutWalk, [3, 1])
  }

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
        check.walked = value == 5
        check.contextNote = "Finished my project"
        db.insert(check)
        try db.save()
      }
    }
    let reopened = try open()
    XCTAssertEqual(reopened.mainContext.all(JournalEntry.self).first?.bodyText, "Relaunch")
    XCTAssertEqual(reopened.mainContext.all(DailyCheckIn.self).count, 1)
    XCTAssertEqual(reopened.mainContext.all(DailyCheckIn.self).first?.walked, true)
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
