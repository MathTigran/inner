import SwiftUI
import SwiftData

// A candidate is a suggestion, never a classification of a person's feelings.
enum PersonalRecall {
  static let groups = [
    "руководитель руководителем руководителя начальник начальника начальником босс боссом boss manager supervisor",
    "встреча встречу встречи встрече встречей встречах meeting meetings",
    "сроки сроках срока сроков дедлайн дедлайны deadline deadlines",
    "прогулка прогулку прогулки прогулке гулять walk walking walks",
    "собеседование собеседования собеседовании интервью interview interviews",
    "экзамен экзаменом экзамена экзамены exam exams",
    "разговор разговора разговором разговоре разговаривать conversation conversations",
    "проект проекта проекту проектом проекте project projects"
  ]
  static let aliases: [String:String] = {
    var map = [String:String]()
    for group in groups {
      let words = group.split(separator: " ").map(String.init)
      for word in words { map[word] = words.first }
    }
    return map
  }()
  static let vague: Set<String> = ["минут","minutes","hours","часов","недели","неделю","каждый","every","работа","работе","работы","работу","устал","устала","снова","опять","очень","боюсь","переживаю","завтра","work","again","tired","worried","feel","tomorrow","about","really","after","before","going"]
  static func terms(_ note: JournalEntry) -> [String:String] {
    var values = [String:String]()
    let text = String((note.actionText ?? "").prefix(250)) + " " + String(note.bodyText.prefix(1500))
    for word in WordWeek.tokens(text) where word.count >= 4 && !vague.contains(word) {
      values[aliases[word] ?? word] = word
    }
    return values
  }
  static func visible(_ note: JournalEntry) -> Bool {
    !note.draft && !note.isPrivateOnly && note.followUpTo == nil
  }
  static func eligible(_ old: JournalEntry, for note: JournalEntry) -> Bool {
    visible(note) && visible(old) && old.created < note.created && old.id != note.id &&
      !(note.rejectedPast ?? []).contains(old.id)
  }
  static func best(_ notes: [JournalEntry], for note: JournalEntry) -> JournalEntry? {
    guard visible(note), note.hidePast != true else { return nil }
    let keys = Set(terms(note).keys)
    var best: JournalEntry?
    var score = 0
    for old in notes where eligible(old, for: note) {
      if let id = note.pastID {
        if old.id == id { return old }
        continue
      }
      let count = keys.intersection(terms(old).keys).count
      guard count >= 2 else { continue }
      let rank = min(count, 5) + (old.completedOn != nil ? 2 : 0)
      if rank > score || (rank == score && old.created > (best?.created ?? .distantPast)) {
        score = rank
        best = old
      }
    }
    return best
  }
}

struct RecallButton: View {
  @Environment(Store.self) private var s
  @Environment(\.scenePhase) private var phase
  let note: JournalEntry
  let home: Bool
  @State private var opened = false
  var body: some View {
    if PersonalRecall.visible(note) && (!home || note.hidePast != true) {
      VStack(alignment: .leading, spacing: 10) {
        if opened || (home && s.settings.suggestPast == true) {
          RecallSearch(note: note, opened: $opened)
        } else {
          Button { opened = true } label: {
            Label(s.t(note.pastID == nil ? "What happened last time?" : "View linked experience"), systemImage: "clock.arrow.circlepath")
              .frame(minHeight: 44)
          }.accessibilityIdentifier("openRecall")
        }
      }.onChange(of: phase) { _, value in if value != .active { opened = false } }
        .onDisappear { opened = false }
    }
  }
}

private struct RecallSearch: View {
  @Environment(Store.self) private var s
  let note: JournalEntry
  @Binding var opened: Bool
  @Query private var candidates: [JournalEntry]
  @State private var picking = false

  init(note: JournalEntry, opened: Binding<Bool>) {
    self.note = note
    _opened = opened
    let before = note.created
    let predicate = #Predicate<JournalEntry> { item in
      item.created < before && item.draft == false && item.followUpTo == nil && !(item.excludeStats ?? false)
    }
    var request = FetchDescriptor<JournalEntry>(predicate: predicate, sortBy: [SortDescriptor(\JournalEntry.created, order: .reverse)])
    request.fetchLimit = 120
    if let id = note.pastID { request.predicate = #Predicate<JournalEntry> { $0.id == id } }
    _candidates = Query(request)
  }

