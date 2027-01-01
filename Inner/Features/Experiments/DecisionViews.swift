import SwiftData
import SwiftUI
import Charts
import AVFoundation

struct ReviewDateFields: View {
  @Environment(Store.self) var s
  @Binding var scheduled: Bool
  @Binding var when: Date
  @Binding var notify: Bool
  var body: some View {
    Toggle(isOn: $scheduled) {
      VStack(alignment: .leading, spacing: 5) {
        Text(s.t("Pick a return date"))
        Text(s.t("At that time, open Experiments to record what happened. Reminders are optional."))
          .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }.accessibilityIdentifier("scheduleReturn")
    if scheduled {
      DatePicker(s.t("Date and time"), selection: $when, in: Date().midnight...)
      if !s.demo {
        Toggle(s.t("Send a private reminder"), isOn: $notify)
          .disabled(when <= .now || Calendar.current.isDate(when, equalTo: .now, toGranularity: .minute))
        Text(s.t("The notification won't show your words.")).font(.footnote).foregroundStyle(.secondary)
      }
    }
  }
}

struct BenefitButtons: View {
  @Environment(Store.self) var s
  @Binding var selected: Benefit?
  var body: some View {
    ForEach(Benefit.allCases, id: \.self) { value in
      Button {
        selected = selected == value ? nil : value
      } label: {
        HStack {
          Label(s.t(value.label), systemImage: value.icon)
          Spacer()
          if selected == value { Image(systemName: "checkmark") }
        }.frame(minHeight: 34).contentShape(Rectangle())
      }.accessibilityIdentifier("benefit-" + value.rawValue)
        .accessibilityAddTraits(selected == value ? .isSelected : [])
    }
  }
}

struct BeginDecision: View {
  @Environment(Store.self) var s
  @State private var show = false
  var prominent = true
  private var button: some View {
    Button { show = true } label: {
      Label(s.t("Try an idea"), systemImage: "leaf.fill").frame(maxWidth: .infinity, minHeight: 44)
    }
  }
  var body: some View {
    Group {
      if prominent { button.primaryAction() } else { button }
    }.accessibilityIdentifier("startDecision")
      .sheet(isPresented: $show) { PrivateVentSheet(asDecision: true) }
  }
}

// Update once at the next return time, without polling on idle phones.
private struct ReviewClock<Content: View>: View {
  let records: [JournalEntry]
  @ViewBuilder var content: (Date, ReturnPlan) -> Content
  @Environment(\.scenePhase) private var phase
  @State private var now = Date()
  var body: some View {
    let plan = ReturnPlan(records, now: now)
    content(now, plan)
      .onAppear { now = .now }
      .onChange(of: phase) { _, value in if value == .active { now = .now } }
      .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in now = .now }
      .task(id: plan.upcoming) {
        guard let next = plan.upcoming else { return }
        do {
          while next > Date() {
            try await Task.sleep(for: .seconds(min(86400, max(0, next.timeIntervalSinceNow))))
          }
          if !Task.isCancelled { now = .now }
        } catch { return }
      }
  }
}

struct ReturnList: View {
  @Environment(Store.self) var s
  @Query(filter: #Predicate<JournalEntry> { $0.actionText != nil && !$0.draft && $0.completedOn == nil },
         sort: \JournalEntry.created, order: .reverse) private var openDecisions: [JournalEntry]
  @State private var rating: JournalEntry?
  var body: some View {
    ReviewClock(records: openDecisions) { now, plan in
      if let entry = plan.next {
        let due = entry.isDue(at: now)
        VStack(alignment: .leading, spacing: 10) {
          NavigationLink {
            EntryDetail(j: entry)
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 6) {
                Label(s.t(due ? "Time to revisit" : entry.returnMinute == nil ? "In progress" : "Scheduled check-in"),
                      systemImage: due ? "clock" : "calendar")
                  .font(.subheadline.weight(.semibold))
                Text(entry.isPrivateOnly ? s.t("Experiments") : entry.decisionName).font(.headline).foregroundStyle(Color.ink)
                  .multilineTextAlignment(.leading).lineLimit(2).privacySensitive()
                if let date = entry.returnMinute {
                  Text(s.returnLabel(date)).font(.subheadline)
                }
              }
              Spacer()
              Image(systemName: "chevron.right")
            }
          }.accessibilityIdentifier("revisitDecision")
          if due {
            Button { rating = entry } label: {
              Label(s.t("Add a result"), systemImage: "plus.circle").frame(maxWidth: .infinity, minHeight: 34)
            }.buttonStyle(.bordered).buttonBorderShape(.capsule).accessibilityIdentifier("rateDue")
          }
        }.tile(.mintWash)
      }
    }.sheet(item: $rating) { item in PrivateVentSheet(parent: item) }
  }
}

