import Charts
import SwiftData
import SwiftUI

extension Store {
  // Count each subject once per local day. A mention is not a diagnosis.
  private func weeklyFocus(_ notes: [JournalEntry], days: Int) -> (String, String) {
    let topics: [(String, [String], String)] = [
      ("Sleep", ["сон","сна","сном","сну","спал","спала","сплю","спать","выспался","выспалась","sleep","slept","sleeping"], "Sleep reflection"),
      ("Work", ["работа","работе","работу","работы","работой","офис","work","office","manager","начальник","руководитель"], "Work reflection"),
      ("Conversations", ["разговор","разговора","разговоры","поговорили","разговором","обсуждали","conversation","talked","discussed"], "Conversation reflection"),
      ("Rest", ["отдых","отдыхать","отдыха","отдохнул","отдохнула","прогулка","прогулки","отдыхал","отдыхала","rest","walk","relax"], "Rest reflection")
    ]
    let tags = TopicPattern.recurring(in: notes)
    var mentions = topics.map { _ in Set<Date>() }
    for note in notes {
      let words = Set(note.bodyText.lowercased().split { !$0.isLetter }.map(String.init))
      for i in topics.indices where !words.isDisjoint(with: topics[i].1) {
        mentions[i].insert(note.created.midnight)
      }
    }
    let ordered = topics.indices.filter { !mentions[$0].isEmpty }.sorted {
      let left = mentions[$0].count, right = mentions[$1].count
      return left == right ? $0 < $1 : left > right
    }
    if let tag = tags.first, tag.days >= (ordered.first.map { mentions[$0].count } ?? 0) {
      return (String(format: t("Repeated tag"),tag.id,tag.days,days), t("Tag reflection"))
    }
    guard let i = ordered.first else {
      return (t(days < 2 ? "Too few days" : "No clear topic"),t("Open reflection"))
    }
    let names = ordered.prefix(3).map { t(topics[$0].0).lowercased(with: locale) }.joined(separator: ", ")
    let fact = mentions[i].count > 1
      ? String(format: t("Mention days"), t(topics[i].0), mentions[i].count,days)
      : String(format: t("Topics mentioned"), names) + " " + t(days < 2 ? "Too few days" : "No clear topic")
    return (fact,t(topics[i].2))
  }

  @discardableResult func makeWeek(end: Date) -> WeeklyReport? {
    let start = end.midnight.adding(days: -6)
    let stop = end.midnight.adding(days: 1)
    let allNotes = db.all(JournalEntry.self).filter { !$0.draft && !$0.isPrivateOnly && $0.created < stop }
    let notes = allNotes.filter { $0.created >= start }
    let checks = db.all(DailyCheckIn.self).filter { $0.created >= start && $0.created < stop && $0.values.count == 4 }
      .sorted { $0.created < $1.created }
    guard !checks.isEmpty || !notes.isEmpty else { return nil }
    let review = DecisionReview(allNotes, interval: DateInterval(start: start, end: stop))
    let days = Set(notes.map { $0.created.midnight }).count
    var parts = [String(format: t("Week coverage"),notes.count,days,checks.count)]
    let (focus,question) = weeklyFocus(notes, days: days)
    if days > 0 { parts.append(focus) }
    let joy = notes.filter { $0.broughtJoy == true }
    if !joy.isEmpty { parts.append(String(format: t("Marked joy count"),joy.count)) }
    if let first = checks.first, let last = checks.last, first.day != last.day {
      parts.append(t("Mood") + " · " + date(first.created) + " " + moodName(first.values[0]) + " → " +
                   date(last.created) + " " + moodName(last.values[0]) + ". " + t("Recorded days only"))
      let walks = WalkSummary(checks)
      if walks.canCompare {
        let yes = t("Walk days") + " · " + average(walks.withWalk) + " (n = \(walks.withWalk.count))"
        let no = t("Other days") + " · " + average(walks.withoutWalk) + " (n = \(walks.withoutWalk.count))"
        parts.append([t("Walks and energy"), yes, no, t("Only explicit answers count. A difference does not prove a cause.")].joined(separator: "\n"))
      }
    } else if days > 0 {
      parts.append(t("No mood comparison"))
    } else { parts.append(t("Mood") + " · " + moodName(checks.first?.values.first ?? 0)) }
    if !review.compared.isEmpty { parts.append(compareSummary(review)) }
    for root in review.roots.sorted(by: { $0.created > $1.created }).prefix(2) {
      let data = root.evidence(from: review.outcomes[root.id] ?? [])
      parts.append(root.decisionName + " · " + decisionSummary(data))
    }
    parts.append(t("One question for next week") + "\n" + (days == 0 ? t("Open reflection") : question))
    let existing = db.all(WeeklyReport.self).filter { $0.end.key == end.key }.sorted { $0.created > $1.created }
    let report = existing.first ?? WeeklyReport()
    report.end = end
    report.sources = Array(Set((notes + review.roots + review.compared).map(\.id)))
    report.text = parts.joined(separator: "\n\n")
    if existing.isEmpty { db.insert(report) }
    do { try db.save(); return report }
    catch { db.rollback(); message = t("Could not save. Please retry."); return nil }
  }
}

