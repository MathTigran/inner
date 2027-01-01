import SwiftData
import SwiftUI

struct WordWeekLink: View {
  @Environment(Store.self) private var store
  @Environment(\.scenePhase) private var phase
  let home: Bool
  @State private var dates = [Date]()
  @State private var present = false
  @State private var error = false
  @State private var offered = false

  private func refresh() {
    do {
      let days = try WritingDays.read(store.db, limit: 7)
      dates = days.dates
      offered = days.shouldOffer(after: store.settings.wordWeekViewed)
      error = false
    } catch {
      self.error = true
      offered = false
      dates = []
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if dates.count == 7 && (!home || offered) {
        Button { present = true } label: {
          HStack(spacing: 14) {
            Image(systemName: "text.quote").font(.title2).foregroundStyle(Color.pine)
              .frame(width: 40, height: 40).background(Color.panel, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
              Text(store.t(home ? "Your seven-day insight is ready" : "In your own words")).font(.headline)
              Text(store.t("Which words kept coming back?")).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.bold())
          }.multilineTextAlignment(.leading).tile(.mintWash)
        }.buttonStyle(.plain).accessibilityIdentifier(home ? "wordInvite" : "wordReview")
      } else if !home && !dates.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          Text(store.t("In your own words")).font(.headline)
          ProgressView(value: Double(dates.count), total: 7).tint(Color.pine)
          Text(String(format: store.t("Days with writing: %d of 7. A gap is fine. Text and saved transcripts count."), dates.count))
            .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("wordProgress")
        }.tile(.mintWash)
      } else if !home && error {
        Button(store.t("Retry reading entries"), action: refresh)
      }
    }
    .onAppear(perform: refresh)
    .onChange(of: phase) { _, value in if value == .active { refresh() } }
    .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: store.db)) { _ in refresh() }
    .sheet(isPresented: $present, onDismiss: refresh) {
      NavigationStack { WordWeekView() }
    }
  }
}

struct WordWeekView: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var report: WordWeek?
  @State private var finished = false
  @State private var failed = false
  @State private var selection = ""
  @State private var revision = UUID()
  @State private var sourceID: UUID?

  var body: some View {
    Page {
      if let report {
        let start = report.dates[0]
        let end = report.dates[6]
        Text(store.date(start) + " – " + store.date(end)).font(.subheadline).foregroundStyle(.secondary)
        if let leading = report.words.first {
          let current = report.words.first { $0.id == selection } ?? leading
          WordHighlight(report: report, result: current)
          if report.words.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
              HStack {
                ForEach(report.words) { item in
                  Button {
                    selection = item.id
                  } label: {
                    Text(item.word).font(.subheadline.weight(.medium))
                      .padding(.horizontal, 15).frame(minHeight: 44)
                      .background(current.id == item.id ? Color.mintWash : Color.panel, in: Capsule())
                  }.accessibilityAddTraits(current.id == item.id ? .isSelected : [])
                }
              }
            }
          }
          WordQuestion(result: current) { revision = UUID() }.id(current.id)
          Text(store.t("Where you wrote it")).font(.title3.bold())
          ForEach(report.notes) { note in
            if let count = current.hits[note.id] {
              row(note, word: current.word, count: count)
            }
          }
          if let previous = current.previousDays {
            DisclosureGroup(store.t("Previous seven writing days") + " · \(previous)/7") {
              if previous == 0 { Text(store.t("No matches in that period.")).font(.subheadline) }
              ForEach(current.previousSources) { note in row(note, word: current.word) }
            }.id(current.word)
          }
        } else {
          VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "quote.opening").font(.title).foregroundStyle(Color.pine)
            Text(store.t("No repeated words stood out.")).font(.title2.bold())
            Text(store.t("Which moment would you like to keep from these seven days?"))
          }.tile(.mintWash)
          ForEach(report.notes) { note in row(note, word: "") }
        }
        DisclosureGroup(store.t("How the words were counted")) {
          Text(store.t("The last seven dates with writing count, even with gaps. We count exact words of three or more letters, ignoring case and common filler words. Different endings count separately. Drafts, excluded entries, prompts and tags stay out. Frequency alone cannot tell you how you felt."))
            .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
        }
      } else if failed {
        Button(store.t("Retry reading entries")) { revision = UUID() }
      } else if finished {
        Text(store.t("This insight needs seven days with writing."))
      } else { ProgressView() }
    }
    .navigationTitle(store.t("In your own words")).navigationBarTitleDisplayMode(.inline)
    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(store.t("Close")) { dismiss() } } }
    .navigationDestination(item: $sourceID) { id in WordSource(id: id) }
    .onChange(of: sourceID) { _, id in if id == nil { revision = UUID() } }
    .task(id: revision) {
      finished = false
      failed = false
      report = nil
      do {
        let window = try WritingDays.read(store.db, limit: 14)
        let result = try await WordWeek.analyze(window)
        try Task.checkCancellation()
        report = result
        if let end = result?.dates.last, end != store.settings.wordWeekViewed {
          store.settings.wordWeekViewed = end
          store.save()
        }
        finished = true
      } catch is CancellationError { return }
      catch { failed = true }
    }
  }

  private func row(_ note: WordNote, word: String, count: Int? = nil) -> some View {
    Button { sourceID = note.id } label: {
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text(store.returnLabel(note.created))
          Spacer()
          if let count { Text("×\(count)").monospacedDigit() }
          Image(systemName: "chevron.right")
        }.font(.caption.weight(.medium))
        Text(excerpt(note.text, word: word)).lineLimit(3).foregroundStyle(Color.ink)
      }.multilineTextAlignment(.leading).frame(minHeight: 44).padding(.vertical, 4)
    }.accessibilityIdentifier("wordSource")
  }

  private func excerpt(_ text: String, word: String) -> String {
    guard !word.isEmpty, let match = text.split(whereSeparator: \.isWhitespace).first(where: {
      WordWeek.tokens(String($0)).contains(word)
    }), let range = match.split(whereSeparator: { !$0.isLetter }).first(where: {
      $0.lowercased() == word
    })?.startIndex else {
      return String(text.prefix(160))
    }
    let before = text[..<range]
    let after = text[range...]
    let lead = before.prefix(37).count > 36 ? "…" : ""
    return lead + String(before.suffix(36)) + String(after.prefix(110))
  }
}