struct DecisionList: View {
  @Environment(Store.self) var s
  @Query(filter: #Predicate<JournalEntry> { $0.actionText != nil && !$0.draft },
         sort: \JournalEntry.created, order: .reverse) private var roots: [JournalEntry]
  var body: some View {
    ReviewClock(records: roots) { now, _ in
      Page {
        Text(s.t("Choose one small change. Decide what would count as helpful.")).foregroundStyle(.secondary)
        BeginDecision()
        if roots.isEmpty {
          Label(s.t("For example, try a short walk after work and notice how your evening feels."),
                systemImage: "sun.horizon").tile(.apricot)
        }
        group("Time to revisit", roots.filter { $0.isDue(at: now) }, due: true)
        group("In progress", roots.filter { !$0.isDue(at: now) && $0.completedOn == nil && $0.pausedOn == nil })
        group("Paused", roots.filter { $0.pausedOn != nil })
        group("Finished", roots.filter { $0.completedOn != nil })
      }
    }.navigationTitle(s.t("Experiments"))
  }
  @ViewBuilder func group(_ title: String, _ records: [JournalEntry], due: Bool = false) -> some View {
    if !records.isEmpty {
      Text(s.t(title)).font(.title2.bold())
      ForEach(records) { item in
        NavigationLink {
          EntryDetail(j: item)
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 7) {
              Text(item.decisionName).font(.headline).foregroundStyle(Color.ink).lineLimit(3)
              Text(item.returnMinute.map { s.returnLabel($0) } ?? s.date(item.completedOn ?? item.pausedOn ?? item.created)).font(.subheadline)
              if let value = item.difference { Text(s.t(value.label)).font(.footnote) }
            }
            Spacer()
            Image(systemName: "chevron.right")
          }.multilineTextAlignment(.leading).tile(due ? .mintWash : .panel)
        }.accessibilityIdentifier("decisionRow")
      }
    }
  }
}

private enum DetailSheet: String, Identifiable {
  case attempt, schedule, complete, lesson, convert
  var id: String { rawValue }
}

struct DecisionDetail: View {
  @Environment(Store.self) var s
  let root: JournalEntry
  @Query private var children: [JournalEntry]
  @State private var sheet: DetailSheet?
  @State private var confirmExclusion = false
  @State private var confirmRestart = false
  @State private var confirmPause = false

  init(root: JournalEntry) {
    self.root = root
    let id: UUID? = root.id
    _children = Query(filter: #Predicate<JournalEntry> { $0.followUpTo == id && !$0.draft },
                      sort: \.created, order: .reverse)
  }