  var body: some View {
    let source = PersonalRecall.best(candidates, for: note)
    if !opened {
      if source != nil {
        Button { opened = true } label: {
          Label(s.t(note.pastID == nil ? "Possible match · Show" : "View linked experience"), systemImage: "clock.arrow.circlepath")
        }.accessibilityIdentifier("openRecall")
      } else {
        Button(s.t("What happened last time?")) { opened = true }.accessibilityIdentifier("openRecall")
      }
    } else {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Text(s.t("Personal memory")).font(.headline)
          Spacer()
          Button { opened = false } label: {
            Image(systemName: "xmark").frame(width: 44, height: 44)
          }.accessibilityLabel(s.t("Close"))
        }
        if let source {
          RecallStory(source: source, note: note).id(source.id)
          if note.pastID == nil {
            Button(s.t("Similar · Link entries")) {
              s.updateDecision(note) { note.pastID = source.id }
            }.primaryAction().accessibilityIdentifier("confirmRecall")
          }
          Button(s.t(note.pastID == nil ? "Different situation" : "Unlink these entries")) {
            if s.updateDecision(note, change: {
              note.pastID = nil
              note.rejectedPast = (note.rejectedPast ?? []) + [source.id]
            }) { opened = false }
          }.accessibilityIdentifier("rejectRecall")
        } else {
          Text(s.t("No clear match. You can link an earlier entry yourself.")).font(.subheadline)
        }
        if note.pastID != nil && source == nil {
          Button(s.t("Unlink these entries")) { s.updateDecision(note) { note.pastID = nil; note.hidePast = nil } }
        } else if note.pastID == nil && candidates.contains(where: { PersonalRecall.visible($0) }) {
          Button(s.t("Choose an earlier entry")) { picking = true }
            .sheet(isPresented: $picking) {
              NavigationStack {
                List(candidates.filter { PersonalRecall.visible($0) }) { item in
                  Button {
                    if s.updateDecision(note, change: {
                      note.rejectedPast?.removeAll { $0 == item.id }
                      note.pastID = item.id
                      note.hidePast = nil
                    }) { picking = false }
                  } label: {
                    VStack(alignment: .leading) {
                      Text(item.created, style: .date).font(.caption)
                      Text(item.shortPreview(s)).lineLimit(3)
                    }
                  }
                }.navigationTitle(s.t("Choose an earlier entry"))
                  .toolbar { Button(s.t("Close")) { picking = false } }
              }
            }
        }
        if note.pastID == nil {
          Button(s.t(note.hidePast == true ? "Allow matches again" : "Stop suggesting for this entry")) {
            if s.updateDecision(note, change: { note.hidePast = note.hidePast != true }) { opened = false }
          }.font(.footnote)
        }
      }.tile(.lilac)
    }
  }
}

private struct RecallStory: View {
  @Environment(Store.self) private var s
  let source: JournalEntry
  let note: JournalEntry
  @Query private var outcomes: [JournalEntry]
  init(source: JournalEntry, note: JournalEntry) {
    self.source = source
    self.note = note
    let id = source.id
    let before = note.created
    let predicate = #Predicate<JournalEntry> { item in
      item.followUpTo == id && item.draft == false && item.created < before && !(item.excludeStats ?? false)
    }
    var request = FetchDescriptor<JournalEntry>(predicate: predicate, sortBy: [SortDescriptor(\JournalEntry.created, order: .reverse)])
    request.fetchLimit = 1
    _outcomes = Query(request)
  }
  var body: some View {
    if PersonalRecall.eligible(source, for: note) {
      if note.pastID == source.id {
        Label(s.t("Linked by you"), systemImage: "link").accessibilityIdentifier("linkedRecall")
      } else {
        let old = PersonalRecall.terms(source)
        let words = PersonalRecall.terms(note).filter { old[$0.key] != nil }.values.sorted().prefix(4)
        Text(s.t("Shared topics") + " · " + words.joined(separator: ", ")).font(.caption)
      }
      row(source)
      if let outcome = outcomes.first, !outcome.draft && !outcome.isPrivateOnly {
        Text(s.t("Latest follow-up at the time")).font(.subheadline.bold())
        row(outcome)
        if let rating = outcome.benefit?.label ?? outcome.difference?.label {
          Text(s.t("Your rating") + " · " + s.t(rating)).font(.subheadline.bold())
        }
      } else {
        Text(s.t("No outcome recorded by then.")).font(.subheadline)
      }
    }
  }
  private func row(_ item: JournalEntry) -> some View {
    NavigationLink { EntryDetail(j: item) } label: {
      VStack(alignment: .leading, spacing: 5) {
        Label(item.created.formatted(.dateTime.year().month().day().locale(s.locale)), systemImage: "book.closed").font(.caption.bold())
        if let text = item.actionText?.cleaned ?? item.bodyText.cleaned {
          Text(String(text.prefix(220))).lineLimit(5).foregroundStyle(Color.ink)
        } else if item.audio != nil || item.hasPhoto == true {
          Text(item.shortPreview(s)).foregroundStyle(Color.ink)
        }
      }.multilineTextAlignment(.leading)
    }
  }
}
