import SwiftUI
import SwiftData
import AVFoundation
import Charts

struct EvidenceSummary: View {
  @Environment(Store.self) var s
  let data: Evidence
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(s.decisionSummary(data)).font(.headline).accessibilityIdentifier("evidenceCount")
      if data.rated > 0 {
        ProgressView(value: Double(data.helped), total: Double(data.rated)).tint(Color.pine)
      }
      Text(String(format: s.t("%d tried · %d undecided · %d skipped"), data.tried, data.pending, data.skipped))
        .font(.subheadline).foregroundStyle(.secondary)
      if data.attempts.count >= 2 {
        Chart(Array(data.attempts.enumerated()), id: \.element.id) { index, attempt in
          PointMark(x: .value(s.t("Attempt"), index + 1), y: .value(s.t("Result"), s.t(attempt.benefit.label)))
            .foregroundStyle(Color.pine)
            .accessibilityLabel(s.date(attempt.date) + " · " + s.t(attempt.benefit.label))
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .chartXAxis { AxisMarks(values: Array(stride(from: 1, through: data.attempts.count, by: max(1, data.attempts.count / 5)))) }
        .frame(height: 126)
      }
    }
  }
}

struct DiscoverView: View {
  @Environment(Store.self) var s
  @Query(filter: #Predicate<JournalEntry> { !$0.draft && ($0.actionText != nil || $0.effect != nil) },
         sort: \JournalEntry.created, order: .reverse) private var entries: [JournalEntry]
  @State private var days = 7
  @State private var through = Date()
  @Environment(\.scenePhase) private var phase
  var body: some View {
    let interval = Evidence.window(days: days, through: through)
    let review = DecisionReview(entries, interval: interval)
    let previous = DateInterval(start: interval.start.adding(days: -days), end: interval.start)
    let prior = DecisionReview(entries, interval: previous)
    Page {
      Picker(s.t("Days"), selection: $days) {
        ForEach([7, 30, 90], id: \.self) { count in
          Text("\(count) " + s.t("Days")).tag(count)
        }
      }.pickerStyle(.segmented)
      Text(s.date(interval.start) + " – " + s.date(through)).foregroundStyle(.secondary)
      if days == 7 {
        WordWeekLink(home: false)
        StoryLink()
      }
      if !review.roots.isEmpty || !review.compared.isEmpty {
        if days == 7 {
          DisclosureGroup(s.t("Weekly reflection")) { Text(spokenText(review)).padding(.top, 8) }
        }
        if !review.compared.isEmpty {
          VStack(alignment: .leading, spacing: 12) {
            Text(s.compareSummary(review)).font(.headline)
            DisclosureGroup(s.t("Supporting entries")) {
              ForEach(review.compared) { item in
                NavigationLink { EntryDetail(j: item) } label: {
                  Text(item.decisionName + " · " + s.t(item.difference?.label ?? ""))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
              }
            }
          }.tile(.lilac)
        }
        ForEach(review.roots) { root in
          let values = review.outcomes[root.id] ?? []
          VStack(alignment: .leading, spacing: 14) {
            NavigationLink { EntryDetail(j: root) } label: {
              HStack {
                Text(root.decisionName).font(.title3.bold()).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right")
              }
            }
            let evidence = root.evidence(from: values)
            EvidenceSummary(data: evidence)
            let earlier = prior.outcomes[root.id] ?? []
            let baseline = root.evidence(from: earlier)
            if evidence.canCompare(with: baseline) {
              DisclosureGroup(String(format: s.t("Previous %d days · %d of %d helpful"), days, baseline.helped, baseline.rated)) {
                Text(String(format: s.t("Days with ratings · %d now, %d before. Other days are unknown."),
                            evidence.ratedDays, baseline.ratedDays)).font(.footnote).foregroundStyle(.secondary)
                ForEach(earlier) { note in
                  NavigationLink { EntryDetail(j: note) } label: {
                    Text(s.date(note.created) + " · " + s.t(note.benefit?.label ?? ""))
                      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                  }
                }
              }
            }
            if evidence.tried >= 2 { GroundedReflection(data: evidence).id(evidence.attempts) }
            DisclosureGroup(s.t("Supporting entries") + " · \(values.count)") {
              ForEach(values) { item in
                NavigationLink { EntryDetail(j: item) } label: {
                  HStack {
                    Text(s.date(item.created))
                    Spacer()
                    Text(s.t(item.benefit?.label ?? ""))
                  }.font(.subheadline).frame(minHeight: 44)
                }
              }
            }
          }.tile()
        }
        Text(s.t("These are your ratings. Timing, rest and context can also matter.")).font(.footnote)
          .foregroundStyle(.secondary)
      }
      JournalRecap(interval, needsFirstResult: review.roots.isEmpty && review.compared.isEmpty)
      NavigationLink { Insights() } label: {
        Label(s.t("Check-ins and weekly reports"), systemImage: "chart.bar")
      }.accessibilityIdentifier("healthReview")
    }.navigationTitle(s.t("Discover"))
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          NavigationLink { UserManualView() } label: {
            Text(s.t("My Manual"))
          }.accessibilityIdentifier("openManual")
        }
      }
      .onChange(of: phase) { _, value in if value == .active { through = .now } }
      .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in through = .now }
  }
  private func spokenText(_ review: DecisionReview) -> String {
    var lines = [s.t("Weekly reflection")]
    if !review.compared.isEmpty { lines.append(s.compareSummary(review)) }
    for root in review.roots {
      let evidence = root.evidence(from: review.outcomes[root.id] ?? [])
      lines.append(root.decisionName + ". " + s.decisionSummary(evidence))
    }
    lines.append(s.t("What would you like to try again?"))
    return lines.joined(separator: ".\n")
  }
}