  var body: some View {
    let evidence = root.evidence(from: children)
    let results = children.filter { root.situation == true || $0.attempt != nil }
    VStack(alignment: .leading, spacing: 16) {
      if root.isDecision {
        VStack(alignment: .leading, spacing: 8) {
          Label(s.t(root.situation == true ? "Situation" : "What I'll try"), systemImage: root.situation == true ? "calendar" : "leaf").font(.subheadline.bold()).foregroundStyle(Color.pine)
          Text(root.decisionName).font(.title2.bold())
          if let source = root.originLabel { Text(source).font(.subheadline) }
          if let expectation = root.expectation {
            Divider()
            Text(s.t("My expectation")).font(.subheadline.bold())
            Text(expectation).accessibilityIdentifier("savedExpectation")
          }
          if let difference = root.difference {
            Label(s.t(difference.label), systemImage: "checkmark.seal").font(.headline)
          }
          if let date = root.completedOn { Text(s.t("Finished") + " · " + s.date(date)).font(.footnote) }
        }.tile(.mintWash)
        if let latest = results.first {
          VStack(alignment: .leading, spacing: 8) {
            Text(s.t("What happened")).font(.headline)
            Text(s.date(latest.created)).font(.caption)
            if !latest.bodyText.isEmpty { Text(latest.bodyText) }
            if let rating = latest.benefit { Label(s.t(rating.label), systemImage: rating.icon) }
          }.tile(.apricot)
        }
        if let date = root.pausedOn {
          Text(s.t("Paused") + " · " + s.date(date))
          Button(s.t("Resume")) { s.setPaused(false, for: root) }
            .primaryAction().accessibilityIdentifier("resumeDecision")
        } else if root.completedOn == nil {
          Button { sheet = .attempt } label: {
            Text(s.t("Add a result")).frame(maxWidth: .infinity)
          }.primaryAction().accessibilityIdentifier("addResult")
          Button { sheet = .schedule } label: {
            Label(root.revisit.map { s.t("Revisit") + " · " + s.returnLabel($0) } ?? s.t("Pick a return date"),
                  systemImage: root.notifyOnReturn == true ? "bell" : "calendar")
          }.accessibilityIdentifier("changeReturn")
          if root.situation != true {
            Button(s.t("Finish experiment")) { sheet = .complete }.accessibilityIdentifier("finishDecision")
          }
          Button(s.t("Pause")) {
            if root.revisit != nil { confirmPause = true }
            else { s.setPaused(true, for: root) }
          }.accessibilityIdentifier("pauseDecision")
            .confirmationDialog(s.t("Pause and clear the return date and reminder?"), isPresented: $confirmPause,
                                titleVisibility: .visible) {
              Button(s.t("Pause"), role: .destructive) { s.setPaused(true, for: root) }
            }
        } else if root.situation != true {
          Button(s.t("Try again")) { confirmRestart = true }
            .confirmationDialog(s.t("Reopen and clear the final comparison? Your attempts will stay."),
              isPresented: $confirmRestart, titleVisibility: .visible) {
                Button(s.t("Try again"), role: .destructive) {
                  s.updateDecision(root, invalidate: true) {
                    root.completedOn = nil
                    root.comparison = nil
                  }
                }
              }
          Button(s.t("Review outcome")) { sheet = .complete }
        }
        if !results.isEmpty && !root.isPrivateOnly {
          if root.situation != true { EvidenceSummary(data: evidence) }
          Button { sheet = .lesson } label: {
            Label(s.t("Save a lesson"), systemImage: "book.closed").frame(minHeight: 44)
          }.accessibilityIdentifier("saveLesson")
        }
        Toggle(s.t("Include in observations"), isOn: Binding(get: { !root.isPrivateOnly }, set: { enabled in
          if enabled {
            s.updateDecision(root) {
              root.excludeStats = false
              for child in children { child.excludeStats = false }
            }
          }
          else { confirmExclusion = true }
        })).confirmationDialog(s.t("Exclude this experiment and review linked lessons?"), isPresented: $confirmExclusion,
                              titleVisibility: .visible) {
          Button(s.t("Exclude"), role: .destructive) {
            s.updateDecision(root, invalidate: true) {
              root.excludeStats = true
              for child in children { child.excludeStats = true }
            }
          }
        }
        if root.isPrivateOnly { Text(s.t("Excluded from observations")).font(.footnote) }
      } else {
        Button { sheet = .convert } label: {
          Label(s.t("Turn into an experiment"), systemImage: "leaf")
        }
      }
    }
    .sheet(item: $sheet) { kind in
      if kind == .attempt { PrivateVentSheet(parent: root) }
      else { DecisionUpdate(root: root, kind: kind, results: results) }
    }
  }
}

