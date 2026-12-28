import SwiftData
import SwiftUI

let goals = [
  "Improve productivity", "Have more energy", "Reduce stress", "Sleep better",
  "Understand my emotions", "Build better routines", "Recover after work", "Improve focus",
  "Find more balance",
]
let challenges = [
  "I feel mentally exhausted after work", "I struggle to relax",
  "I spend too much time on my phone", "I procrastinate", "I overthink",
  "My sleep schedule is inconsistent", "I struggle to maintain habits",
  "I don't know how to spend my weekends", "I feel like I'm not reaching my potential",
]
let interests = [
  "Neuroscience", "Psychology", "Productivity", "Sleep", "Mental performance", "Relationships",
  "Physical health", "Philosophy", "Personal development",
]
let privacy =
  "Your journal stays on this device. You choose which memories to confirm. Transcription and reflection work offline. You can keep audio with your entry or save just the text you write. Delete all your data in Settings."
struct ProfileFields: View {
  @Environment(Store.self) var s
  func clock(_ key: String, _ minutes: Binding<Int>) -> some View {
    DatePicker(
      s.t(key),
      selection: Binding(
        get: {
          cal.date(
            bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0,
            of: Date()) ?? Date()
        }, set: { minutes.wrappedValue = $0.hour * 60 + cal.component(.minute, from: $0) }),
      displayedComponents: .hourAndMinute)
  }
  var body: some View {
    @Bindable var p = s.profile
    @Bindable var a = s.settings
    TextField(s.t("First name"), text: $p.name).textContentType(.givenName)
    Picker(s.t("Language"), selection: $a.lang) {
      Text("English").tag("en")
      Text("Русский").tag("ru")
    }.pickerStyle(.segmented)
    DisclosureGroup(s.t("More about me · optional")) {
      personalField("My work", "Role or type of work", $p.work)
      personalField("Hobbies", "Photography, cycling", $p.hobbies)
      personalField("How I unwind", "A walk, reading", $p.relaxation)
      personalField("Favorite things", "Jazz, fresh coffee", $p.favorites)
      Text(s.t("Separate ideas with commas. Your hobbies, ways to relax and favorites can appear in weekend plans."))
        .font(.footnote).foregroundStyle(.secondary)
    }
    Toggle(s.t("Set typical hours"), isOn: $p.schedule)
    if p.schedule {
      clock("Wake up", $p.wake)
      clock("Bedtime", $p.bed)
      clock("Start work", $p.start)
      clock("Finish work", $p.end)
    }
  }
  private func personalField(_ title: String, _ hint: String, _ value: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(s.t(title)).font(.subheadline.bold())
      TextField(s.t(hint), text: value, axis: .vertical)
        .accessibilityLabel(s.t(title)).lineLimit(1...4)
    }.padding(.vertical, 6)
  }
}
struct Choices: View {
  @Environment(Store.self) var s
  let items: [String]
  @Binding var selection: [String]
  var body: some View {
    ForEach(items, id: \.self) { key in
      let selected = selection.contains(key)
      Button {
        if selected { selection.removeAll { $0 == key } } else { selection.append(key) }
      } label: {
        HStack {
          Text(s.t(key)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
          Spacer()
          Image(systemName: selected ? "checkmark.circle.fill" : "circle")
        }.padding(.vertical, 9)
      }.sensoryFeedback(.selection, trigger: selected)
    }
  }
}
struct Welcome: View {
  @Environment(Store.self) var s
  @State private var step = 0
  let titles = [
    "Get to know yourself.", "About you", "Your goals", "Current challenges", "Your interests",
    "Private by design",
  ]
  var body: some View {
    @Bindable var p = s.profile
    VStack {
      if step > 0 {
        HStack {
          Button(s.t("Back")) { step -= 1 }
          ProgressView(value: Double(step), total: 5)
        }.padding()
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if step == 0 { Bloom().frame(maxWidth: 300).frame(maxWidth: .infinity) }
          Text(s.t(titles[step])).font(.largeTitle.bold()).foregroundStyle(Color.ink)
          switch step {
          case 0:
            Text(
              s.t(
                "A private space to reflect, understand your patterns, and build a life that works for you."
              )
            ).font(.title3).foregroundStyle(.secondary)
          case 1: VStack(spacing: 18) { ProfileFields() }.tile()
          case 2: Choices(items: goals, selection: $p.goals)
          case 3: Choices(items: challenges, selection: $p.challenges)
          case 4: Choices(items: interests, selection: $p.interests)
          default:
            Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(Color.pine)
            Text(s.t(privacy)).lineSpacing(6)
          }
        }.padding(26)
      }.id(step)
      Button {
        if step == 5 {
          p.ready = true
          s.save()
        } else {
          step += 1
        }
      } label: {
        Text(s.t(step == 0 ? "Get started" : step == 5 ? "Open Inner" : "Continue")).frame(
          maxWidth: .infinity)
      }.primaryAction().accessibilityIdentifier("next")
      if step == 0 { Button(s.t("Explore demo")) { s.switchMode(true) }.padding(8) }
    }.padding(.horizontal).padding(.bottom).background(Color.paper)
  }
}
