import AVFoundation
import SwiftData
import XCTest
import UIKit

@testable import Inner

final class InnerTests: XCTestCase {
  func testSleepIntervals() {
    let zero = Date(timeIntervalSince1970: 0)
    func range(_ a: Int, _ b: Int) -> DateInterval {
      DateInterval(start: zero.addingTimeInterval(Double(a)*60), end: zero.addingTimeInterval(Double(b)*60))
    }
    XCTAssertEqual(SleepReader.minutes([range(90,110),range(-5,40),range(15,35),range(20,50),range(90,120)],in:range(0,100)),60)
    XCTAssertEqual(SleepReader.minutes([],in:range(0,10)),0)
    XCTAssertEqual((0...6).filter { SleepReader.isSleep($0) },[1,3,4,5])
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let now = calendar.date(from: DateComponents(year: 2026,month: 3,day: 8,hour: 16))!
    XCTAssertEqual(SleepReader.window(now:now,calendar:calendar).duration,23*3600)
  }

  @MainActor func testSparseWeekDoesNotInventPatternOrDuplicate() throws {
    let store = try Store(temporary: true)
    store.settings.lang = "ru"
    let one = JournalEntry(), two = JournalEntry(), hidden = JournalEntry()
    for note in [one,two,hidden] {
      note.draft = false
      note.bodyText = "Сон и прогулка в парке"
      store.db.insert(note)
    }
    hidden.excludeStats = true
    hidden.bodyText = "conversation"
    let first = try XCTUnwrap(store.makeWeek(end:.now))
    XCTAssertEqual(Set(first.sources), [one.id,two.id])
    XCTAssertTrue(first.text.contains("один день"))
    XCTAssertTrue(first.text.contains("сна"))
    XCTAssertFalse(first.text.contains(one.bodyText))
    XCTAssertFalse(first.text.contains("conversation"))
    two.created = Date().adding(days:-1)
    let second = try XCTUnwrap(store.makeWeek(end:.now))
    XCTAssertEqual(first.id,second.id)
    XCTAssertEqual(store.db.all(WeeklyReport.self).count,1)
    XCTAssertTrue(second.text.contains("2 из 2"))
    store.remove(one)
    XCTAssertTrue(store.db.all(WeeklyReport.self).isEmpty)
  }

  @MainActor func testJournalMoodNames() throws {
    let store = try Store(temporary: true)
    store.settings.lang = "ru"
    XCTAssertEqual((0...5).map { store.moodName($0) },["Без оценки","Очень плохое","Плохое","Нейтральное","Хорошее","Очень хорошее"])
    store.settings.lang = "en"
    XCTAssertEqual(store.moodName(5), "Very good")
    XCTAssertEqual(store.moodName(0), "Not rated")
  }
  @MainActor func testPersonalRecall() throws {
    let store = try Store(temporary: true)
    let old = JournalEntry(), new = JournalEntry()
    old.created = Date().adding(days: -5)
    old.draft = false
    new.draft = false
    store.db.insert(old)
    store.db.insert(new)
    func hit() -> UUID? { PersonalRecall.best([new, old], for: new)?.id }
    old.bodyText = "Десять минут прогулки"
    new.bodyText = "Десять минут уборки"
    XCTAssertNil(hit())
    old.bodyText = "Встреча с руководителем"
    new.bodyText = "Завтра снова встреча"
    XCTAssertNil(hit())
    new.bodyText = "Боюсь встречи с начальником"
    XCTAssertEqual(hit(), old.id)
    new.bodyText = "Meeting with manager"
    XCTAssertEqual(hit(), old.id)
    old.draft = true
    XCTAssertNil(hit())
    old.draft = false
    old.followUpTo = UUID()
    XCTAssertNil(hit())
    old.followUpTo = nil
    new.rejectedPast = [old.id]
    XCTAssertNil(hit())
    new.rejectedPast = nil
    new.hidePast = true
    XCTAssertNil(hit())
    new.hidePast = nil
    new.pastID = old.id
    old.bodyText = "Edited"
    XCTAssertEqual(hit(), old.id)
    old.excludeStats = true
    XCTAssertNil(hit())
    old.excludeStats = false
    new.excludeStats = true
    XCTAssertNil(hit())
    new.excludeStats = nil
    try store.db.save()
    let data = try JSONEncoder().encode(JournalSnapshot.JournalEntryRow(new))
    XCTAssertEqual(try JSONDecoder().decode(JournalSnapshot.JournalEntryRow.self, from: data).restore().pastID,old.id)
    store.remove(old)
    XCTAssertNil(new.pastID)
  }

