import SwiftData
import SwiftUI

let experimentTitle = "Experiments"
func average(_ values: [Int]) -> String {
  guard !values.isEmpty else { return "–" }
  return (Double(values.reduce(0, +)) / Double(values.count)).formatted(
    .number.precision(.fractionLength(1)))
}
extension BehavioralExperiment {
  func log(_ d: Date) -> ExperimentLog {
    if let l = logs.first(where: { $0.day == d.key }) { return l }
    let l = ExperimentLog()
    l.created = d
    l.day = d.key
    logs.append(l)
    return l
  }
}
struct ActiveExperiment: View {
  @Environment(Store.self) var s
  @Query(sort: \BehavioralExperiment.created, order: .reverse) var trials: [BehavioralExperiment]
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      NavigationLink {
        Page {
          NavigationLink(s.t("Start an experiment")) { ExperimentForm(title: "") }
          ForEach(trials) { x in NavigationLink(x.title) { Trial(x: x) } }
        }.navigationTitle(s.t(experimentTitle))
      } label: {
        Label(s.t(experimentTitle), systemImage: "flask").font(.headline)
      }
      if let x = trials.first(where: { $0.decision.isEmpty }) {
        NavigationLink {
          Trial(x: x)
        } label: {
          Text(x.title).font(.title3.bold())
        }
        Text(s.t("Day") + " \(x.day) / \(x.days)")
        if Date() < x.end {
          Completion(x: x, date: Date())
        } else {
          NavigationLink(s.t("Review results")) { Trial(x: x) }
        }
      } else {
        NavigationLink(s.t("Start an experiment")) { ExperimentForm(title: walk) }
      }
    }.tile()
  }
}
struct Completion: View {
  @Environment(Store.self) var s
  let x: BehavioralExperiment
  let date: Date
  var body: some View {
    let log = x.logs.first { $0.day == date.key }
    Toggle(
      s.date(date),
      isOn: Binding(
        get: { log?.done ?? false },
        set: {
          x.log(date).done = $0
          s.save()
        }))
  }
}
struct ExperimentForm: View {
  @Environment(Store.self) var s
  @Environment(\.dismiss) var dismiss
  @Query var trials: [BehavioralExperiment]
  @State var title: String
  @State var days = 7
  @State var metric = 1
  @State var detail = ""
  @State var hypothesis = ""
  var body: some View {
    Form {
      if let x = trials.first(where: { $0.decision.isEmpty }) {
        Section(s.t("Finish your current experiment first")) {
          NavigationLink(x.title) { Trial(x: x) }
        }
      } else {
        TextField(s.t("Title"), text: $title, axis: .vertical)
        TextField(s.t("How will you do it?"), text: $detail, axis: .vertical)
        TextField(s.t("What might change?"), text: $hypothesis, axis: .vertical)
        Stepper(s.t("Days") + " · \(days)", value: $days, in: 1...30)
        Picker(s.t("Measure"), selection: $metric) {
          ForEach(metrics.indices, id: \.self) { i in Text(s.t(metrics[i])).tag(i) }
        }
        Button(s.t("Start")) {
          guard !s.db.all(BehavioralExperiment.self).contains(where: { $0.decision.isEmpty }) else {
            return
          }
          let x = BehavioralExperiment()
          x.title = s.t(title)
          x.days = days
          x.metric = metric
          x.detail = detail.isEmpty ? x.title : detail
          x.hypothesis = hypothesis.isEmpty ? s.t("Will this change my score?") : hypothesis
          s.db.insert(x)
          s.save()
          dismiss()
        }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
      }
    }.navigationTitle(s.t(experimentTitle)).onAppear { title = s.t(title) }
  }
}
struct Trial: View {
  @Environment(Store.self) var s
  @Query var checks: [DailyCheckIn]
  @Bindable var x: BehavioralExperiment
  @State private var restart = false
  @State private var choice = ""
  @State private var confirmDecision = false
  let decisions = ["Keep it", "Try again", "Modify it", "Stop"]
  func score(_ label: String, _ start: Date, _ end: Date) -> String {
    let values = checks.filter { $0.created >= start && $0.created < end }.map {
      $0.values[x.metric]
    }
    return s.t(label) + " · " + average(values) + " (n = \(values.count))"
  }
  var body: some View {
    Page {
      Text(x.title).font(.title.bold())
      if x.detail != x.title { Text(x.detail) }
      Text(x.hypothesis)
      Text(s.date(x.created) + " – " + s.date(x.end.adding(days: -1)))
      if x.decision.isEmpty {
        ForEach(0..<x.day, id: \.self) { i in
          let d = x.created.midnight.adding(days: i)
          VStack {
            Completion(x: x, date: d)
            TextField(
              s.t("Optional note"),
              text: Binding(
                get: { x.logs.first { $0.day == d.key }?.note ?? "" }, set: { x.log(d).note = $0 }))
          }.tile()
        }
      }
      VStack(alignment: .leading, spacing: 10) {
        Text("\(100*x.count/x.days)% · " + s.t(metrics[x.metric])).font(.title2.bold())
        Text(score("Before", x.created.midnight.adding(days: -x.days), x.created.midnight))
        Text(score("During", x.created.midnight, x.end))
        Text(s.t("Other factors may explain differences.")).font(.footnote)
      }.tile(.mintWash)
      if x.decision.isEmpty {
        TextField(s.t("How did it feel?"), text: $x.assessment, axis: .vertical).tile()
        Text(s.t("Would you like to keep this in your routine?")).font(.headline)
        ForEach(decisions, id: \.self) { d in
          Button(s.t(d)) {
            choice = d
            confirmDecision = true
          }
        }
      } else {
        Text(s.t(x.decision)).bold()
        Text(x.assessment)
      }
      if !x.assessment.isEmpty {
        Button(s.t("Save lesson to manual")) {
          let m = PersonalMemory()
          m.statement = x.assessment
          m.confirmed = true
          s.db.insert(m)
          s.save()
        }.disabled(s.db.all(PersonalMemory.self).contains { $0.statement == x.assessment })
      }
    }.confirmationDialog(
      s.t("Finish experiment?"),
      isPresented: $confirmDecision,
      titleVisibility: .visible
    ) {
      Button(s.t(choice)) {
        x.decision = choice
        x.days = x.day
        s.save()
        restart = [decisions[1], decisions[2]].contains(choice)
      }
    }.navigationDestination(isPresented: $restart) {
      ExperimentForm(
        title: x.title, days: x.days, metric: x.metric, detail: x.detail, hypothesis: x.hypothesis)
    }
  }
}
