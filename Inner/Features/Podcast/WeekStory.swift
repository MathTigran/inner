import AVFoundation
import SwiftData
import SwiftUI

// Every spoken passage is generated from a visible selection. First-person
// language only occurs in an attributed quotation. No inferred gender or mood.
struct WeekStory {
  struct Passage {
    let source: UUID?
    let words: String
  }
  var passages: [Passage] = []
  var sources: [UUID] { passages.compactMap(\.source) }

  static func candidates(_ entries: [JournalEntry], during interval: DateInterval) -> [JournalEntry] {
    var seen = Set<UUID>()
    return entries.filter { note in
      !note.draft && !note.isPrivateOnly && note.created >= interval.start && note.created < interval.end
        && (note.bodyText.cleaned != nil || note.benefit != nil || note.difference != nil ||
            (note.isDecision && (note.audio == nil || note.expectation?.cleaned != nil)))
        && seen.insert(note.id).inserted
    }.sorted { $0.created < $1.created }
  }

  init(notes: [JournalEntry], excluding hidden: Set<UUID>, name: String, language: String) {
    let selected = notes.filter { !$0.draft && !$0.isPrivateOnly && !hidden.contains($0.id) }
    guard let first = selected.first else { return }
    let ru = language == "ru"
    let locale = Locale(identifier: ru ? "ru_RU" : "en_US")
    let who = name.cleaned ?? (ru ? "Автор дневника" : "The writer")
    let day = { (date: Date) in date.formatted(.dateTime.day().month(.wide).locale(locale)) }
    let quote = { (text: String) in ru ? "«\(text)»" : "“\(text)”" }
    let threads = Dictionary(grouping: selected.filter { $0.followUpTo != nil && $0.benefit != nil },
                             by: { $0.followUpTo! })
    let recurring = selected.first { $0.isDecision && (threads[$0.id]?.count ?? 0) >= 2 }
    var intro = ru
      ? "Посмотрим на эту неделю со стороны. \(who) ведёт дневник. Эта история начинается \(day(first.created))."
      : "Let’s look at the week from a little distance. \(who) keeps a journal. This story begins on \(day(first.created))."
    if recurring != nil {
      intro += ru ? " Среди этих записей есть идея, к которой автор возвращается несколько раз. Как она покажет себя на деле?"
        : " One idea keeps coming up in these entries. How will it work out in practice?"
    }
    passages.append(Passage(source: nil, words: intro))
    var previous = first.created
    var ordinary = 0
    var experiments = [UUID: String]()
    var visits = Set<UUID>()
    var linked = false
    for (index,note) in selected.enumerated() {
      var lead = ""
      if index > 0 {
        if cal.isDate(previous, inSameDayAs: note.created) {
          lead = ru ? "В тот же день. " : "That same day. "
        } else { lead = day(note.created) + ". " }
      }
      previous = note.created
      var parts = [String]()
      if note.isDecision {
        let action = quote(note.decisionName)
        if note.situation != true { experiments[note.id] = action }
        if note.situation == true {
          parts.append(ru ? "\(who) описывает предстоящее событие. \(action)" : "\(who) describes an upcoming event. \(action)")
        } else {
          parts.append(ru ? "\(who) записывает идею для проверки. \(action)" : "\(who) puts an idea to the test. The plan reads, \(action)")
        }
        if let expectation = note.expectation?.cleaned {
          parts.append(ru ? "Вот ожидание из записи. \(quote(expectation))" : "The hope at the time, in the writer’s words, is \(quote(expectation))")
        }
        if let body = note.bodyText.cleaned, body != note.decisionName.cleaned {
          parts.append(ru ? "В той же записи есть подробность. \(quote(body))" : "The same entry adds a detail. \(quote(body))")
        }
      } else {
        if let id = note.followUpTo, let idea = experiments[id] {
          linked = true
          let firstVisit = visits.insert(id).inserted
          parts.append(ru
            ? (firstVisit ? "\(who) возвращается к идее \(idea)" : "\(who) снова описывает опыт с идеей \(idea)")
            : (firstVisit ? "\(who) returns to the idea \(idea)" : "\(who) checks in again on \(idea)"))
        } else if note.benefit != nil {
          parts.append(ru ? "\(who) отмечает результат эксперимента" : "\(who) records an experiment outcome")
        } else {
          let phrases = ru
            ? ["\(who) описывает этот день так", "В дневнике появляется ещё одна деталь", "\(who) оставляет себе несколько слов"]
            : ["\(who) describes the day in these words", "Another detail makes it into the journal", "\(who) leaves a note for later"]
          parts.append(phrases[ordinary % phrases.count])
          ordinary += 1
        }
        if let body = note.bodyText.cleaned { parts.append(quote(body)) }
        if let comparison = note.difference {
          let ruLabel = comparison == .better ? "лучше ожиданий" : comparison == .same ? "как ожидалось" : "хуже ожиданий"
          parts.append(ru ? "По оценке автора, всё прошло " + ruLabel : "In the writer’s words, " + comparison.label)
        }
        if let benefit = note.benefit {
          switch benefit {
          case .helped: parts.append(ru ? "По оценке автора, на этот раз это помогло" : "The writer found it helpful this time")
          case .unhelpful: parts.append(ru ? "В этот раз автор не отмечает пользы" : "The writer found it unhelpful this time")
          case .unsure: parts.append(ru ? "Вопрос о пользе пока остаётся открытым" : "Whether it helped is still an open question")
          case .skipped: parts.append(ru ? "В этот раз попытки не было" : "There was no attempt this time")
          }
        }
      }
      let words = parts.map { part in
        let ends = [".","!","?","…",".»","!»","?»",".”","!”","?”"]
        return ends.contains(where: { part.hasSuffix($0) }) ? part : part + "."
      }.joined(separator: " ")
      passages.append(Passage(source: note.id, words: lead + words))
    }
    if let recurring, let entries = threads[recurring.id] {
      let evidence = recurring.evidence(from: entries)
      if evidence.rated >= 2 {
        let takeaway = ru
          ? "\(who) оценивает одну и ту же идею в разные моменты. \(quote(recurring.decisionName)). Число определённых оценок — \(evidence.rated). Сколько раз это помогло, по мнению автора? \(evidence.helped)."
          : "\(who) looks at the same idea more than once. \(quote(recurring.decisionName)). Of the \(evidence.rated) clear ratings, the writer found it helpful \(evidence.helped) \(evidence.helped == 1 ? "time" : "times")."
        let contrast = evidence.helped > 0 && evidence.helped < evidence.rated
          ? (ru ? " Одна и та же идея, а впечатления разные. Чем отличались эти дни?" : " Same idea, different experiences. What else was different about those days?")
          : ""
        passages.append(Passage(source: nil, words: takeaway + contrast))
      }
    }
    let closing = linked
      ? (ru ? "Теперь рядом оказались и замысел, и то, что случилось потом. Что можно заметить с этой дистанции?"
            : "Now the original idea and what followed are side by side. What stands out from this distance?")
      : (ru ? "Здесь история на сегодня заканчивается. Что в ней вы заметили, когда услышали её со стороны?"
            : "This is where the story pauses. What did you notice hearing it from the outside?")
    passages.append(Passage(source: nil, words: closing))
  }
}

