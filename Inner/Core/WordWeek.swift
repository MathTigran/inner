import Foundation
import SwiftData

// A day is counted once even when several notes were saved. Never pass model
// objects across actors. The reader needs at most two sets of seven local dates.
struct WordNote: Identifiable, Sendable {
  let id: UUID
  let created: Date
  let day: Date
  let text: String

  init?(_ note: JournalEntry, now: Date) {
    guard !note.draft, !note.isPrivateOnly, note.created <= now,
          let body = note.bodyText.cleaned else { return nil }
    if note.audio != nil && note.actionText == body &&
        ["Voice note", "Голосовая заметка", "Голосовая запись"].contains(body) { return nil }
    id = note.id
    created = note.created
    day = note.created.midnight
    text = body
  }
}

struct WritingDays: Sendable {
  private(set) var notes = [WordNote]()
  private(set) var dates = [Date]()
  var ready: Bool { dates.count >= 7 }

  // Bounded fetches keep the rest of the journal out of memory on older phones.
  @MainActor static func read(_ db: ModelContext, limit: Int, now: Date = Date()) throws -> WritingDays {
    var request = FetchDescriptor<JournalEntry>(predicate: #Predicate {
      !$0.draft && ($0.excludeStats == nil || $0.excludeStats == false) && $0.bodyText != ""
    }, sortBy: [SortDescriptor(\.created, order: .reverse)])
    request.fetchLimit = 32
    var result = WritingDays()
    while true {
      let page = try db.fetch(request)
      for entry in page {
        guard let note = WordNote(entry, now: now) else { continue }
        if result.dates.last != note.day {
          if result.dates.count == limit { return result }
          result.dates.append(note.day)
        }
        result.notes.append(note)
      }
      if page.count < 32 { return result }
      request.fetchOffset = (request.fetchOffset ?? 0) + page.count
    }
  }

  func shouldOffer(after lastRead: Date?) -> Bool {
    guard ready else { return false }
    guard let lastRead else { return true }
    return dates[6] > lastRead.midnight
  }
}

struct WordWeek: Sendable {
  struct Result: Identifiable, Sendable {
    let word: String
    let count: Int
    let daily: [Int]
    let hits: [UUID: Int]
    let previousDays: Int?
    let previousSources: [WordNote]
    var days: Int { daily.filter { $0 > 0 }.count }
    var id: String { word }
  }
  let dates: [Date]
  let notes: [WordNote]
  let words: [Result]
  let tied: Bool

  // Exact forms only. Do not combine related words or guess a sentiment.
  private static let stop = Set("""
  the and but for not you your yours our ours they them their him her she its his are were was
  been have has had having did does can could should would will shall may might must with from
  this that these those about just who how when where why what which into than then very also
  there here really more less much many some most too all any only such even quite now because
  before after out over off through again still today yesterday tomorrow every like want got get
  going went back one two three don didn isn wasn couldn won being own myself need think feel felt
  something anything first last time day well это как что так вот мне для был была были было его
  она они меня нас себя себе или кто вам мои мой моя моё мое наш уже нет есть ещё еще раз всегда
  тоже когда чтобы где очень опять просто если про чем там тут всё все теперь потом сегодня вчера
  завтра каждый который пока этих этот этой этом только даже после перед весь надо нужно потому
  при будет быть буду один два три совсем хочу день время думаю вроде почему больше меньше вообще
  такой такая кажется них увы слишком много мало тогда сейчас однако обычно снова редко иногда
  затем здесь точно обе каждого дальше назад других другие которой которые своим свои свою моей
  можно чего такими сами казалось сделать сделала сделал несколько именно самое почти ведь также
  чуть может самом another sometimes almost same next often thing tried made always nearly
  """.split(whereSeparator: \.isWhitespace).map(String.init))

  static func tokens(_ text: String) -> [String] {
    var result = [String]()
    for chunk in text.split(whereSeparator: \.isWhitespace) {
      if chunk.contains("@") || chunk.contains("/") || chunk.contains(where: \.isNumber) || chunk.lowercased().hasPrefix("www.") { continue }
      for token in chunk.split(whereSeparator: { !$0.isLetter }) {
        guard (3...40).contains(token.count) else { continue }
        let word = token.lowercased()
        if !stop.contains(word) { result.append(word) }
      }
    }
    return result
  }

  static func analyze(_ window: WritingDays) async throws -> WordWeek? {
    guard window.ready else { return nil }
    let dates = Array(window.dates.prefix(7).reversed())
    let notes = window.notes.filter { $0.day >= dates[0] }
    var counts = [String: Int]()
    var distinct = [String: Set<Date>]()
    for item in notes {
      try Task.checkCancellation()
      for word in tokens(item.text) {
        counts[word, default: 0] += 1
        distinct[word, default: []].insert(item.day)
      }
    }
    let ranking = counts.keys.filter { counts[$0, default: 0] > 1 }.sorted {
      let a = counts[$0, default: 0], b = counts[$1, default: 0]
      if a != b { return a > b }
      let x = distinct[$0]?.count ?? 0, y = distinct[$1]?.count ?? 0
      return x == y ? $0 < $1 : x > y
    }
    let leaders = Set(ranking.prefix(3))
    var hits = [String: [UUID: Int]]()
    var earlier = [String: [WordNote]]()
    if !leaders.isEmpty {
      for item in window.notes {
        try Task.checkCancellation()
        let matches = tokens(item.text).filter { leaders.contains($0) }
        if item.day < dates[0] {
          for word in Set(matches) { earlier[word, default: []].append(item) }
        } else {
          for word in matches { hits[word, default: [:]][item.id, default: 0] += 1 }
        }
      }
    }
    let words = ranking.prefix(3).map { word -> Result in
      let sources = hits[word] ?? [:]
      var byDay = [Date: Int]()
      for note in notes { byDay[note.day, default: 0] += sources[note.id] ?? 0 }
      return Result(word: word, count: counts[word] ?? 0, daily: dates.map { byDay[$0] ?? 0 },
                    hits: sources, previousDays: window.dates.count == 14 ? Set((earlier[word] ?? []).map(\.day)).count : nil,
                    previousSources: earlier[word] ?? [])
    }
    return WordWeek(dates: dates, notes: notes, words: words,
                    tied: words.count > 1 && words[0].count == words[1].count)
  }
}