  @MainActor func testPrivateVentSymbolAndOfflineAssets() throws {
    XCTAssertNotNil(UIImage(systemName: PrivateVentButton.icon))
    XCTAssertNil(Bundle.main.url(forResource: "en-ru-uk", withExtension: "tzf"))
    XCTAssertNil(Bundle.main.url(forResource: "silero_vad", withExtension: "onnx"))
    XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription"))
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
    let service = LocalTranscriber()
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

final class MigrationFixture: XCTestCase {
  @MainActor func testOpensOriginalStore() throws {
    let source = URL.applicationSupportDirectory.appending(path: "StrategyLegacy42.store")
    try XCTSkipUnless(FileManager.default.fileExists(atPath: source.path), "Requires original synthetic fixture")
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appending(path: "migrated.store")
    try FileManager.default.copyItem(at: source, to: path)
    for _ in 0..<2 {
      let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: path, cloudKitDatabase: .none)])
      let notes = try container.mainContext.fetch(FetchDescriptor<JournalEntry>())
      XCTAssertEqual(notes.count, 2)
      let root = try XCTUnwrap(notes.first { $0.followUpTo == nil })
      XCTAssertEqual(root.id.uuidString, "4B98815A-C3B9-4BE6-8091-B274DD4025E1")
      XCTAssertEqual(root.audio?.file, "example.m4a")
      XCTAssertEqual(root.bodyText, "Fictional legacy walk")
      XCTAssertNil(root.actionText)
      XCTAssertEqual(notes.first { $0.bodyText == "Follow-up" }?.followUpTo, root.id)
    }
  }
}

final class DecisionTests: XCTestCase {
  private func idea(_ text: String = "A short walk") -> JournalEntry {
    let entry = JournalEntry()
    entry.actionText = text
    entry.bodyText = text
    entry.expectation = "An easier evening"
    entry.draft = false
    return entry
  }
  private func result(_ root: JournalEntry, _ value: Benefit, _ date: Date = .now) -> JournalEntry {
    let note = JournalEntry()
    note.followUpTo = root.id
    note.effect = value.rawValue
    note.created = date
    note.draft = false
    return note
  }

  func testRatingsCountOnceAndRecompute() {
    let root = idea()
    let records = [Benefit.helped, .helped, .unhelpful, .unsure, .skipped].map { result(root,$0) }
    let draft = result(root,.helped)
    draft.draft = true
    let entries = records + [draft,records[0],result(idea(),.helped)]
    let stats = root.evidence(from: entries)
    XCTAssertEqual(stats.helped,2)
    XCTAssertEqual(stats.rated,3)
    XCTAssertEqual(stats.pending,1)
    XCTAssertEqual(stats.skipped,1)
    XCTAssertEqual(stats.tried,4)
    let fewer = root.evidence(from: Array(records.dropFirst()))
    XCTAssertEqual(fewer.helped,1)
    XCTAssertEqual(fewer.rated,2)
    records[0].effect = Benefit.unsure.rawValue
    XCTAssertEqual(root.evidence(from: entries).rated,2)
    root.excludeStats = true
    XCTAssertEqual(root.evidence(from: entries).rated,0)
  }

  func testComparisonCountsRootsNotAttempts() {
    let interval = Evidence.window(days: 7, through: Date())
    let roots = (0..<8).map { _ in idea() }
    for (i,item) in roots.enumerated() {
      item.completedOn = Date()
      item.comparison = (i<3 ? Difference.better : .same).rawValue
    }
    roots[5].expectation = nil
    roots[6].excludeStats = true
    roots[7].completedOn = nil
    let review = DecisionReview(roots + [roots[0],result(roots[0],.unhelpful),result(roots[0],.unsure)], interval: interval)
    XCTAssertEqual(review.compared.count,5)
    XCTAssertEqual(review.better,3)
  }

  func testWindowUsesResultDateAndExcludesEnd() {
    let root = idea()
    let interval = Evidence.window(days: 7, through: .now)
    root.created = interval.start.adding(days: -40)
    let values = [root,result(root,.helped,interval.start),result(root,.unhelpful,interval.end),
                  result(root,.unhelpful,interval.start.addingTimeInterval(-1))]
    let evidence = root.evidence(from: values,during: interval)
    XCTAssertEqual(evidence.rated,1)
    XCTAssertEqual(evidence.helped,1)
    let week = DecisionReview(values,interval: interval)
    XCTAssertEqual(week.outcomes[root.id]?.count,1)
    root.excludeStats = true
    XCTAssertTrue(DecisionReview(values,interval: interval).roots.isEmpty)
  }