private struct WordSource: View {
  @Environment(Store.self) private var store
  @Query private var matching: [JournalEntry]
  init(id: UUID) {
    _matching = Query(filter: #Predicate<JournalEntry> { $0.id == id })
  }
  var body: some View {
    if let note = matching.first, !note.draft && !note.isPrivateOnly { EntryDetail(j: note) }
    else { Text(store.t("This entry is no longer included.")) }
  }
}

private struct WordHighlight: View {
  @Environment(Store.self) private var store
  let report: WordWeek
  let result: WordWeek.Result
  var heading: String {
    if result.count != report.words.first?.count { return "Another word you used" }
    return report.tied ? "One of your most frequent words" : "Your most frequent word"
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(store.t(heading)).font(.subheadline.weight(.medium)).foregroundStyle(Color.pine)
      Text(store.settings.lang == "ru" ? "«" + result.word + "»" : "“" + result.word + "”")
        .font(.system(.largeTitle, design: .serif).weight(.medium))
        .accessibilityLabel(result.word)
        .accessibilityIdentifier("leadingWord")
      Text(String(format: store.t("Mentions: %d · Entries: %d · Days: %d of 7"),
                  result.count, result.hits.count, result.days))
        .font(.subheadline).accessibilityIdentifier("wordCount")
      HStack(alignment: .bottom, spacing: 5) {
        ForEach(report.dates.indices, id: \.self) { i in
          let date = report.dates[i]
          let number = result.daily[i]
          VStack(spacing: 5) {
            Text("\(number)").font(.caption2.monospacedDigit())
            Capsule().fill(number == 0 ? Color.secondary.opacity(0.25) : Color.pine)
              .frame(width: 10, height: number == 0 ? 3 : 10 + 48 * CGFloat(number) / CGFloat(result.daily.max() ?? 1))
            Text(date.formatted(.dateTime.day().locale(store.locale))).font(.caption)
          }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore)
            .accessibilityLabel(store.date(date) + " · \(number)")
        }
      }.padding(.top, 4)
      if let before = result.previousDays {
        Text(String(format: store.t("Days mentioning this word: %d of 7 previously, %d of 7 now."), before, result.days))
          .font(.footnote).foregroundStyle(Color.ink.opacity(0.82))
      }
    }.tile(.mintWash)
  }
}

private struct WordQuestion: View {
  @Environment(Store.self) private var store
  let result: WordWeek.Result
  let onFinish: () -> Void
  private var question: String {
    if result.days == 1 { return "All mentions fall on one day. What made it stand out?" }
    if ["work","office","boss","работа","работе","работы","работу","работой","офис","начальник"].contains(result.word) {
      return "What followed you home from work? What could wait until tomorrow?"
    }
    if ["decision","choice","решение","решения","выбор"].contains(result.word) {
      return "What were you expecting when you made that choice? What happened?"
    }
    if let before = result.previousDays, before != result.days {
      return "What was different between these two periods?"
    }
    return "What do these moments have in common?"
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(store.t(question)).font(.headline)
      ComposeButton(prompt: "“" + result.word + "” · " + store.t(question), voice: false,
                    label: store.t("Write a reflection"), onFinish: onFinish)
    }
  }
}
