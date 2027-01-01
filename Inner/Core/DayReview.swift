import Foundation
import SwiftData

/// A live, local projection. Never concatenate or replace the originals.
struct DayReview {
  let notes: [JournalEntry]
  let tomorrow: JournalEntry?
  let recurring: String?
  let mentions: [JournalEntry]
  let earlier: [JournalEntry]
  let highlight: JournalEntry?

  init(entries: [JournalEntry], day: Date, now: Date = .now) {
    let start = day.midnight, end = start.adding(days: 1)
    let cut = end.adding(days: 1)
    let visible = entries.filter { !$0.draft && !$0.isPrivateOnly && $0.created <= now }
    let today = visible.filter { $0.created >= start && $0.created < end }
      .sorted { $0.created < $1.created }
    notes = today
    highlight = today.last { $0.broughtJoy == true }
    tomorrow = visible.filter { item in
      guard let date = item.returnMinute else { return false }
      return date >= end && date < cut
    }.min { ($0.returnMinute ?? .distantFuture) < ($1.returnMinute ?? .distantFuture) }

    // One vote per entry. A long transcript cannot create a pattern by itself.
    let previousStart = start.adding(days: -7)
    var sources = [String: [JournalEntry]]()
    for entry in today {
      guard let text = WordNote(entry, now: now)?.text else { continue }
      for token in Set(WordWeek.tokens(text)) { sources[token, default: []].append(entry) }
    }
    let winner = sources.keys.filter { (sources[$0]?.count ?? 0) > 1 }.sorted {
      let a = sources[$0]?.count ?? 0, b = sources[$1]?.count ?? 0
      return a == b ? $0 < $1 : a > b
    }.first
    recurring = winner
    mentions = winner.flatMap { sources[$0] } ?? []
    if let winner {
      earlier = visible.filter {
        guard $0.created >= previousStart, $0.created < start,
              let text = WordNote($0, now: now)?.text else { return false }
        return WordWeek.tokens(text).contains(winner)
      }.sorted { $0.created > $1.created }
    } else { earlier = [] }
  }
}

struct JoyReview {
  let moments: [JournalEntry]
  let days: Int
  let word: String?
  let sources: [JournalEntry]
  let sharedDays: Int

  init(entries: [JournalEntry], now: Date = .now) {
    let marked = entries.filter { !$0.draft && !$0.isPrivateOnly && $0.broughtJoy == true && $0.created <= now }
    moments = marked
    days = Set(marked.map { $0.created.midnight }).count
    var votes = [String: Set<Date>]()
    for entry in marked {
      guard let text = WordNote(entry, now: now)?.text else { continue }
      for token in Set(WordWeek.tokens(text)) { votes[token, default: []].insert(entry.created.midnight) }
    }
    let winner = votes.keys.filter { (votes[$0]?.count ?? 0) > 1 }.sorted {
      let a = votes[$0]?.count ?? 0, b = votes[$1]?.count ?? 0
      return a == b ? $0 < $1 : a > b
    }.first
    word = winner
    sharedDays = winner.flatMap { votes[$0]?.count } ?? 0
    if let winner {
      sources = marked.filter { WordWeek.tokens($0.bodyText).contains(winner) }
    } else { sources = [] }
  }
}

extension Store {
  // A return in the existing experiment list. No notification or permission prompt.
  func planTomorrow(_ text: String, now: Date = .now) throws {
    guard let idea = text.cleaned else { return }
    let tomorrow = now.midnight.adding(days: 1)
    let time = cal.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    let entry = JournalEntry()
    entry.created = now
    entry.draft = false
    entry.bodyText = idea
    entry.actionText = idea
    entry.setReturn(time, notify: false, now: now)
    db.insert(entry)
    do { try db.save() } catch { db.delete(entry); throw error }
  }
}

/// Keep both ends of the scale visible. Missing check-ins are never scores.
struct MoodWindow {
  let records: [DailyCheckIn]
  let low: Int
  let high: Int

  init(_ checks: [DailyCheckIn], start: Date, days: Int) {
    var byDay = [String: DailyCheckIn]()
    for row in checks where (1...5).contains(row.values.first ?? 0) { byDay[row.day] = row }
    let valid = (0..<days).compactMap { byDay[start.adding(days: $0).key] }
    records = valid
    low = valid.filter { $0.values[0] <= 2 }.count
    high = valid.filter { $0.values[0] >= 4 }.count
  }
}