  @MainActor func testSourcesExportAndDeletion() throws {
    let store = try Store(temporary:true)
    let root = idea()
    let note = result(root,.helped)
    note.bodyText = "Fictional feedback"
    let memory = PersonalMemory()
    memory.confirmed = true
    memory.sources = [root.id,note.id]
    store.db.insert(root)
    store.db.insert(note)
    store.db.insert(memory)
    try store.db.save()
    store.makeWeek(end:.now)
    XCTAssertTrue(store.db.all(WeeklyReport.self)[0].sources.contains(root.id))
    let json = try XCTUnwrap(String(data:store.db.export(),encoding:.utf8))
    XCTAssertTrue(json.contains("An easier evening"))
    XCTAssertTrue(json.contains("helped"))
    XCTAssertTrue(store.decisionMarkdown(root).contains("An easier evening"))
    XCTAssertTrue(store.decisionMarkdown(note).contains(root.id.uuidString))
    XCTAssertEqual(Set(store.supportingEntries(memory).map(\.id)), [root.id,note.id])
    try store.reviewSources([root.id])
    XCTAssertFalse(memory.confirmed)
    XCTAssertTrue(store.db.all(WeeklyReport.self).isEmpty)
    store.remove(root)
    XCTAssertNil(note.followUpTo)
    XCTAssertNil(note.effect)
    XCTAssertEqual(note.bodyText,"Fictional feedback")
    store.remove(note)
    XCTAssertTrue(store.db.all(PersonalMemory.self).isEmpty)
  }

  func testComparisonsRequireSeparateRatedDaysInEachPeriod() {
    let root = idea()
    let day = Date().midnight
    func sample(_ offsets: [Int]) -> Evidence {
      root.evidence(from: offsets.map { result(root, .helped, day.adding(days: $0)) }
        + [result(root,.unsure,day.adding(days:-3)), result(root,.skipped,day.adding(days:-4))])
    }
    let prior = sample([-8,-9,-10])
    XCTAssertTrue(sample([0,-1,-2]).canCompare(with: prior))
    XCTAssertFalse(sample([0,0,-1]).canCompare(with: prior))
    XCTAssertFalse(sample([0,-1,-2]).canCompare(with: sample([-8,-8,-8])))
  }

  func testReflectionUsesOnlySupportedQuestions() {
    let root = idea()
    func lenses(_ ratings: [Benefit]) -> [ReflectionLens] {
      ReflectionLens.supported(by: root.evidence(from: ratings.map { result(root, $0) }))
    }
    XCTAssertTrue(lenses([.skipped]).isEmpty)
    XCTAssertEqual(lenses([.unsure,.skipped]), [.gaps])
    XCTAssertEqual(lenses([.helped,.helped]), [.repeatable])
    XCTAssertEqual(lenses([.unhelpful]), [.change])
    XCTAssertTrue(lenses([.unhelpful,.helped]).contains(.mixed))
  }

  @MainActor func testPauseAndResumeKeepHistoryWithoutRescheduling() throws {
    let store = try Store(temporary: true)
    let root = idea()
    root.revisit = Date().midnight
    root.notifyOnReturn = true
    let child = result(root,.helped)
    store.db.insert(root)
    store.db.insert(child)
    try store.db.save()
    store.setPaused(true, for: root)
    XCTAssertNotNil(root.pausedOn)
    XCTAssertFalse(root.isDue(at: .now))
    XCTAssertNil(root.revisit)
    XCTAssertEqual(root.notifyOnReturn, false)
    XCTAssertTrue(store.decisionMarkdown(root).contains(store.t("Paused")))
    XCTAssertNotNil(root.metadata["pausedAt"])
    store.setPaused(false, for: root)
    XCTAssertNil(root.pausedOn)
    XCTAssertNil(root.revisit)
    XCTAssertEqual(root.evidence(from: [child]).helped, 1)
  }

  func testEarlyAttemptPreservesTheScheduledMinuteAndNotification() {
    let root = idea()
    let morning = Date().midnight.addingTimeInterval(8 * 3600)
    let evening = morning.addingTimeInterval(11 * 3600)
    root.setReturn(evening.addingTimeInterval(37), notify: true, now: morning)
    XCTAssertEqual(root.revisit, evening)
    XCTAssertFalse(root.isDue(at: morning))
    XCTAssertFalse(root.consumeReturn(at: evening.addingTimeInterval(-1)))
    XCTAssertEqual(root.notifyOnReturn, true)
    XCTAssertEqual(root.revisit, evening)
    XCTAssertTrue(root.isDue(at: evening))
    XCTAssertTrue(root.consumeReturn(at: evening))
    XCTAssertNil(root.revisit)
    XCTAssertEqual(root.notifyOnReturn, false)
    XCTAssertFalse(root.consumeReturn(at: evening))
    root.setReturn(evening.addingTimeInterval(55), notify: true, now: evening)
    XCTAssertEqual(root.notifyOnReturn, false)
    XCTAssertTrue(root.isDue(at: evening))
  }

  func testReturnOrderAndLegacySeconds() {
    let now = Date().midnight.addingTimeInterval(13 * 3600)
    let late = idea(), next = idea(), unscheduled = idea(), inactive = idea()
    let items = [unscheduled, next, inactive, late]
    late.revisit = now.addingTimeInterval(42)
    next.revisit = now.addingTimeInterval(180)
    inactive.revisit = now.adding(days: -1)
    inactive.pausedOn = now
    XCTAssertEqual(ReturnPlan(items, now: now).next?.id, late.id)
    XCTAssertEqual(ReturnPlan(items, now: now).upcoming, next.revisit)
    XCTAssertTrue(late.consumeReturn(at: now))
    XCTAssertEqual(ReturnPlan(items, now: now).next?.id, next.id)
    next.completedOn = now
    unscheduled.created = now.adding(days: 2)
    XCTAssertEqual(ReturnPlan(items, now: now).next?.id, unscheduled.id)
    XCTAssertNil(ReturnPlan(items, now: now).upcoming)
  }