private struct WeekDetail: View {
  @Environment(Store.self) private var s
  @Environment(\.dismiss) private var dismiss
  let report: WeeklyReport
  @Query private var sources: [JournalEntry]
  init(report: WeeklyReport) {
    self.report = report
    let ids = report.sources
    _sources = Query(filter: #Predicate<JournalEntry> { ids.contains($0.id) }, sort: \.created)
  }
  var body: some View {
    let visible = sources.filter { !$0.draft && !$0.isPrivateOnly }
    Page {
      Text(s.date(report.end.midnight.adding(days: -6)) + " – " + s.date(report.end)).font(.headline)
      if visible.count == Set(report.sources).count {
        Text(report.text).lineSpacing(4).textSelection(.enabled).accessibilityIdentifier("weekSummary")
        LessonButton(sourceIDs: visible.map(\.id))
        DisclosureGroup(s.t("Supporting entries") + " · \(visible.count)") {
          ForEach(visible) { note in
            NavigationLink { EntryDetail(j: note) } label: {
              Text(s.date(note.created) + " · " + note.shortPreview(s)).lineLimit(2)
                .multilineTextAlignment(.leading).padding(.vertical, 8)
            }
          }
        }
      } else { Text(s.t("Sources changed")) }
      Remove(s.t("Delete")) { dismiss(); s.db.delete(report); s.save() }
    }.navigationTitle(s.t("Weekly reflection")).navigationBarTitleDisplayMode(.inline)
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
    let comparisonStart = Date().midnight.adding(days: -179)
    _all = Query(filter: #Predicate<DailyCheckIn> { $0.created >= comparisonStart }, sort: \.created)
    _entries = Query(filter: #Predicate<JournalEntry> { $0.created >= earliest && !$0.draft })
    _logs = Query(filter: #Predicate<ExperimentLog> { $0.created >= earliest })
  }
  @State private var days = 7
  @State private var checking = false
  @State private var opened: WeeklyReport?
  private var uniqueReports: [WeeklyReport] {
    var seen = Set<String>()
    return reports.filter { seen.insert($0.end.key).inserted }
  }
  var body: some View {
    let start = Date().midnight.adding(days: 1 - days)
    let checks = all.filter { $0.created >= start }
    let notes = entries.filter { !$0.draft && !$0.isPrivateOnly && $0.created >= start }
    let attempts = logs.filter { $0.created >= start }
    // Keep the small chart section at a stable height while scrolling.
    // Only the unbounded history of weekly reports needs lazy layout.
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Picker(s.t("Days"), selection: $days) {
          ForEach([7, 30, 90], id: \.self) { d in Text("\(d) " + s.t("Days")).tag(d) }
        }.pickerStyle(.segmented)
        let today = all.first { $0.day == Date().key }
        Button { checking = true } label: {
          Label(s.t(today == nil ? "Check in now" : "Edit today's check-in"),systemImage: "face.smiling")
        }.accessibilityIdentifier("insightCheck")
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
          MoodComparison(checks: all, period: days, start: start)
          WalkCard(checks: checks, period: days)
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
          UserManualView()
        } label: {
          Label(s.t("My User Manual"), systemImage: "person.text.rectangle").font(.headline)
        }
        Text(s.t("Weekly reflection")).font(.title.bold())
        Text(s.t("Reports always cover the last seven days.")).font(.footnote).foregroundStyle(.secondary)
        let exists = reports.contains { $0.end.key == Date().key }
        Button(s.t(exists ? "Update weekly report" : "Generate weekly report")) {
          opened = s.makeWeek(end: Date())
        }.primaryAction().accessibilityIdentifier("generateWeek").disabled(
          !all.contains { $0.created >= Date().midnight.adding(days: -6) }
            && !notes.contains { $0.created >= Date().midnight.adding(days: -6) })
        LazyVStack(alignment: .leading, spacing: 22) {
          ForEach(uniqueReports) { report in
            Button { opened = report } label: {
              Label(s.date(report.end.midnight.adding(days: -6)) + " – " + s.date(report.end), systemImage: "calendar")
                .frame(minHeight: 44)
            }.accessibilityIdentifier("savedWeek")
          }
        }
      }.padding(20)
    }.background(Color.paper).navigationTitle(s.t("Insights"))
      .sheet(isPresented: $checking) { CheckForm(existing: all.first { $0.day == Date().key }) }
      .sheet(item: $opened) { report in
        NavigationStack {
          WeekDetail(report: report).toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button(s.t("Close")) { opened = nil }.accessibilityIdentifier("closeWeek")
            }
          }
        }
      }
  }
}