struct StoryLink: View {
  @Environment(Store.self) var s
  var body: some View {
    NavigationLink { WeekStoryView() } label: {
      HStack(spacing: 14) {
        Image(systemName: "headphones").font(.title2).foregroundStyle(Color.pine)
          .frame(width: 50,height: 50).background(Color.panel,in: Circle())
        VStack(alignment: .leading, spacing: 5) {
          Text(s.t("My week from the outside")).font(.headline)
          Text(s.t("A private podcast from your journal")).font(.subheadline).foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.footnote)
      }.foregroundStyle(Color.ink).multilineTextAlignment(.leading).tile(.lilac)
    }.accessibilityIdentifier("openWeekStory")
  }
}

struct WeekStoryView: View {
  @Environment(Store.self) var s
  @State private var end = Date()
  @State private var excluded = Set<UUID>()
  @State private var name = ""
  @State private var initialized = false
  var body: some View {
    Page {
      DatePicker(s.t("Seven days ending"), selection: $end, in: ...Date(), displayedComponents: .date)
        .onChange(of: end) { _,_ in excluded.removeAll() }
      VStack(alignment: .leading, spacing: 6) {
        Text(s.t("Narrator’s name for me (optional)")).font(.subheadline)
        TextField(s.t("Narrator’s name for me (optional)"), text: $name)
        .textFieldStyle(.roundedBorder).accessibilityIdentifier("storyName")
      }
      StoryWindow(end: end, name: name, excluded: $excluded)
    }
    .onAppear { if !initialized { name = s.profile.name; initialized = true } }
    .navigationTitle(s.t("My week from the outside")).navigationBarTitleDisplayMode(.inline)
    .privacySensitive()
  }
}