  func testReminderIDAndOverdue() {
    let root = idea()
    root.revisit = Date().adding(days:-30)
    XCTAssertTrue(root.isDue(at: .now))
    XCTAssertEqual(DecisionNotification.key(root.id),"decision." + root.id.uuidString)
    root.completedOn = .now
    XCTAssertFalse(root.isDue(at: .now))
  }
}

final class StoryTests: XCTestCase {
  func testEnglishAndRussianStoriesUseOnlySelectedSources() throws {
    let end = Date()
    let window = Evidence.window(days: 7, through: end)
    func note(_ text: String, _ offset: Int) -> JournalEntry {
      let j = JournalEntry()
      j.bodyText = text
      j.draft = false
      j.created = end.midnight.adding(days: offset)
      return j
    }
    let idea = note("A short walk",-6)
    idea.actionText = idea.bodyText
    idea.expectation = "An easier evening"
    let reply = note("I felt ready to read.",0)
    reply.followUpTo = idea.id
    reply.effect = Benefit.helped.rawValue
    let hidden = note("omit this private note",-4)
    hidden.excludeStats = true
    let draft = note("omit draft",-2)
    draft.draft = true
    let removed = note("omit by choice",-3)
    let values = WeekStory.candidates([reply,hidden,draft,note("omit future",1),note("omit past",-7),
      idea,removed,reply,note("",-1)], during: window)
    XCTAssertEqual(values.map(\.id),[idea.id,removed.id,reply.id])
    for language in ["ru","en"] {
      let story = WeekStory(notes: values, excluding: [removed.id], name: "Alex", language: language)
      let script = story.passages.map(\.words).joined()
      XCTAssertEqual(story.sources,[idea.id,reply.id])
      XCTAssertTrue(script.contains("Alex"))
      XCTAssertTrue(script.contains("An easier evening"))
      XCTAssertTrue(script.contains("I felt ready to read."))
      XCTAssertTrue(script.contains(language == "ru" ? "возвращается к идее" : "returns to the idea"))
      XCTAssertFalse(script.contains("omit"))
      let withoutOriginal = WeekStory(notes: values, excluding: [idea.id,removed.id], name:"",language: language)
      XCTAssertFalse(withoutOriginal.passages.map(\.words).joined().contains("A short walk"))
      XCTAssertTrue(WeekStory(notes: values, excluding: Set(values.map(\.id)), name:"",language:language).passages.isEmpty)
    }
  }
  @MainActor func testNarratorRecalculatesAfterExcludingAnAttempt() throws {
    let store = try Store(demo:true)
    let notes = WeekStory.candidates(store.db.all(JournalEntry.self), during: Evidence.window(days:7, through:.now))
    let positive = try XCTUnwrap(notes.first { $0.benefit == .helped })
    func script(_ excluded: Set<UUID>) -> String {
      WeekStory(notes: notes, excluding: excluded, name:"Alex", language:"en").passages.map(\.words).joined()
    }
    XCTAssertTrue(script([]).contains("3 clear ratings, the writer found it helpful 2 times"))
    let revised = script([positive.id])
    XCTAssertTrue(revised.contains("2 clear ratings, the writer found it helpful 1 time."))
    XCTAssertFalse(revised.contains(positive.bodyText))
  }

  @MainActor func testSystemVoiceProducesAudio() async throws {
    for lang in ["ru-RU", "en-US"] {
      let speech = AVSpeechSynthesizer()
      let line = AVSpeechUtterance(string: lang == "ru-RU" ? "Автор открывает дневник." : "The writer opens the journal.")
      line.voice = try XCTUnwrap(AVSpeechSynthesisVoice(language:lang))
      let started = expectation(description:"Received PCM " + lang)
      started.assertForOverFulfill = false
      speech.write(line) { buffer in
        if let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 { started.fulfill() }
      }
      await fulfillment(of: [started], timeout: 15)
      speech.stopSpeaking(at:.immediate)
    }
  }
}

final class TransferTests: XCTestCase {
  func testOnlyInterruptedTransfersAreSwept() throws {
    let fm = FileManager.default
    let temp = try BackupFile.workspace()
    defer { try? fm.removeItem(at: temp) }
    let stale = temp.appending(path: "InnerTransfer-" + UUID().uuidString)
    let other = temp.appending(path: "InnerTransfer-test")
    for item in [stale,other] {
      try fm.createDirectory(at: item, withIntermediateDirectories: false)
      try Data("fixture".utf8).write(to: item.appending(path: "example.jpg"))
    }
    BackupFile.sweepInterruptedTransfers(in: temp)
    XCTAssertFalse(fm.fileExists(atPath: stale.path))
    XCTAssertTrue(fm.fileExists(atPath: other.path))
  }

