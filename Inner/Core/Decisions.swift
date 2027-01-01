import Foundation
import SwiftData
import UserNotifications
import SwiftUI

enum Benefit: String, CaseIterable {
  case helped, unhelpful, unsure, skipped
  var label: String {
    switch self {
    case .helped: return "It helped"
    case .unhelpful: return "It didn't help"
    case .unsure: return "Too soon to tell"
    case .skipped: return "Didn't try"
    }
  }
  var icon: String {
    switch self {
    case .helped: return "checkmark.circle"
    case .unhelpful: return "minus.circle"
    case .unsure: return "questionmark.circle"
    case .skipped: return "arrow.forward.circle"
    }
  }
}
enum Difference: String, CaseIterable {
  case better, same, worse
  var label: String {
    switch self {
    case .better: return "Better than expected"
    case .same: return "As expected"
    case .worse: return "Worse than expected"
    }
  }
}

struct Attempt: Identifiable, Hashable {
  let id: UUID
  let date: Date
  let benefit: Benefit
}

struct Evidence {
  let attempts: [Attempt]
  init(_ input: [Attempt], interval: DateInterval? = nil) {
    var seen = Set<UUID>()
    attempts = input.filter {
      (interval?.contains($0.date) ?? true) && $0.date != interval?.end && seen.insert($0.id).inserted
    }.sorted { $0.date < $1.date }
  }
  var helped: Int { attempts.filter { $0.benefit == .helped }.count }
  var rated: Int { attempts.filter { $0.benefit == .helped || $0.benefit == .unhelpful }.count }
  var skipped: Int { attempts.filter { $0.benefit == .skipped }.count }
  var pending: Int { attempts.count - skipped - rated }
  var tried: Int { attempts.count - skipped }
  var ratedDays: Int {
    Set(attempts.compactMap { item -> Date? in
      guard item.benefit == .helped || item.benefit == .unhelpful else { return nil }
      return item.date.midnight
    }).count
  }
  // Suppress comparisons driven by many taps on one day. This is a display
  // threshold for descriptive counts, never a statistical significance test.
  func canCompare(with prior: Evidence) -> Bool { ratedDays >= 3 && prior.ratedDays >= 3 }
  static func window(days: Int, through date: Date) -> DateInterval {
    DateInterval(start: date.midnight.adding(days: 1 - days), end: date.midnight.adding(days: 1))
  }
}

extension JournalEntry {
  var isDecision: Bool { actionText != nil && followUpTo == nil && !draft }
  var decisionName: String { actionText ?? bodyText }
  var benefit: Benefit? { effect.flatMap(Benefit.init(rawValue:)) }
  var difference: Difference? { comparison.flatMap(Difference.init(rawValue:)) }
  var isPrivateOnly: Bool { excludeStats == true }
  var attempt: Attempt? {
    guard !draft, let benefit, followUpTo != nil else { return nil }
    return Attempt(id: id, date: created, benefit: benefit)
  }
  // The picker and local notifications both operate at minute precision.
  // Older saves can still carry seconds from the default picker value.
  var returnMinute: Date? {
    guard isDecision, completedOn == nil, pausedOn == nil, let revisit else { return nil }
    return Calendar.current.dateInterval(of: .minute, for: revisit)?.start
  }
  func isDue(at now: Date) -> Bool {
    guard let returnMinute else { return false }
    return returnMinute <= now
  }
  func consumeReturn(at now: Date) -> Bool {
    guard isDue(at: now) else { return false }
    revisit = nil
    notifyOnReturn = false
    return true
  }
  func setReturn(_ date: Date?, notify: Bool, now: Date = .now) {
    revisit = date.flatMap { Calendar.current.dateInterval(of: .minute, for: $0)?.start }
    notifyOnReturn = notify && (returnMinute.map { $0 > now } ?? false)
  }
  func clearDecisionLink() {
    followUpTo = nil
    effect = nil
    comparison = nil
  }
  func outcomes(from entries: [JournalEntry]) -> [JournalEntry] {
    guard isDecision else { return [] }
    return entries.filter { $0.followUpTo == id && $0.attempt != nil }
      .sorted { $0.created < $1.created }
  }
  func evidence(from entries: [JournalEntry], during interval: DateInterval? = nil) -> Evidence {
    Evidence(isPrivateOnly ? [] : outcomes(from: entries).compactMap(\.attempt), interval: interval)
  }
  var metadata: [String: Any] {
    var fields: [String: Any] = [:]
    fields["action"] = actionText
    fields["expectation"] = expectation
    fields["source"] = originLabel
    fields["returnAt"] = revisit?.ISO8601Format()
    fields["reminder"] = notifyOnReturn
    fields["pausedAt"] = pausedOn?.ISO8601Format()
    fields["completedAt"] = completedOn?.ISO8601Format()
    fields["comparison"] = comparison
    fields["benefit"] = effect
    fields["excludedFromAnalysis"] = excludeStats
    return fields
  }
}

struct ReturnPlan {
  let next: JournalEntry?
  let upcoming: Date?

  init(_ entries: [JournalEntry], now: Date) {
    let open = entries.filter { $0.isDecision && $0.pausedOn == nil && $0.completedOn == nil }
    let scheduled = open.compactMap { item in item.returnMinute.map { (item, $0) } }
    // A due review takes priority, then the nearest scheduled one, then the latest open idea.
    next = scheduled.min { $0.1 < $1.1 }?.0 ?? open.max { $0.created < $1.created }
    upcoming = scheduled.lazy.map { $0.1 }.filter { $0 > now }.min()
  }
}