private struct StoryWindow: View {
  @Environment(Store.self) var s
  @Query private var entries: [JournalEntry]
  let interval: DateInterval
  let name: String
  @Binding var excluded: Set<UUID>

  init(end: Date, name: String, excluded: Binding<Set<UUID>>) {
    self.name = name
    _excluded = excluded
    interval = Evidence.window(days: 7, through: end)
    let start = interval.start
    let stop = interval.end
    _entries = Query(filter: #Predicate<JournalEntry> { !$0.draft && $0.created >= start && $0.created < stop },
                     sort: \.created)
  }

  var body: some View {
    let notes = WeekStory.candidates(entries, during: interval)
    let story = WeekStory(notes: notes, excluding: excluded, name: name, language: s.settings.lang)
    let byID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
    VStack(alignment: .leading, spacing: 16) {
      Text(s.t("The narrator quotes your words aloud. Check the selection and use headphones for privacy."))
        .font(.subheadline).foregroundStyle(.secondary)
      if !notes.isEmpty {
        DisclosureGroup(s.t("Choose entries") + " · \(story.sources.count)/\(notes.count)") {
          ForEach(notes) { item in
            Toggle(isOn: Binding(get: { !excluded.contains(item.id) }, set: { include in
              if include { excluded.remove(item.id) } else { excluded.insert(item.id) }
            })) {
              VStack(alignment: .leading) {
                Text(s.date(item.created)).font(.caption)
                Text(item.bodyText.cleaned ?? s.t(item.benefit?.label ?? "Voice note")).lineLimit(2)
              }
            }.padding(.vertical, 8).accessibilityIdentifier("storySource")
          }
        }.accessibilityIdentifier("storySelection")
      }
      if entries.contains(where: { !$0.isPrivateOnly && $0.audio != nil && $0.bodyText.cleaned == nil }) {
        Text(s.t("For voice notes, transcribe and save the text in Journal first.")).font(.footnote)
      }
      if story.passages.isEmpty {
        Text(s.t("Choose a journal entry with text or a result to hear a story.")).tile(.mintWash)
      } else {
        NarrationPlayer(story: story, language: s.settings.lang)
        Text(s.t("Transcript")).font(.title2.bold())
        ForEach(Array(story.passages.enumerated()), id: \.offset) { _, passage in
          VStack(alignment: .leading, spacing: 8) {
            Text(passage.words).lineSpacing(5).textSelection(.enabled)
            if let id = passage.source, let note = byID[id] {
              NavigationLink { EntryDetail(j: note) } label: {
                Label(s.date(note.created), systemImage: "book.closed").font(.footnote.bold())
              }
            }
          }
        }
      }
    }
  }
}