  @MainActor func testTransferRejectsMissingMediaAndExistingProfile() async throws {
    let source = try Store(demo: true)
    let target = try Store(temporary: true)
    let note = try XCTUnwrap(source.db.all(JournalEntry.self).first)
    note.hasPhoto = true
    try source.db.save()
    let snapshot = try JournalSnapshot(source.db)
    let temp = try BackupFile.workspace()
    defer { try? FileManager.default.removeItem(at: temp) }
    do {
      try await BackupFile.write(snapshot, from: source.folder,
        to: temp.appending(path: "incomplete.inner"), code: BackupFile.newCode())
      XCTFail("Missing attachment should stop backup")
    } catch {}
    target.profile.hobbies = "Example"
    XCTAssertThrowsError(try snapshot.install(in: target, staging: temp)) { error in
      guard case BackupError.occupied = error else { return XCTFail("Expected occupied destination") }
    }
    XCTAssertEqual(target.profile.hobbies, "Example")
    XCTAssertTrue(target.db.all(JournalEntry.self).isEmpty)
  }

  @MainActor func testRoundTripAndTampering() async throws {
    let source = try Store(demo: true)
    let target = try Store(temporary: true)
    let note = try XCTUnwrap(source.db.all(JournalEntry.self).first(where: { $0.isDecision }))
    let clip = JournalAudio()
    clip.file = clip.id.uuidString + ".m4a"
    clip.duration = 90
    note.audio = clip
    note.hasPhoto = true
    let image = note.id.uuidString + ".jpg"
    let bytes = Data(repeating: 72, count: 1_127_309)
    try bytes.write(to: source.folder.appending(path: clip.file))
    try Data("photo fixture".utf8).write(to: source.folder.appending(path: image))
    source.settings.useModel = true
    source.settings.lock = true
    source.settings.hideFeed = true
    try source.db.save()
    let snapshot = try JournalSnapshot(source.db)
    let code = BackupFile.newCode()
    let temp = try BackupFile.workspace()
    defer { try? FileManager.default.removeItem(at: temp) }
    let file = temp.appending(path: "test.inner")
    try await BackupFile.write(snapshot, from: source.folder, to: file, code: code)
    let contents = try Data(contentsOf: file)
    XCTAssertNil(contents.range(of: Data("photo fixture".utf8)))
    for i in 0..<3 {
      let dir = try BackupFile.workspace()
      defer { try? FileManager.default.removeItem(at: dir) }
      var bad = contents
      if i == 1 { bad.removeLast() }
      if i == 2 { bad[bad.count / 2] ^= 1 }
      let candidate = dir.appending(path: "invalid.inner")
      try bad.write(to: candidate)
      do {
        _ = try await BackupFile.read(candidate, into: dir, code: i == 0 ? BackupFile.newCode() : code)
        XCTFail("Should reject incorrect key, truncation or modification")
      } catch {}
      XCTAssertTrue(try target.emptyForRestore())
    }
    let loaded = try await BackupFile.read(file, into: temp, code: code)
    try loaded.install(in: target, staging: temp)
    let entries = target.db.all(JournalEntry.self)
    let restored = try XCTUnwrap(entries.first(where: { $0.id == note.id }))
    XCTAssertEqual(restored.created, note.created)
    XCTAssertEqual(restored.evidence(from: entries).rated, 3)
    XCTAssertEqual(try Data(contentsOf: target.folder.appending(path: clip.file)), bytes)
    XCTAssertEqual(try Data(contentsOf: target.folder.appending(path: image)), Data("photo fixture".utf8))
    XCTAssertEqual(restored.audio?.id, clip.id)
    XCTAssertFalse(target.settings.lock)
    XCTAssertEqual(target.settings.useModel, false)
    XCTAssertEqual(target.settings.hideFeed, true)
    XCTAssertEqual(target.db.all(DailyCheckIn.self).count, 21)
    XCTAssertEqual(target.db.all(PersonalMemory.self).count, snapshot.memories.count)
    XCTAssertEqual(target.db.all(WeekendActivity.self).count, source.db.all(WeekendActivity.self).count)
    XCTAssertThrowsError(try loaded.install(in: target, staging: temp))
    XCTAssertEqual(target.db.all(JournalEntry.self).count, entries.count)
  }
}

