import SwiftData
import SwiftUI

@Model final class UserProfile {
  var id = UUID()
  var created = Date()
  var name = ""
  var hobbies: String = ""
  var work: String = ""
  var relaxation: String = ""
  var favorites: String = ""
  var pinnedGoalID: UUID?
  var pinnedGoalTitle: String?
  var goals = [String]()
  var challenges = [String]()
  var interests = [String]()
  var wake = 420
  var bed = 1380
  var start = 540
  var end = 1080
  var schedule = false
  var ready = false
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "name": name, "goals": goals,
      "pinnedGoalID": pinnedGoalID?.uuidString ?? "", "pinnedGoalTitle": pinnedGoalTitle ?? "",
      "challenges": challenges, "interests": interests, "wake": wake, "bed": bed, "start": start,
      "end": end, "schedule": schedule, "ready": ready,
      "hobbies": hobbies, "work": work, "relaxation": relaxation, "favorites": favorites,
    ]
  }
}
@Model final class AppSettings {
  var id = UUID()
  var created = Date()
  var lang = Locale.preferredLanguages.first?.hasPrefix("ru") == true ? "ru" : "en"
  var theme = 0
  var lock = false
  var cloud = false
  var endpoint = ""
  var retain = false
  var remind = false
  var dismissed = ""
  var suggestPast: Bool?
  var hideFeed: Bool?
  var useModel: Bool?
  var wordWeekViewed: Date?
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "lang": lang, "theme": theme,
      "lock": lock, "cloud": cloud, "endpoint": endpoint, "retain": retain, "remind": remind,
      "dismissed": dismissed, "hideFeed": hideFeed == true, "useModel": useModel == true,
    ]
  }
}
@Model final class DailyCheckIn {
  var id = UUID()
  var created = Date()
  @Attribute(.unique) var day = ""
  var values = [3, 3, 3, 3]
  var sleep = 7.0
  var contextNote: String?
  var walked: Bool?
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "day": day, "values": values,
      "sleep": sleep, "contextNote": contextNote ?? "",
      "walked": (walked as Any?) ?? NSNull(),
    ]
  }
}
@Model final class JournalEntry {
  var id = UUID()
  var created = Date()
  var followUpTo: UUID?
  // Additive optional fields leave ordinary entries and existing follow-ups intact.
  var situation: Bool?
  var hasPhoto: Bool?
  var actionText: String?
  var expectation: String?
  var originLabel: String?
  var revisit: Date?
  var notifyOnReturn: Bool?
  var completedOn: Date?
  var pausedOn: Date?
  var comparison: String?
  var effect: String?
  var excludeStats: Bool?
  var bodyText = ""
  var prompt = ""
  var tags = [String]()
  var mood = 0
  var favorite = false
  var goalID: UUID?
  var goalTitle: String?
  var goalKind: String?
  var pastID: UUID?
  var rejectedPast: [UUID]?
  var hidePast: Bool?
  var broughtJoy: Bool?
  var draft = true
  @Relationship(deleteRule: .cascade) var audio: JournalAudio?
  @Relationship(deleteRule: .cascade) var reflection: AIReflection?
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "bodyText": bodyText,
      "pastID": pastID?.uuidString ?? "", "rejectedPast": (rejectedPast ?? []).map(\.uuidString), "hidePast": hidePast == true,
      "situation": situation == true, "hasPhoto": hasPhoto == true,
      "decision": metadata, "followUpTo": (followUpTo?.uuidString as Any?) ?? NSNull(),
      "goalID": goalID?.uuidString ?? "", "goalTitle": goalTitle ?? "", "goalKind": goalKind ?? "",
      "prompt": prompt, "tags": tags, "mood": mood, "favorite": favorite, "draft": draft, "broughtJoy": broughtJoy == true,
      "audio": audio?.archive ?? [:], "reflection": reflection?.archive ?? [:],
    ]
  }
}
@Model final class JournalAudio {
  var id = UUID()
  var created = Date()
  var file = ""
  var duration = 0.0
  init() {}
  var archive: [String: Any] {
    ["id": id.uuidString, "created": created.ISO8601Format(), "file": file, "duration": duration]
  }
}
@Model final class AIReflection {
  var id = UUID()
  var created = Date()
  var summary = ""
  var observation = ""
  var question = ""
  var action = ""
  var danger = false
  var local = true
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "summary": summary,
      "observation": observation, "question": question, "action": action, "danger": danger,
      "local": local,
    ]
  }
}
@Model final class PersonalMemory {
  var id = UUID()
  var created = Date()
  var statement = ""
  var category = 9
  var sources = [UUID]()
  var confirmed = false
  var updated = Date()
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "statement": statement,
      "category": category, "sources": sources.map(\.uuidString), "confirmed": confirmed,
      "updated": updated.ISO8601Format(),
    ]
  }
}
@Model final class BehavioralExperiment {
  var id = UUID()
  var created = Date()
  var title = ""
  var detail = ""
  var hypothesis = ""
  var days = 7
  var metric = 1
  var assessment = ""
  var decision = ""
  @Relationship(deleteRule: .cascade) var logs = [ExperimentLog]()
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "title": title, "detail": detail,
      "hypothesis": hypothesis, "days": days, "metric": metric, "assessment": assessment,
      "decision": decision, "logs": logs.map(\.archive),
    ]
  }
}
@Model final class ExperimentLog {
  var id = UUID()
  var created = Date()
  var day = ""
  var done = false
  var note = ""
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "day": day, "done": done,
      "note": note,
    ]
  }
}
@Model final class WeeklyReport {
  var id = UUID()
  var created = Date()
  var end = Date()
  var text = ""
  var sources = [UUID]()
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "end": end.ISO8601Format(),
      "text": text, "sources": sources.map(\.uuidString),
    ]
  }
}
@Model final class PodcastEpisode {
  var id = UUID()
  var created = Date()
  var end = Date()
  var script = ""
  var lang = "en"
  var sources = [UUID]()
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "end": end.ISO8601Format(),
      "script": script, "lang": lang, "sources": sources.map(\.uuidString),
    ]
  }
}
@Model final class WeekendPlan {
  var id = UUID()
  var created = Date()
  var goal = ""
  var feedback = ""
  @Relationship(deleteRule: .cascade) var activities = [WeekendActivity]()
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "goal": goal, "feedback": feedback,
      "activities": activities.map(\.archive),
    ]
  }
}
@Model final class WeekendActivity {
  var id = UUID()
  var created = Date()
  var title = ""
  var slot = 0
  var done = false
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "title": title, "slot": slot,
      "done": done,
    ]
  }
}
@Model final class KnowledgeItem {
  var id = UUID()
  var created = Date()
  var title = ""
  var content = ""
  var url = ""
  var kind = "note"
  var origin = ""
  var saved = true
  var read = false
  var result = ""
  init() {}
  var archive: [String: Any] {
    [
      "id": id.uuidString, "created": created.ISO8601Format(), "title": title, "content": content,
      "url": url, "kind": kind, "origin": origin, "saved": saved, "read": read, "result": result,
    ]
  }
}

