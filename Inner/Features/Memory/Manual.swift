import SwiftData
import SwiftUI

let categories = [
  "What gives me energy", "What drains my energy", "How I work best", "How I recover",
  "My routines", "My goals", "My stress triggers", "Things I enjoy", "Things that help me focus",
  "Lessons I've learned about myself",
]
extension Store {
  func supportingEntries(_ memory: PersonalMemory) -> [JournalEntry] {
    let ids = memory.sources
    guard !ids.isEmpty else { return [] }
    let request = FetchDescriptor<JournalEntry>(predicate: #Predicate { ids.contains($0.id) },
                                                sortBy: [SortDescriptor(\.created)])
    return (try? db.fetch(request)) ?? []
  }
}

struct LessonButton: View {
  @Environment(Store.self) private var s
  let sourceIDs: [UUID]
  @State private var opened = false
  @State private var text = ""
  @State private var saved = false
  @State private var category = 9
  @State private var failed = false
  var body: some View {
    if saved {
      NavigationLink(s.t("View my takeaways")) { UserManualView() }.accessibilityIdentifier("viewTakeaway")
    } else {
      Button { opened = true } label: {
        Label(s.t("Add a takeaway"),systemImage: "square.and.pencil")
      }.accessibilityIdentifier("addTakeaway")
      .sheet(isPresented: $opened) {
        NavigationStack {
          Form {
            Section {
              TextField(s.t("What helped or didn't work?"), text: $text, axis: .vertical)
                .lineLimit(3...8).accessibilityIdentifier("takeawayText")
              Picker(s.t("Topic"), selection: $category) {
                ForEach(categories.indices, id: \.self) { i in Text(s.t(categories[i])).tag(i) }
              }
            } footer: {
              Text(s.t("Example takeaway"))
              if !sourceIDs.isEmpty { Text(s.t("Supporting entries") + " · \(sourceIDs.count)") }
            }
            if failed { Text(s.t("Could not save. Please retry.")).foregroundStyle(.red) }
          }.navigationTitle(s.t("Add a takeaway")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .cancellationAction) { Button(s.t("Cancel")) { opened = false } }
              ToolbarItem(placement: .confirmationAction) {
                Button(s.t("Save")) {
                  guard let content = text.cleaned else { return }
                  let item = PersonalMemory()
                  item.statement = content
                  item.category = category
                  item.sources = sourceIDs
                  item.confirmed = true
                  let linked = s.supportingEntries(item)
                  guard linked.count == sourceIDs.count && !linked.contains(where: { $0.draft || $0.isPrivateOnly })
                  else { failed = true; return }
                  s.db.insert(item)
                  do { try s.db.save(); opened = false; saved = true }
                  catch { s.db.rollback(); failed = true }
                }.disabled(text.cleaned == nil).accessibilityIdentifier("saveTakeaway")
              }
            }
        }.interactiveDismissDisabled(text.cleaned != nil)
      }
    }
  }
}

struct Manual: View {
  @Environment(Store.self) var s
  @Query(sort: \PersonalMemory.updated, order: .reverse) var memories: [PersonalMemory]
  var source: UUID?
  var body: some View {
    let items = memories.filter { source == nil || $0.sources.contains(source!) }
    if source == nil && items.isEmpty {
      Text(s.t("Save a lesson from an experiment to see it here."))
    }
    ForEach(items.sorted { $0.confirmed && !$1.confirmed }) { m in MemoryRow(m: m, links: source == nil) }
  }
}
struct MemoryRow: View {
  @Environment(Store.self) var s
  @Bindable var m: PersonalMemory
  var links: Bool
  @State private var edit = false
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(
        s.t(m.confirmed ? "Confirmed" : "Suggestion"),
        systemImage: m.confirmed ? "checkmark.seal" : "sparkles"
      ).font(.caption.bold())
      if edit {
        TextField(s.t("Memory"), text: $m.statement, axis: .vertical)
        Picker(s.t("Topic"), selection: $m.category) {
          ForEach(categories.indices, id: \.self) { i in Text(s.t(categories[i])).tag(i) }
        }
      } else {
        Text(s.t(categories[categories.indices.contains(m.category) ? m.category : 9])).font(.headline)
        Text(m.statement)
      }
      Text(s.date(m.updated) + " · " + s.t("Supporting entries") + " · \(m.evidence)").font(.caption)
      let sources = s.supportingEntries(m)
      if links {
        ForEach(sources) { j in
          NavigationLink(s.date(j.created) + " · " + (j.benefit.map { s.t($0.label) } ?? String(j.decisionName.prefix(35)))) { EntryDetail(j: j) }
        }
      }
      if sources.contains(where: \.isPrivateOnly) {
        Text(s.t("Excluded from observations")).font(.footnote)
      }
      HStack {
        if m.confirmed {
          Button(s.t("Unconfirm")) {
            m.confirmed = false
            m.updated = .now
            s.save()
          }.accessibilityIdentifier("unconfirmLesson")
        } else {
          Button(s.t("Confirm")) {
            m.confirmed = true
            m.updated = Date()
            s.save()
          }.disabled(m.statement.cleaned == nil || sources.count != m.sources.count || sources.contains(where: \.isPrivateOnly))
        }
        Button(s.t(edit ? "Save" : "Edit")) {
          edit.toggle()
          m.updated = Date()
          s.save()
        }.disabled(edit && m.statement.isEmpty)
      }
      Remove(s.t(m.confirmed ? "Delete" : "Reject")) {
        s.db.delete(m)
        s.save()
      }
    }.tile()
  }
}
extension JournalEntry {
  // The seven complete calendar days before today, including voice-only entries.
  static func recentForReview(in entries: [JournalEntry], now: Date) -> JournalEntry? {
    let end = now.midnight
    let start = end.adding(days: -7)
    let answered = Set(entries.filter { !$0.draft }.compactMap(\.followUpTo))
    return entries.lazy.filter {
      !$0.draft && !$0.isPrivateOnly && !$0.isDecision && $0.followUpTo == nil && !answered.contains($0.id)
        && $0.created >= start && $0.created < end
    }
      .max { $0.created < $1.created }
  }
}