// A skipped walk question is unknown, never a "no". DailyCheckIn.day is unique.
struct WalkSummary {
  let withWalk: [Int]
  let withoutWalk: [Int]
  var canCompare: Bool { withWalk.count >= 2 && withoutWalk.count >= 2 }

  init(_ checks: [DailyCheckIn]) {
    var yes = [Int]()
    var no = [Int]()
    for check in checks {
      guard let walked = check.walked, check.values.indices.contains(1),
            (1...5).contains(check.values[1]) else { continue }
      if walked { yes.append(check.values[1]) } else { no.append(check.values[1]) }
    }
    withWalk = yes
    withoutWalk = no
  }
}

private struct WalkCard: View {
  @Environment(Store.self) var s
  let checks: [DailyCheckIn]
  let period: Int

  private func stat(_ label: String, _ scores: [Int]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(s.t(label)).font(.subheadline)
      Text(average(scores) + " / 5").font(.title2.bold()).foregroundStyle(Color.pine)
      Text(s.t("Days") + " · \(scores.count)").font(.caption).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  var body: some View {
    let stats = WalkSummary(checks)
    VStack(alignment: .leading, spacing: 14) {
      Label(s.t("Walks and energy"), systemImage: "figure.walk").font(.headline)
      if period == 7 {
        Chart(checks.filter { $0.values.indices.contains(1) }) { check in
          BarMark(x: .value(s.t("Date"), check.created, unit: .day),
                  y: .value(s.t("Energy"), check.values[1]))
            .foregroundStyle(check.walked == true ? Color.pine : Color.secondary.opacity(0.5))
            .cornerRadius(4)
        }
        .chartXScale(domain: Date().midnight.adding(days: -6)...Date().midnight.adding(days: 1))
        .chartYScale(domain: 0...5)
        .frame(height: 126)
        Text(s.t("Green bars mark days with a walk.")).font(.caption).foregroundStyle(.secondary)
      }
      if stats.canCompare {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], alignment: .leading, spacing: 12) {
          stat("Walk days", stats.withWalk)
          stat("Other days", stats.withoutWalk)
        }
        Text(s.t("Only explicit answers count. A difference does not prove a cause."))
          .font(.footnote).foregroundStyle(.secondary)
      } else {
        Text(s.t("Mark at least two days with a walk and two without in Today."))
          .font(.subheadline)
        Text(s.t("Walk days") + " · \(stats.withWalk.count)     " +
             s.t("Other days") + " · \(stats.withoutWalk.count)")
          .font(.footnote).foregroundStyle(.secondary)
      }
    }.tile(.mintWash).accessibilityIdentifier("walkSummary")
  }
}

private struct MoodComparison: View {
  @Environment(Store.self) private var s
  let checks: [DailyCheckIn]
  let period: Int
  let start: Date

  private func window(_ sample: MoodWindow, title: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.headline)
      if sample.records.isEmpty {
        Text(s.t("No mood ratings in this period.")).foregroundStyle(.secondary)
      } else {
        Text(String(format: s.t("Days rated: %d of %d"), sample.records.count, period))
          .font(.subheadline)
        Text(String(format: s.t("Low (1–2): %d  ·  High (4–5): %d"), sample.low, sample.high))
          .font(.subheadline.weight(.medium)).monospacedDigit()
        DisclosureGroup(s.t("View daily ratings")) {
          ForEach(sample.records.reversed()) { check in
            NavigationLink { DayPage(day: check.created.midnight) } label: {
              HStack {
                Text(s.date(check.created))
                Spacer()
                Text(s.moodName(check.values[0]) + " · \(check.values[0])/5")
              }.frame(minHeight: 44)
            }
          }
        }
      }
    }
  }

  var body: some View {
    let current = MoodWindow(checks, start: start, days: period)
    let previous = MoodWindow(checks, start: start.adding(days: -period), days: period)
    VStack(alignment: .leading, spacing: 14) {
      Label(s.t("Mood beyond the average"), systemImage: "circle.lefthalf.filled").font(.title3.bold())
      window(current, title: s.t("Selected period"))
      Divider()
      window(previous, title: s.t("Previous period"))
      Text(s.t("Only rated days count. A score of 3 is in the middle. Unrecorded days are unknown."))
        .font(.footnote).foregroundStyle(.secondary)
    }.tile(.lilac)
  }
}