final class MomentTests: XCTestCase {
  @MainActor func testSituationCannotBecomeAnExperimentRating() throws {
    let store = try Store(temporary: true)
    let root = JournalEntry()
    root.draft = false
    root.situation = true
    root.actionText = "Fictional meeting"
    root.expectation = "It might run late"
    root.setReturn(Date().adding(days: 3), notify: true)
    let entry = JournalEntry()
    entry.draft = false
    entry.bodyText = "Finished early"
    XCTAssertTrue(entry.linkResult(to: root, benefit: .helped, difference: .better))
    XCTAssertNil(entry.benefit)
    XCTAssertNil(root.revisit)
    XCTAssertEqual(root.difference, .better)
    XCTAssertEqual(root.evidence(from: [entry]).rated, 0)
    store.db.insert(root)
    store.db.insert(entry)
    try store.db.save()
    let period = Evidence.window(days: 7, through: Date())
    let review = DecisionReview([root,entry], interval: period)
    XCTAssertEqual(review.better,1)
    XCTAssertTrue(review.roots.isEmpty)
    store.remove(entry)
    XCTAssertNil(root.completedOn)
    XCTAssertNil(root.comparison)
    XCTAssertEqual(root.expectation,"It might run late")
    XCTAssertEqual(DecisionReview([root], interval: period).compared.count,0)
  }

  func testTopicNeedsTwoEligibleDays() {
    func tagged(_ day: Int) -> JournalEntry {
      let entry = JournalEntry()
      entry.tags = [" Walk ", "walk"]
      entry.created = Date().midnight.adding(days: day)
      entry.draft = false
      return entry
    }
    let one = tagged(0), two = tagged(0), old = tagged(-1), hidden = tagged(-2)
    old.draft = true
    hidden.excludeStats = true
    let notes = [one,two,old,one,hidden]
    XCTAssertTrue(TopicPattern.recurring(in: notes).isEmpty)
    old.draft = false
    let topics = TopicPattern.recurring(in: notes)
    XCTAssertEqual(topics.count,1)
    XCTAssertEqual(topics.first?.days,2)
    XCTAssertEqual(topics.first?.entries.count,3)
  }

  @MainActor func testPhotoResizeAndDeletion() async throws {
    let store = try Store(temporary: true)
    let original = UIGraphicsImageRenderer(size: CGSize(width: 720, height: 360)).jpegData(withCompressionQuality: 1) {
      UIColor.green.setFill()
      $0.fill(CGRect(x: 0,y: 0,width: 720,height: 360))
    }
    let processed = await NoteDetails.jpeg(original)
    let data = try XCTUnwrap(processed)
    let image = try XCTUnwrap(UIImage(data: data))
    XCTAssertLessThanOrEqual(image.size.width,1280)
    let entry = JournalEntry()
    entry.draft = false
    entry.hasPhoto = true
    let file = store.folder.appending(path: entry.id.uuidString + ".jpg")
    try data.write(to: file)
    store.db.insert(entry)
    try store.db.save()
    store.remove(entry)
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
  }
}

final class WordWeekTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_798_876_800)
  @MainActor @discardableResult
  private func note(_ text: String, _ offset: Int, in s: Store) -> JournalEntry {
    let entry = JournalEntry()
    entry.created = now.midnight.adding(days: offset)
    entry.draft = false
    entry.bodyText = text
    entry.prompt = "Prompt prompt prompt prompt"
    entry.tags = ["Tags"]
    s.db.insert(entry)
    return entry
  }

  @MainActor func testUnlockNeedsSevenDistinctDatesAndRespectsPrivacy() async throws {
    let s = try Store(temporary: true)
    for _ in 0..<38 { note("Проект", 0, in: s) }
    for i in 1...5 { note("Проект", -i, in: s) }
    note("Тайна", -6, in: s).excludeStats = true
    note("Черновик", -7, in: s).draft = true
    note("Будущее", 1, in: s)
    note("   ", -8, in: s)
    let placeholder = note("Голосовая запись", -9, in: s)
    placeholder.audio = JournalAudio()
    placeholder.actionText = placeholder.bodyText
    try s.db.save()
    func load() throws -> WritingDays { try WritingDays.read(s.db, limit: 14, now: now) }
    let partial = try load()
    XCTAssertEqual(partial.dates.count, 6)
    let early = try await WordWeek.analyze(partial)
    XCTAssertNil(early)
    let seventh = note("ПРОЕКТ, проект!", -12, in: s)
    try s.db.save()
    let ready = try load()
    XCTAssertTrue(ready.shouldOffer(after: nil))
    XCTAssertFalse(ready.shouldOffer(after: now))
    XCTAssertFalse(ready.shouldOffer(after: now.midnight.adding(days: -12)))
    XCTAssertTrue(ready.shouldOffer(after: now.midnight.adding(days: -13)))
    let report = try await WordWeek.analyze(ready)
    let word = try XCTUnwrap(report?.words.first)
    XCTAssertEqual(word.word,"проект")
    XCTAssertEqual(word.count,45)
    XCTAssertEqual(word.days,7)
    XCTAssertEqual(word.hits.count,44)
    XCTAssertEqual(word.hits[seventh.id],2)
    XCTAssertEqual(word.daily,[2,1,1,1,1,1,38])
    XCTAssertNil(word.previousDays)
    XCTAssertEqual(report?.words.count,1)
    seventh.excludeStats = true
    try s.db.save()
    XCTAssertFalse(try load().ready)
  }

  @MainActor func testPreviousWindowTieAndDeletion() async throws {
    let s = try Store(temporary: true)
    for offset in 0..<7 { note(offset == 0 ? "River river" : "the and but", -offset, in: s) }
    let extra = note("Sun sun", -1, in: s)
    for offset in 7..<14 { note(offset == 7 ? "river river river" : "Sun", -offset, in: s) }
    note("River", -14, in: s)
    try s.db.save()
    let before = try await WordWeek.analyze(WritingDays.read(s.db,limit: 14,now: now))
    XCTAssertEqual(before?.notes.count,8)
    XCTAssertEqual(before?.tied,true)
    XCTAssertEqual(before?.words.first?.word,"river")
    XCTAssertEqual(before?.words.first?.days,1)
    XCTAssertEqual(before?.words.first?.previousDays,1)
    XCTAssertEqual(before?.words.first?.previousSources.count,1)
    XCTAssertEqual(before?.words.last?.previousDays,6)
    s.remove(extra)
    let after = try await WordWeek.analyze(WritingDays.read(s.db,limit: 14,now: now))
    XCTAssertEqual(after?.words.count,1)
    XCTAssertEqual(after?.tied,false)
  }

  @MainActor func testNoFabricatedPatterns() async throws {
    let s = try Store(temporary: true)
    for i in 0..<7 { note("И это всё. AND www.example.org mail@example.net 120", -i, in: s) }
    try s.db.save()
    let report = try await WordWeek.analyze(WritingDays.read(s.db,limit: 14,now: now))
    XCTAssertEqual(report?.words.count,0)
    XCTAssertEqual(WordWeek.tokens("Книга, КНИГИ! Проект. Work, WORK"), ["книга","книги","проект","work","work"])
  }
}

