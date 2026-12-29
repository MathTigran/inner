import SwiftData
import SwiftUI

let categories = [
  "What gives me energy", "What drains my energy", "How I work best", "How I recover",
  "My routines", "My goals", "My stress triggers", "Things I enjoy", "Things that help me focus",
  "Lessons I've learned about myself",
]
struct Manual: View {
  @Environment(Store.self) var s
  @Query(sort: \PersonalMemory.updated, order: .reverse) var memories: [PersonalMemory]
  var source: UUID?
  var body: some View {
    let items = memories.filter { source == nil || $0.sources.contains(source!) }
    if source == nil && items.isEmpty {
      Text(s.t("Reflect on a journal entry to review your first suggestion."))
    }
    ForEach(items) { m in MemoryRow(m: m, links: source == nil) }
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
        Text(s.t(categories[m.category])).font(.headline)
        Text(m.statement)
      }
      Text(s.t("Supporting entries") + " · \(m.evidence)").font(.caption)
      if links {
        ForEach(s.db.all(JournalEntry.self).filter { m.sources.contains($0.id) }) { j in
          NavigationLink(s.date(j.created)) { EntryDetail(j: j) }
        }
      }
      HStack {
        if !m.confirmed {
          Button(s.t("Confirm")) {
            m.confirmed = true
            m.updated = Date()
            s.save()
          }.disabled(m.statement.isEmpty)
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
      !$0.draft && $0.followUpTo == nil && !answered.contains($0.id)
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
      !$0.draft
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
