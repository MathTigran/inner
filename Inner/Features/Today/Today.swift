import SwiftData
import SwiftUI

let metrics = ["Mood", "Energy", "Stress", "Focus"]
struct Today: View {
  @Environment(Store.self) var s
  @Environment(\.scenePhase) var phase
  @Query var checks: [DailyCheckIn]
  @State private var now = Date()
  @State private var show = false
  @State private var settings = false
  var check: DailyCheckIn? { checks.first { $0.day == now.key } }
  var greeting: String {
    let name = s.profile.name
    return s.t(now.hour < 12 ? "Good morning" : now.hour < 18 ? "Good afternoon" : "Good evening")
      + (name.isEmpty ? "." : ", " + name + ".")
  }
  var body: some View {
    Page {
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text(s.date(now)).font(.subheadline.weight(.medium)).foregroundStyle(Color.pine)
          Spacer()
          Button {
            settings = true
          } label: {
            Image(systemName: "person.crop.circle").font(.title).frame(width: 44, height: 44)
          }.accessibilityLabel(s.t("Settings"))
        }
        Text(greeting).font(.largeTitle.bold()).foregroundStyle(Color.ink)
      }
      ReflectionHero()
      Button {
        show = true
      } label: {
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text(s.t("How are you feeling today?")).font(.headline)
            Spacer()
            Image(systemName: check == nil ? "plus.circle" : "pencil")
          }
          if let c = check {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64))], spacing: 12) {
              ForEach(0..<4, id: \.self) { i in
                VStack {
                  Text(s.t(metrics[i])).font(.caption).foregroundStyle(.secondary)
                  Text("\(c.values[i])").font(.title2.bold()).foregroundStyle(Color.pine)
                }
              }
            }
            if let note = c.contextNote {
              Text(note).font(.subheadline).multilineTextAlignment(.leading).lineLimit(2)
            }
          } else {
            Text(s.t("Check in · 20 seconds")).foregroundStyle(Color.pine)
          }
        }.tile()
      }.buttonStyle(.plain).accessibilityIdentifier("check")
      Suggestion()
      ActiveExperiment()
      NavigationLink {
        Weekend()
      } label: {
        Label(
          s.t(
            now.weekday == 2
              ? "Did your weekend help you recover?" : "How would you like to feel on Monday?"),
          systemImage: "sun.horizon"
        ).tile(.apricot)
      }
      if now.hour >= 17 {
        Text(s.t("Evening reflection")).font(.title2.bold())
        ForEach(
          [
            "What gave you energy today?", "What drained your energy?",
            "What would you like to do differently tomorrow?",
          ], id: \.self
        ) { q in ComposeButton(prompt: s.t(q), voice: false, label: s.t(q)) }
      }
    }.navigationDestination(isPresented: $settings) { Preferences() }
      .sheet(isPresented: $show) { CheckForm(existing: check) }
      .onChange(of: phase) { _, _ in now = Date() }.onReceive(
        NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
      ) { _ in now = Date() }
  }
}
struct CheckForm: View {
  @Environment(Store.self) var s
  @Environment(\.dismiss) var dismiss
  let existing: DailyCheckIn?
  @State private var values = [3, 3, 3, 3]
  @State private var sleep = 7.0
  @State private var contextNote = ""
  var body: some View {
    NavigationStack {
      Page {
        ForEach(0..<4, id: \.self) { index in
          VStack(alignment: .leading) {
            Text(s.t(metrics[index])).font(.headline)
            HStack {
              ForEach(1...5, id: \.self) { score in
                Button {
                  values[index] = score
                } label: {
                  Text("\(score)").bold().frame(maxWidth: .infinity, minHeight: 46).background(
                    values[index] == score ? Color.pine : Color.panel, in: Capsule()
                  ).foregroundStyle(values[index] == score ? Color.paper : Color.ink)
                }.accessibilityLabel(s.t(metrics[index]) + " \(score)").accessibilityAddTraits(
                  values[index] == score ? .isSelected : [])
              }
            }
          }
        }
        Stepper(value: $sleep, in: 0...24, step: 0.25) {
          Text(s.t("Sleep") + " · " + sleep.formatted() + " " + s.t("hours"))
        }
        VStack(alignment: .leading, spacing: 8) {
          Text(s.t("What happened?")).font(.headline)
          TextField(s.t("Optional · A moment that stood out"), text: $contextNote, axis: .vertical)
            .lineLimit(2...6).accessibilityIdentifier("checkNote")
        }.tile()
      }.navigationTitle(s.t("Daily check-in")).toolbar {
        Button(s.t("Save")) {
          let c = s.db.all(DailyCheckIn.self).first { $0.day == Date().key } ?? DailyCheckIn()
          c.day = Date().key
          c.values = values
          c.sleep = sleep
          let note = contextNote.trimmingCharacters(in: .whitespacesAndNewlines)
          c.contextNote = note.isEmpty ? nil : note
          if c.modelContext == nil { s.db.insert(c) }
          s.save()
          dismiss()
        }.accessibilityIdentifier("saveCheck")
      }
    }.onAppear {
      if let c = existing {
        values = c.values
        sleep = c.sleep
        contextNote = c.contextNote ?? ""
      }
    }.sensoryFeedback(.selection, trigger: values)
  }
}
struct ReflectionHero: View {
  @Environment(Store.self) var s
  var body: some View {
    VStack(spacing: 12) {
      Text(s.t("What's on your mind?")).font(.title2.bold())
      Text(s.t("Talk freely. We'll help you make sense of it.")).font(.subheadline).foregroundStyle(
        .secondary)
      HStack(spacing: 18) {
        Wave()
        ComposeButton(voice: true, label: "")
        Wave().scaleEffect(x: -1, y: 1)
      }.padding(.vertical, 8)
      ComposeButton(voice: false, label: s.t("Write instead"))
    }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 6).tile(
      .mintWash)
  }
}
struct Wave: View {
  var levels: [CGFloat] = [5, 10, 7, 19, 30, 14, 24, 44, 28, 12, 22, 10]
  var body: some View {
    HStack(spacing: 3) {
      ForEach(levels.indices, id: \.self) { i in
        Capsule().fill(Color.pine.opacity(0.55)).frame(maxWidth: 4).frame(height: levels[i])
      }
    }.frame(height: 52).accessibilityHidden(true)
  }
}