final class DayReviewTests: XCTestCase {
  private func note(_ body: String, _ date: Date) -> JournalEntry {
    let n = JournalEntry()
    n.bodyText = body
    n.draft = false
    n.created = date
    return n
  }

  @MainActor func testDistinctSourcesAndBoundaries() throws {
    let start = Date().midnight, now = start.addingTimeInterval(3600)
    let one = note("Парк, парк! Кофе.", start), two = note("Парк зимой", now)
    let old = note("Парк", start.adding(days: -7))
    let far = note("парк", old.created.addingTimeInterval(-1))
    let draft = note("парк", now)
    draft.draft = true
    let hidden = note("парк", now)
    hidden.excludeStats = true
    let future = note("парк", now.addingTimeInterval(3))
    let entries = [two,old,draft,far,hidden,one,future]
    let day = DayReview(entries: entries, day: now, now: now)
    XCTAssertEqual(day.notes.map(\.id), [one.id,two.id])
    XCTAssertEqual(day.recurring,"парк")
    XCTAssertEqual(day.mentions.count,2)
    XCTAssertEqual(day.earlier.map(\.id),[old.id])
    two.bodyText = "Город"
    XCTAssertNil(DayReview(entries: entries, day: now, now: now).recurring)
    XCTAssertFalse(one.favorite)
    XCTAssertEqual(one.bodyText,"Парк, парк! Кофе.")
  }

  @MainActor func testOnlyExplicitJoyAcrossDaysAndBackup() throws {
    let now = Date()
    let a = note("Garden roses",now), b = note("Garden walk",now), c = note("Garden",now.adding(days:-3))
    a.broughtJoy = true
    b.broughtJoy = true
    c.favorite = true
    c.mood = 5
    XCTAssertNil(JoyReview(entries:[a,b,c]).word)
    c.broughtJoy = true
    let report = JoyReview(entries:[a,b,c])
    XCTAssertEqual(report.days,2)
    XCTAssertEqual(report.sharedDays,2)
    XCTAssertEqual(report.sources.count,3)
    XCTAssertEqual(report.word,"garden")
    c.excludeStats = true
    XCTAssertNil(JoyReview(entries:[a,b,c]).word)
    b.draft = true
    XCTAssertEqual(JoyReview(entries:[a,b,c]).moments.count,1)
    let encoded = try JSONEncoder().encode(JournalSnapshot.JournalEntryRow(a))
    XCTAssertEqual(try JSONDecoder().decode(JournalSnapshot.JournalEntryRow.self, from:encoded).restore().broughtJoy,true)
    XCTAssertEqual(a.archive["broughtJoy"] as? Bool,true)
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String:Any])
    legacy.removeValue(forKey:"broughtJoy")
    XCTAssertNil(try JSONDecoder().decode(JournalSnapshot.JournalEntryRow.self, from:JSONSerialization.data(withJSONObject:legacy)).restore().broughtJoy)
  }

  func testMoodUsesRecordedDaysOnly() {
    let start = Date().midnight.adding(days:-7)
    let checks = [1,2,3,4,5,0,6,1].enumerated().map { index, value in
      let row = DailyCheckIn()
      row.day = start.adding(days:index).key
      row.values = [value]
      return row
    }
    let sample = MoodWindow(checks, start:start, days:7)
    XCTAssertEqual(sample.records.count,5)
    XCTAssertEqual(sample.low,2)
    XCTAssertEqual(sample.high,2)
    XCTAssertTrue(MoodWindow(checks, start:start.adding(days:-7), days:7).records.isEmpty)
  }

  @MainActor func testTomorrowIsLocalAndOptional() throws {
    let store = try Store(temporary:true)
    let now = Date().midnight.addingTimeInterval(2)
    try store.planTomorrow("   ",now:now)
    XCTAssertTrue(store.db.all(JournalEntry.self).isEmpty)
    try store.planTomorrow(" Garden ",now:now)
    let items = store.db.all(JournalEntry.self)
    let plan = try XCTUnwrap(DayReview(entries:items,day:now,now:now).tomorrow)
    XCTAssertEqual(plan.decisionName,"Garden")
    XCTAssertEqual(plan.returnMinute?.midnight,now.midnight.adding(days:1))
    XCTAssertEqual(plan.returnMinute?.hour,18)
    XCTAssertEqual(plan.notifyOnReturn,false)
    plan.pausedOn = now
    XCTAssertNil(DayReview(entries:items,day:now,now:now).tomorrow)
    plan.pausedOn = nil
    plan.excludeStats = true
    XCTAssertNil(DayReview(entries:items,day:now,now:now).tomorrow)
  }
}