struct Suggestion: View {
  @Environment(Store.self) var s
  @Query(sort: \JournalEntry.created, order: .reverse) var entries: [JournalEntry]
  @Query var checks: [DailyCheckIn]
  @Query var experiments: [BehavioralExperiment]
  @Query var memories: [PersonalMemory]
  @State private var reviewHiddenOn = ""
  init() {
    let earliest = Date().midnight.adding(days: -6)
    let reviewStart = earliest.adding(days: -1)
    _entries = Query(
      filter: #Predicate<JournalEntry> { $0.created >= reviewStart && !$0.draft }, sort: \.created,
      order: .reverse)
    _checks = Query(filter: #Predicate<DailyCheckIn> { $0.created >= earliest })
  }
  var body: some View {
    let today = Date()
    let check = checks.first { $0.day == today.key }
    let work = entries.prefix(while: { $0.created >= today.midnight.adding(days: -6) }).filter {
      !$0.draft && !$0.isPrivateOnly
        && ($0.bodyText.localizedCaseInsensitiveContains("work") || $0.bodyText.contains("работ"))
    }.count
    let tired = (check?.values[1] ?? 3) < 3 || (check?.values[2] ?? 3) > 3
    let active = experiments.first { $0.decision.isEmpty && $0.end > today }
    let focus = s.profile.goals.contains(goals[7])
    let idea =
      active?.title
      ?? s.t(
        tired || (work > 0 && today.hour >= 16)
          ? walk
          : focus && today.hour < 12 ? morning : "Plan one priority before closing your laptop")
    if s.settings.dismissed != today.key {
      VStack(alignment: .leading, spacing: 10) {
        Text(s.t("Today's suggestion")).font(.headline)
        if work > 0 {
          Text(s.t("Entries mentioning work this week") + " · \(work)").font(.subheadline)
        }
        Text(idea).font(.title3.weight(.medium))
        Text(
          s.t(
            active != nil
              ? "Keep the trial simple by repeating today's step."
              : tired
                ? "A brief change of pace may help you unwind."
                : "A clear boundary can make space for what matters.")
        ).foregroundStyle(.secondary)
        if let m = memories.first(where: { $0.confirmed && [3, 8].contains($0.category) }) {
          Text(s.t("My User Manual") + " · " + m.statement).font(.footnote)
        }
        HStack {
          NavigationLink(s.t("Try this")) {
            if let active { Trial(x: active) } else { ExperimentForm(title: idea) }
          }.primaryAction()
          Menu {
            Button(s.t("Save for later")) {
              let k = KnowledgeItem()
              k.title = idea
              k.content = idea
              s.db.insert(k)
              s.settings.dismissed = today.key
              s.save()
            }
            Button(s.t("Not relevant")) {
              s.settings.dismissed = today.key
              s.save()
            }
          } label: {
            Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
          }.accessibilityLabel(s.t("More"))
        }
        if reviewHiddenOn != today.key,
           let entry = JournalEntry.recentForReview(in: entries, now: today) {
          let russian = s.settings.lang == "ru"
          Divider()
          HStack {
            NavigationLink {
              EntryDetail(j: entry, showChanges: true)
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(russian ? "Что изменилось?" : "What’s changed?").font(.headline)
                Text((russian ? "Вернуться к записи · " : "Revisit entry · ") + s.date(entry.created))
                  .font(.subheadline)
              }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }.accessibilityIdentifier("revisitEntry")
            Button { reviewHiddenOn = today.key } label: {
              Image(systemName: "xmark").frame(width: 44, height: 44)
            }.accessibilityLabel(russian ? "Скрыть предложение вернуться к записи" : "Hide entry reminder")
          }
        }
      }.tile(.lilac)
    }
  }
}