struct DecisionReview {
  let roots: [JournalEntry]
  let outcomes: [UUID: [JournalEntry]]
  let compared: [JournalEntry]
  var better: Int { compared.filter { $0.difference == .better }.count }
  init(_ entries: [JournalEntry], interval: DateInterval) {
    var seen = Set<UUID>()
    let originals = entries.filter { $0.isDecision && !$0.isPrivateOnly && seen.insert($0.id).inserted }
    let results = entries.filter {
      guard let parent = $0.followUpTo else { return false }
      return !$0.isPrivateOnly && seen.contains(parent) && $0.attempt != nil && $0.created >= interval.start && $0.created < interval.end
    }
    let groups = Dictionary(grouping: results, by: { $0.followUpTo! })
    outcomes = groups
    roots = originals.filter { groups[$0.id] != nil }
    compared = originals.filter {
      guard let date = $0.completedOn, $0.expectation?.isEmpty == false, $0.difference != nil else { return false }
      return date >= interval.start && date < interval.end
    }
  }
}

@MainActor
extension Store {
  func returnLabel(_ date: Date) -> String {
    date.formatted(.dateTime.day().month().hour().minute().locale(locale))
  }
  func decisionSummary(_ data: Evidence) -> String {
    guard data.rated > 0 else { return t("No ratings yet") }
    return String(format: t("Helpful in %d of %d ratings"), data.helped, data.rated)
  }
  func compareSummary(_ review: DecisionReview) -> String {
    String(format: t("Better than expected in %d of %d completed situations"), review.better, review.compared.count)
  }
  func decisionMarkdown(_ j: JournalEntry) -> String {
    var lines = [j.id.uuidString]
    if let parent = j.followUpTo { lines.append(t("Original entry") + " · " + parent.uuidString) }
    if let action = j.actionText { lines.append(t("What I'll try") + " · " + action) }
    if let value = j.expectation { lines.append(t("My expectation") + " · " + value) }
    if let value = j.originLabel { lines.append(t("Source") + " · " + value) }
    if let value = j.revisit { lines.append(t("Revisit") + " · " + value.ISO8601Format()) }
    if let value = j.pausedOn { lines.append(t("Paused") + " · " + value.ISO8601Format()) }
    if let value = j.completedOn { lines.append(t("Finished") + " · " + value.ISO8601Format()) }
    if let value = j.benefit { lines.append(t(value.label)) }
    if let value = j.difference { lines.append(t(value.label)) }
    if j.isPrivateOnly { lines.append(t("Excluded from observations")) }
    return lines.joined(separator: "\n")
  }

  func reviewSources(_ identifiers: Set<UUID>) throws {
    for item in try db.fetch(FetchDescriptor<PersonalMemory>()) where !identifiers.isDisjoint(with: item.sources) {
      item.confirmed = false
      item.updated = .now
    }
    for item in try db.fetch(FetchDescriptor<WeeklyReport>()) where !identifiers.isDisjoint(with: item.sources) {
      db.delete(item)
    }
  }

  @discardableResult
  func updateDecision(_ root: JournalEntry, invalidate: Bool = false, change: () -> Void) -> Bool {
    do {
      change()
      if invalidate { try reviewSources([root.id]) }
      try db.save()
      return true
    } catch {
      db.rollback()
      message = t("Could not save. Please retry.")
      return false
    }
  }

  func setPaused(_ paused: Bool, for root: JournalEntry) {
    guard root.isDecision, root.completedOn == nil, (root.pausedOn != nil) != paused else { return }
    if updateDecision(root, change: {
      root.pausedOn = paused ? .now : nil
      root.revisit = nil
      root.notifyOnReturn = false
    }), !demo { DecisionNotification.cancel(root.id) }
  }

  func syncReminder(_ root: JournalEntry) async {
    guard !demo else { return }
    let center = UNUserNotificationCenter.current()
    let identifier = DecisionNotification.key(root.id)
    DecisionNotification.cancel(root.id)
    guard let when = root.returnMinute, root.notifyOnReturn == true else { return }
    do {
      guard try await center.requestAuthorization(options: [.alert, .sound]), when > .now else {
        throw CocoaError(.userCancelled)
      }
      guard root.modelContext != nil, root.returnMinute == when, root.notifyOnReturn == true else { return }
      let content = UNMutableNotificationContent()
      content.title = "theinner"
      content.body = t("A moment to look back, if you like.")
      content.sound = .default
      let parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute], from: when)
      try await center.add(UNNotificationRequest(identifier: identifier, content: content,
        trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
      if root.modelContext == nil || root.notifyOnReturn != true { DecisionNotification.cancel(root.id) }
    } catch {
      guard root.modelContext != nil, root.returnMinute == when else { return }
      root.notifyOnReturn = false
      save()
      message = t("Your date is saved. Notifications are unavailable.")
    }
  }
}

final class DecisionNotification: NSObject, UNUserNotificationCenterDelegate {
  static let shared = DecisionNotification()
  static func key(_ id: UUID) -> String { "decision." + id.uuidString }
  static func cancel(_ id: UUID) {
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [key(id)])
    center.removeDeliveredNotifications(withIdentifiers: [key(id)])
  }
  @MainActor static let route = DecisionRoute()
  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completionHandler: @escaping () -> Void) {
    let identifier = response.notification.request.identifier
    if identifier.hasPrefix("decision."), let id = UUID(uuidString: String(identifier.dropFirst(9))) {
      Task { @MainActor in Self.route.id = id }
    }
    completionHandler()
  }
}
@MainActor @Observable final class DecisionRoute {
  var id: UUID?
}