final class PersonalGoalTests: XCTestCase {
  @MainActor func testPinHistoryTransferPrivacyAndRemoval() throws {
    let store = try Store(temporary: true)
    XCTAssertThrowsError(try store.saveGoal("  \n"))
    try store.saveGoal("  Find quiet time  ")
    let goal = try XCTUnwrap(store.profile.pin)
    XCTAssertEqual(goal.title, "Find quiet time")
    XCTAssertFalse(try store.emptyForRestore())
    var notes = [JournalEntry]()
    for kind in GoalMoment.allCases {
      let note = JournalEntry()
      note.bodyText = kind.label
      note.attach(kind, to: goal)
      note.draft = false
      store.db.insert(note)
      notes.append(note)
    }
    notes[1].draft = true
    notes[2].excludeStats = true
    try store.db.save()
    let history = GoalHistory(notes, goal: goal)
    XCTAssertEqual(history.notes.map(\.id), [notes[0].id])
    XCTAssertEqual(history.days, 1)
    XCTAssertEqual(history.count(.step), 1)
    XCTAssertEqual(history.count(.obstacle), 0)
    try store.saveGoal("Make time to read")
    XCTAssertEqual(store.profile.pin?.id, goal.id)
    XCTAssertEqual(notes[0].goalTitle, goal.title)
    let data = try JSONEncoder().encode(JournalSnapshot(store.db))
    let copy = try JSONDecoder().decode(JournalSnapshot.self, from: data)
    XCTAssertEqual(copy.userProfiles.first?.restore().pin, store.profile.pin)
    let entry = try XCTUnwrap(copy.entries.first(where: { $0.id == notes[0].id })?.restore())
    XCTAssertEqual(entry.goalID, goal.id)
    XCTAssertEqual(entry.goalTitle, goal.title)
    XCTAssertEqual(entry.goalMoment, .step)
    let exported = try XCTUnwrap(String(data: try store.db.export(), encoding: .utf8))
    XCTAssertTrue(exported.contains(goal.title))
    XCTAssertTrue(exported.contains("Make time to read"))
    try store.saveGoal(nil)
    XCTAssertNil(store.profile.pin)
    XCTAssertEqual(notes[0].goalTitle, goal.title)
    try store.saveGoal(goal.title)
    let next = try XCTUnwrap(store.profile.pin)
    XCTAssertNotEqual(next.id, goal.id)
    XCTAssertTrue(GoalHistory(notes, goal: next).notes.isEmpty)
    notes[0].attach(nil, to: nil)
    XCTAssertNil(notes[0].goalTitle)
    XCTAssertNil(notes[0].goalID)
    XCTAssertNil(notes[0].goalMoment)
    XCTAssertEqual(notes[0].bodyText, GoalMoment.step.label)
  }

  @MainActor func testOlderSnapshotsWithoutGoalKeys() throws {
    let profile = JournalSnapshot.UserProfileRow(UserProfile())
    XCTAssertNil(try JSONDecoder().decode(JournalSnapshot.UserProfileRow.self,
                  from: JSONEncoder().encode(profile)).restore().pin)
    let note = JournalSnapshot.JournalEntryRow(JournalEntry())
    XCTAssertNil(try JSONDecoder().decode(JournalSnapshot.JournalEntryRow.self,
                  from: JSONEncoder().encode(note)).restore().goalID)
  }
}