private struct DecisionUpdate: View {
  @Environment(Store.self) var s
  @Environment(\.dismiss) var dismiss
  let root: JournalEntry
  let kind: DetailSheet
  let results: [JournalEntry]
  @State private var text = ""
  @State private var expected = ""
  @State private var schedule = false
  @State private var when = Date().adding(days: 7)
  @State private var notify = false
  @State private var difference: Difference?
  var title: String {
    switch kind {
    case .lesson: return "Save a lesson"
    case .convert: return "Turn into an experiment"
    case .complete: return "Review outcome"
    default: return "Revisit"
    }
  }
  var canCompare: Bool { root.expectation != nil && results.contains { $0.benefit != .skipped } }
  var body: some View {
    NavigationStack {
      Form {
        Section { Text(root.decisionName).font(.headline) }
        switch kind {
        case .convert:
          TextField(s.t("What I'll try"), text: $text, axis: .vertical)
          TextField(s.t("My expectation"), text: $expected, axis: .vertical)
        case .schedule:
          ReviewDateFields(scheduled: $schedule, when: $when, notify: $notify)
        case .complete:
          if canCompare {
            if let expected = root.expectation { Text(expected).font(.headline) }
            Picker(s.t("Compared with my expectation"), selection: $difference) {
              Text(s.t("Skip")).tag(Difference?.none)
              ForEach(Difference.allCases, id: \.self) { item in
                Text(s.t(item.label)).tag(Optional(item))
              }
            }.pickerStyle(.inline)
          }
          Text(s.t("You can finish without a rating. Your history stays available."))
        case .lesson:
          TextField(s.t("What do I want to remember?"), text: $text, axis: .vertical)
            .lineLimit(3...8).accessibilityIdentifier("lessonText")
          Text(s.t("Review this suggestion in My Manual before confirming it.")).font(.footnote)
          ForEach(results) { item in
            Text(s.date(item.created) + " · " + s.t(item.benefit?.label ?? item.difference?.label ?? "What happened"))
          }
        default: EmptyView()
        }
      }.navigationTitle(s.t(title)).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(s.t("Cancel")) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(s.t("Save")) { save() }.disabled((kind == .lesson || kind == .convert) && text.cleaned == nil)
              .accessibilityIdentifier("applyDecision")
          }
        }.onAppear {
          difference = root.difference
          if kind == .convert { text = root.bodyText }
          if let value = root.revisit {
            schedule = true
            when = max(Date().midnight, value)
            notify = root.notifyOnReturn == true
          }
        }
    }
  }
  func save() {
    let ok = s.updateDecision(root, invalidate: kind == .complete) {
      switch kind {
      case .lesson:
        let memory = PersonalMemory()
        memory.statement = text.cleaned ?? ""
        memory.sources = [root.id] + results.map(\.id)
        memory.category = 9
        s.db.insert(memory)
      case .convert:
        root.actionText = text.cleaned
        root.expectation = expected.cleaned
      case .complete:
        root.comparison = canCompare ? difference?.rawValue : nil
        if root.completedOn == nil { root.completedOn = .now }
        root.revisit = nil
        root.notifyOnReturn = false
      case .schedule:
        root.setReturn(schedule ? when : nil, notify: notify && !s.demo)
      case .attempt: break
      }
    }
    guard ok else { return }
    if kind == .schedule || kind == .complete { Task { await s.syncReminder(root) } }
    dismiss()
  }
}

extension String {
  var cleaned: String? {
    let value = trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
  }
}

struct EditBenefit: View {
  @Environment(Store.self) var s
  var entry: JournalEntry
  @State private var editing = false
  @State private var selected: Benefit?
  var body: some View {
    if let value = entry.benefit {
      Button {
        selected = value
        editing = true
      } label: {
        Label(s.t(value.label) + " · " + s.t("Edit"), systemImage: value.icon)
      }.sheet(isPresented: $editing) {
        NavigationStack {
          Form { BenefitButtons(selected: $selected) }.navigationTitle(s.t("How did it go?"))
            .toolbar {
              ToolbarItem(placement: .cancellationAction) { Button(s.t("Cancel")) { editing = false } }
              ToolbarItem(placement: .confirmationAction) {
                Button(s.t("Save")) {
                  guard let selected else { return }
                  if s.updateDecision(entry, invalidate: true, change: {
                    entry.effect = selected.rawValue
                    if selected == .skipped, let id = entry.followUpTo {
                      let notes = s.db.all(JournalEntry.self)
                      if let root = notes.first(where: { $0.id == id }),
                         !root.outcomes(from: notes).contains(where: { $0.benefit != .skipped }) {
                        root.comparison = nil
                      }
                    }
                  }) {
                    editing = false
                  }
                }.disabled(selected == nil)
              }
            }
        }
      }
    }
  }
}