let schema = Schema([
  UserProfile.self, AppSettings.self, DailyCheckIn.self, JournalEntry.self, JournalAudio.self,
  AIReflection.self, PersonalMemory.self, BehavioralExperiment.self, ExperimentLog.self,
  WeeklyReport.self, PodcastEpisode.self, WeekendPlan.self, WeekendActivity.self,
  KnowledgeItem.self,
])
let cal = Calendar.autoupdatingCurrent
extension Date {
  var midnight: Date { cal.startOfDay(for: self) }
  func adding(days: Int) -> Date { cal.date(byAdding: .day, value: days, to: self)! }
  var key: String {
    let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: self)
    return "\(c.year!)-\(c.month!)-\(c.day!)"
  }
  var hour: Int { cal.component(.hour, from: self) }
  var weekday: Int { cal.component(.weekday, from: self) }
}
extension ModelContext {
  func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? fetch(FetchDescriptor<T>())) ?? [] }
  func export() throws -> Data {
    let data: [String: Any] = [
      "UserProfile": try fetch(FetchDescriptor<UserProfile>()).map(\.archive),
      "AppSettings": try fetch(FetchDescriptor<AppSettings>()).map(\.archive),
      "DailyCheckIn": try fetch(FetchDescriptor<DailyCheckIn>()).map(\.archive),
      "JournalEntry": try fetch(FetchDescriptor<JournalEntry>()).map(\.archive),
      "PersonalMemory": try fetch(FetchDescriptor<PersonalMemory>()).map(\.archive),
      "BehavioralExperiment": try fetch(FetchDescriptor<BehavioralExperiment>()).map(\.archive),
      "WeeklyReport": try fetch(FetchDescriptor<WeeklyReport>()).map(\.archive),
      "PodcastEpisode": try fetch(FetchDescriptor<PodcastEpisode>()).map(\.archive),
      "WeekendPlan": try fetch(FetchDescriptor<WeekendPlan>()).map(\.archive),
      "KnowledgeItem": try fetch(FetchDescriptor<KnowledgeItem>()).map(\.archive),
    ]
    return try JSONSerialization.data(withJSONObject: data, options: .prettyPrinted)
  }
  func erase() throws {
    for item in try fetch(FetchDescriptor<UserProfile>()) { delete(item) }
    for item in try fetch(FetchDescriptor<AppSettings>()) { delete(item) }
    for item in try fetch(FetchDescriptor<DailyCheckIn>()) { delete(item) }
    for item in try fetch(FetchDescriptor<JournalEntry>()) { delete(item) }
    for item in try fetch(FetchDescriptor<PersonalMemory>()) { delete(item) }
    for item in try fetch(FetchDescriptor<BehavioralExperiment>()) { delete(item) }
    for item in try fetch(FetchDescriptor<WeeklyReport>()) { delete(item) }
    for item in try fetch(FetchDescriptor<PodcastEpisode>()) { delete(item) }
    for item in try fetch(FetchDescriptor<WeekendPlan>()) { delete(item) }
    for item in try fetch(FetchDescriptor<KnowledgeItem>()) { delete(item) }
    try save()
  }
}
extension PersonalMemory { var evidence: Int { sources.count } }
extension BehavioralExperiment {
  var end: Date { created.midnight.adding(days: days) }
  var day: Int {
    min(
      days, (cal.dateComponents([.day], from: created.midnight, to: Date().midnight).day ?? 0) + 1)
  }
  var count: Int { logs.filter(\.done).count }
}
