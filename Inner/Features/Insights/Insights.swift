import Charts
import SwiftData
import SwiftUI

extension Store {
  func makeWeek(end: Date) {
    let start = end.midnight.adding(days: -6)
    let stop = end.midnight.adding(days: 1)
    let notes = db.all(JournalEntry.self).filter {
      !$0.draft && $0.created >= start && $0.created < stop
    }.sorted { $0.created < $1.created }
    let checks = db.all(DailyCheckIn.self).filter { $0.created >= start && $0.created < stop }
    let logs = db.all(ExperimentLog.self).filter { $0.created >= start && $0.created < stop }
    let memories = db.all(PersonalMemory.self).filter {
      $0.confirmed && $0.sources.contains(where: notes.map(\.id).contains)
    }
    let texts = notes.filter { !$0.bodyText.isEmpty }
    let stats = metrics.indices.map { i in
      t(metrics[i]) + " " + average(checks.map { c in c.values[i] })
    }.joined(separator: ", ")
    let tags = Dictionary(grouping: notes.flatMap { Set($0.tags) }, by: { $0 }).filter {
      $0.value.count > 1
    }.keys.sorted()
    let moments = texts.prefix(4).map { date($0.created) + " — " + String($0.bodyText.prefix(150)) }
      .joined(separator: "\n")
    let best = checks.max { $0.values[1] < $1.values[1] }
    let low = checks.min { $0.values[1] < $1.values[1] }
    var parts = [
      date(start) + " – " + date(end),
      t("Journal entries") + " \(notes.count). " + t("Daily check-ins") + " \(checks.count).",
    ]
    if !checks.isEmpty { parts.append(stats) }
    if !moments.isEmpty { parts.append(t("Moments in your words") + "\n" + moments) }
    if !tags.isEmpty { parts.append(t("Recurring topics") + " · " + tags.joined(separator: ", ")) }
    if let best, let low, best.values[1] != low.values[1] {
      parts.append(
        t("Highest energy") + " · " + date(best.created) + ". " + t("Lowest energy") + " · "
          + date(low.created) + ".")
    }
    for (label, words) in [
      ("Bright spots", ["happy", "enjoy", "glad", "рад", "прият"]),
      ("Challenges", ["hard", "struggl", "труд", "слож"]),
      ("Energy sources", ["gave me energy", "energized", "дал мне энергию"]),
      ("Energy drains", ["tired", "drain", "устал"]),
    ] {
      if let note = texts.first(where: { n in
        words.contains(where: n.bodyText.lowercased().contains)
      }) {
        parts.append(t(label) + "? «" + String(note.bodyText.prefix(100)) + "»")
      }
    }
    if let m = memories.first { parts.append(t("My User Manual") + " · " + m.statement) }
    if !logs.isEmpty {
      parts.append(t("Completed experiment logs") + " \(logs.filter(\.done).count) / \(logs.count)")
    }
    let priority = t(profile.goals.contains(goals[7]) ? morning : walk)
    parts.append(t("One idea for next week") + " · " + priority)
    let report = WeeklyReport()
    report.end = end
    report.sources = notes.map(\.id)
    report.text = parts.joined(separator: "\n\n")
    db.insert(report)
    save()
  }
}
struct Insights: View {
  @Environment(Store.self) var s
  @Query(sort: \DailyCheckIn.created) var all: [DailyCheckIn]
  @Query var entries: [JournalEntry]
  @Query var logs: [ExperimentLog]
  @Query(sort: \WeeklyReport.created, order: .reverse) var reports: [WeeklyReport]
  init() {
    let earliest = Date().midnight.adding(days: -89)
    _all = Query(filter: #Predicate<DailyCheckIn> { $0.created >= earliest }, sort: \.created)
    _entries = Query(filter: #Predicate<JournalEntry> { $0.created >= earliest && !$0.draft })
    _logs = Query(filter: #Predicate<ExperimentLog> { $0.created >= earliest })
  }
  @State private var days = 7
  var body: some View {
    let start = Date().midnight.adding(days: 1 - days)
    let checks = all.filter { $0.created >= start }
    let notes = entries.filter { !$0.draft && $0.created >= start }
    let attempts = logs.filter { $0.created >= start }
    Page {
      Picker(s.t("Days"), selection: $days) {
        ForEach([7, 30, 90], id: \.self) { d in Text("\(d) " + s.t("Days")).tag(d) }
      }.pickerStyle(.segmented)
      if checks.isEmpty {
        Text(s.t("Check in on Today to see your trends."))
      } else {
        VStack(alignment: .leading, spacing: 16) {
          Text(s.t("Daily check-ins") + " · \(checks.count)").font(.headline)
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], alignment: .leading, spacing: 14)
          {
            ForEach(metrics.indices, id: \.self) { i in
              VStack(alignment: .leading) {
                Text(s.t(metrics[i])).font(.caption)
                Text(average(checks.map { $0.values[i] })).font(.title.bold()).foregroundStyle(
                  Color.pine)
              }
            }
          }
          Text(s.t("Sleep") + " · " + s.t("hours")).font(.headline)
          Chart(checks) { c in
            BarMark(x: .value(s.t("Date"), c.created, unit: .day), y: .value(s.t("Sleep"), c.sleep))
              .foregroundStyle(Color.pine).cornerRadius(5)
          }.frame(height: 145)
        }.tile()
      }
      let annotated = checks.filter { $0.contextNote != nil }
      if !annotated.isEmpty {
        DisclosureGroup(s.t("Check-in notes")) {
          ForEach(annotated.reversed()) { check in
            VStack(alignment: .leading, spacing: 6) {
              Text(s.date(check.created)).font(.caption.bold()).foregroundStyle(Color.pine)
              Text(check.contextNote ?? "")
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
          }
        }
      }
      Text(s.t("Journal entries") + " · \(notes.count)")
      if !attempts.isEmpty {
        Text(
          s.t("Completed experiment logs")
            + " · \(attempts.filter(\.done).count) / \(attempts.count)")
      }
      let work = notes.filter {
        $0.bodyText.localizedCaseInsensitiveContains("work")
          || $0.bodyText.lowercased().contains("работ")
      }
      if notes.count >= 3 {
        Text(s.t("Entries mentioning work") + " · \(work.count) / \(notes.count)").tile(.apricot)
      }
      NavigationLink {
        Page { Manual() }.navigationTitle(s.t("My User Manual"))
      } label: {
        Label(s.t("My User Manual"), systemImage: "person.text.rectangle").font(.headline)
      }
      Text(s.t("Weekly reflection")).font(.title.bold())
      Button(s.t("Generate weekly report")) { s.makeWeek(end: Date()) }
        .primaryAction().disabled(
          !all.contains { $0.created >= Date().midnight.adding(days: -6) }
            && !entries.contains { !$0.draft && $0.created >= Date().midnight.adding(days: -6) })
      EpisodeLink()
      ForEach(reports) { r in
        DisclosureGroup(s.t("Weekly reflection") + " · " + s.date(r.end)) {
          Text(r.text).padding(.vertical)
          Remove(s.t("Delete")) {
            s.db.delete(r)
            s.save()
          }
        }
      }
    }.navigationTitle(s.t("Insights"))
  }
}