struct UserManualView: View {
  @Environment(Store.self) var s
  var body: some View {
    Page {
      Text(s.t("Keep what helped. Review a lesson whenever the evidence changes."))
        .foregroundStyle(.secondary)
      LessonButton(sourceIDs: [])
      Manual()
    }.navigationTitle(s.t("My Manual"))
  }
}

struct TopicPattern: Identifiable {
  let id: String
  let entries: [JournalEntry]
  let days: Int

  static func recurring(in entries: [JournalEntry]) -> [TopicPattern] {
    var groups = [String: [JournalEntry]]()
    var seen = Set<UUID>()
    for entry in entries where !entry.draft && !entry.isPrivateOnly && seen.insert(entry.id).inserted {
      let tags = Set(entry.tags.compactMap { $0.cleaned?.lowercased() })
      for tag in tags { groups[tag, default: []].append(entry) }
    }
    return groups.compactMap { key, group -> TopicPattern? in
      let days = Set(group.map { $0.created.midnight }).count
      guard days > 1 else { return nil }
      return TopicPattern(id: key, entries: group, days: days)
    }.sorted {
      if $0.days != $1.days { return $0.days > $1.days }
      return $0.id < $1.id
    }
  }
}

struct JournalRecap: View {
  @Environment(Store.self) private var s
  @Query private var entries: [JournalEntry]
  let needsFirstResult: Bool
  init(_ interval: DateInterval, needsFirstResult: Bool) {
    self.needsFirstResult = needsFirstResult
    let start = interval.start, end = interval.end
    _entries = Query(filter: #Predicate<JournalEntry> {
      !$0.draft && $0.created >= start && $0.created < end && ($0.excludeStats == nil || $0.excludeStats == false)
    }, sort: \.created, order: .reverse)
  }
  var body: some View {
    if entries.isEmpty {
      if needsFirstResult {
        VStack(alignment: .leading, spacing: 10) {
          Text(s.t("Start with one moment")).font(.title2.bold())
          Text(s.t("Choose a feeling or write a few words. When a topic returns on another day, you’ll see both entries here."))
          PrivateVentButton(prominent: true)
          NavigationLink(s.t("Open My day")) { DayPage(day: Date().midnight) }
        }.tile(.mintWash)
      }
    } else {
      let topics = TopicPattern.recurring(in: entries)
      let joy = JoyReview(entries: entries)
      VStack(alignment: .leading, spacing: 12) {
        Label(s.t("What brought me joy?"), systemImage: "sun.max.fill")
          .font(.headline).accessibilityIdentifier("joyTitle")
        if joy.moments.isEmpty {
          Text(s.t("Only moments you mark with the sun in My day appear here."))
            .font(.subheadline)
        } else {
          Text(String(format: s.t("Moments: %d · Days: %d"), joy.moments.count, joy.days))
            .accessibilityIdentifier("joyCount")
          if let word = joy.word {
            DisclosureGroup(String(format: s.t("“%@” came up on %d of %d days you marked."),
                                   word, joy.sharedDays, joy.days)) {
              Text(s.t("A shared word is a clue. What did those moments have in common?"))
                .font(.subheadline).padding(.vertical, 6)
              sources(joy.sources)
            }.accessibilityIdentifier("joyPattern")
          }
          DisclosureGroup(s.t("All marked moments")) { sources(joy.moments) }
            .accessibilityIdentifier("joySources")
        }
        NavigationLink { DayPage(day: entries.first?.created.midnight ?? Date().midnight) } label: {
          Label(s.t("Open My day"), systemImage: "calendar")
        }.accessibilityIdentifier("openJoyDay")
        DisclosureGroup(s.t("Select moments")) {
          ForEach(entries) { note in
            HStack {
              Text(note.shortPreview(s)).font(.subheadline).lineLimit(2)
              Spacer()
              JoyButton(entry: note)
            }
          }
        }.accessibilityIdentifier("chooseJoy")
      }.tile(.apricot)
      VStack(alignment: .leading, spacing: 12) {
        Text(s.t("Your journal at a glance")).font(.headline)
        Text(String(format: s.t("Entries: %d · Days recorded: %d"), entries.count,
                    Set(entries.map { $0.created.midnight }).count))
          .foregroundStyle(.secondary).font(.subheadline)
        if topics.isEmpty {
          Text(s.t("Use a feeling or topic on two different days to compare the entries."))
            .font(.subheadline)
        }
        ForEach(topics.prefix(4)) { item in
          DisclosureGroup {
            Text(s.t("What was similar on these days?")).font(.subheadline)
            sources(item.entries)
          } label: {
            Text(item.id + " · " + String(format: s.t("%d days recorded"), item.days))
              .frame(minHeight: 40)
          }
        }
        DisclosureGroup(s.t("All entries in this period")) { sources(entries) }
      }.tile(.mintWash)
    }
  }

  private func sources(_ items: [JournalEntry]) -> some View {
    ForEach(items) { item in
      NavigationLink {
        EntryDetail(j: item)
      } label: {
        VStack(alignment: .leading, spacing: 5) {
          Text(s.returnLabel(item.created)).font(.caption)
          Text(item.bodyText.cleaned ?? item.difference.map { s.t($0.label) }
               ?? item.benefit.map { s.t($0.label) } ?? item.tags.first
               ?? s.t(item.hasPhoto == true ? "Photo" : "Voice note"))
            .lineLimit(2).multilineTextAlignment(.leading)
        }.frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
      }
    }
  }
}
