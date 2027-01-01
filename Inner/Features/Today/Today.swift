import SwiftData
import SwiftUI

import HealthKit

enum SleepReader {
  // Yesterday at local noon to today's noon, or now if the night is still in progress.
  static func window(now: Date, calendar: Calendar = .current) -> DateInterval {
    let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
    let start = calendar.date(byAdding: .day, value: -1, to: noon) ?? noon
    return DateInterval(start: start, end: min(noon,now))
  }

  static func minutes(_ intervals: [DateInterval], in window: DateInterval) -> Int {
    var end = window.start
    var seconds: TimeInterval = 0
    for interval in intervals.sorted(by: { $0.start < $1.start }) {
      let left = max(end,interval.start), right = min(window.end,interval.end)
      if right > left {
        seconds += right.timeIntervalSince(left)
        end = right
      }
    }
    return min(1440,Int((seconds / 60).rounded()))
  }

  static func isSleep(_ value: Int) -> Bool {
    switch HKCategoryValueSleepAnalysis(rawValue: value) {
    case .asleepCore, .asleepDeep, .asleepREM, .asleepUnspecified: return true
    default: return false
    }
  }

  static func read() async throws -> Int {
    let health = HKHealthStore()
    let type = HKCategoryType(.sleepAnalysis)
    try await health.requestAuthorization(toShare: [], read: [type])
    try Task.checkCancellation()
    let bounds = window(now: .now)
    let predicate = HKQuery.predicateForSamples(withStart: bounds.start, end: bounds.end)
    let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: type, predicate: predicate)], sortDescriptors: [])
    let samples = try await query.result(for: health)
    let ranges = samples.compactMap { sample -> DateInterval? in
      guard isSleep(sample.value), sample.endDate > sample.startDate else { return nil }
      return DateInterval(start: sample.startDate, end: sample.endDate)
    }
    return minutes(ranges, in: bounds)
  }
}

private struct SleepImport: View {
  @Environment(Store.self) private var s
  @Binding var sleep: Double
  @State private var reading = false
  @State private var proposed = 0
  @State private var show = false
  @State private var noData = false
  var body: some View {
    if !s.demo && HKHealthStore.isHealthDataAvailable() {
      VStack(alignment: .leading, spacing: 6) {
        Button { reading = true } label: {
          Label(s.t("Get sleep from Health"), systemImage: "bed.double")
        }.disabled(reading).accessibilityIdentifier("importSleep")
        if reading { ProgressView() }
        Text(s.t(noData ? "Sleep unavailable" : "Sleep window")).font(.footnote).foregroundStyle(.secondary)
      }
      .task(id: reading) {
        guard reading else { return }
        let minutes = (try? await SleepReader.read()) ?? 0
        guard !Task.isCancelled else { return }
        reading = false
        noData = minutes == 0
        if minutes > 0 { proposed = minutes; show = true }
      }
      .alert(s.t("Use this sleep duration?"), isPresented: $show) {
        Button(s.t("Use duration")) { sleep = Double(proposed) / 60 }
        Button(s.t("Cancel"),role: .cancel) {}
      } message: {
        Text(String(format: s.t("Sleep duration preview"),proposed/60,proposed%60))
      }
    }
  }
}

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
      GoalPin()
      PrivateVentButton(prominent: true)
      RecentEntry(saved: s.lastJournalSave)
      WordWeekLink(home: true)
      DayLink(day: now, allowYesterday: true)
      ReturnList()
      SituationButton()
      BeginDecision(prominent: false)
      LookBack()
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
            if let walked = c.walked {
              Label(s.t(walked ? "Went for a walk" : "No walk today"),
                    systemImage: walked ? "figure.walk" : "minus.circle").font(.subheadline)
            }
            if let note = c.contextNote {
              Text(note).font(.subheadline).multilineTextAlignment(.leading).lineLimit(2)
            }
          } else {
            Text(s.t("Check in · 20 seconds")).foregroundStyle(Color.pine)
          }
        }.tile()
      }.buttonStyle(.plain).accessibilityIdentifier("check")
      NavigationLink {
        CaptureTools()
      } label: {
        HStack(spacing: 12) {
          Image(systemName: "square.grid.2x2").font(.title3)
          VStack(alignment: .leading, spacing: 5) {
            Text(s.t("More tools")).font(.headline)
            Text(s.t("Capture tools preview")).font(.subheadline).foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.right").accessibilityHidden(true)
        }.multilineTextAlignment(.leading).tile().contentShape(Rectangle())
      }.accessibilityIdentifier("moreTools")
    }.navigationDestination(isPresented: $settings) { Preferences() }
      .sheet(isPresented: $show) { CheckForm(existing: check) }
      .onChange(of: phase) { _, _ in now = Date() }.onReceive(
        NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
      ) { _ in now = Date() }
  }
}
private struct CaptureTools: View {
  @Environment(Store.self) private var s

  var body: some View {
    Page {
      ReflectionHero()
      VStack(spacing: 0) {
        NavigationLink { Library() } label: {
          row("Library", icon: "books.vertical")
        }
        Divider()
        NavigationLink { Weekend() } label: {
          row("Weekend plan", icon: "calendar")
        }
      }.tile()
      ActiveExperiment()
    }.navigationTitle(s.t("More tools")).navigationBarTitleDisplayMode(.inline)
  }

  private func row(_ key: String, icon: String) -> some View {
    HStack {
      Label(s.t(key), systemImage: icon).font(.headline)
      Spacer()
      Image(systemName: "chevron.right").accessibilityHidden(true)
    }.frame(minHeight: 52).multilineTextAlignment(.leading).contentShape(Rectangle())
  }
}

struct CheckForm: View {
  @Environment(Store.self) var s
  @Environment(\.dismiss) var dismiss
  let existing: DailyCheckIn?
  @State private var values = [3, 3, 3, 3]
  @State private var sleep = 7.0
  @State private var contextNote = ""
  @State private var walked: Bool?
  @State private var saveFailed = false
  var body: some View {
    NavigationStack {
      Page {
        ForEach(0..<4, id: \.self) { index in
          VStack(alignment: .leading) {
            Text(index == 0 ? s.t("Mood") + " · " + s.moodName(values[0]) : s.t(metrics[index])).font(.headline)
            HStack {
              ForEach(1...5, id: \.self) { score in
                Button {
                  values[index] = score
                } label: {
                  Text("\(score)").bold().frame(maxWidth: .infinity, minHeight: 46).background(
                    values[index] == score ? Color.pine : Color.panel, in: Capsule()
                  ).foregroundStyle(values[index] == score ? Color.paper : Color.ink)
                }.accessibilityLabel(index == 0 ? s.t("Mood") + " · " + s.moodName(score) : s.t(metrics[index]) + " \(score)").accessibilityAddTraits(
                  values[index] == score ? .isSelected : [])
              }
            }
          }
        }
        Stepper(value: $sleep, in: 0...24, step: 0.25) {
          let total = Int((sleep * 60).rounded())
          Text(s.t("Sleep") + " · " + String(format: s.t("Hour minute format"),total/60,total%60))
        }
        SleepImport(sleep: $sleep)
        VStack(alignment: .leading, spacing: 8) {
          Text(s.t("Walk today?")).font(.headline)
          Picker(s.t("Walk today?"), selection: $walked) {
            Text(s.t("Skip")).tag(nil as Bool?)
            Text(s.t("Yes")).tag(true as Bool?)
            Text(s.t("No")).tag(false as Bool?)
          }.pickerStyle(.segmented).accessibilityIdentifier("walkChoice")
          Text(s.t("Compare your energy on days with and without a walk in Insights."))
            .font(.footnote).foregroundStyle(.secondary)
        }.tile(.mintWash)
        VStack(alignment: .leading, spacing: 8) {
          Text(s.t("What happened?")).font(.headline)
          TextField(s.t("Optional · A moment that stood out"), text: $contextNote, axis: .vertical)
            .lineLimit(2...6).accessibilityIdentifier("checkNote")
        }.tile()
      }.navigationTitle(s.t("Daily check-in")).toolbar {
        Button(s.t("Save")) {
          let day = Date().key
          let current = s.db.all(DailyCheckIn.self).first { $0.day == day }
          let c = current ?? DailyCheckIn()
          let previous = (c.values, c.sleep, c.walked, c.contextNote)
          c.day = day
          c.values = values
          c.sleep = sleep
          c.walked = walked
          let note = contextNote.trimmingCharacters(in: .whitespacesAndNewlines)
          c.contextNote = note.isEmpty ? nil : note
          if c.modelContext == nil { s.db.insert(c) }
          do {
            try s.db.save()
            dismiss()
          } catch {
            if current == nil { s.db.delete(c) }
            else { (c.values, c.sleep, c.walked, c.contextNote) = previous }
            saveFailed = true
          }
        }.accessibilityIdentifier("saveCheck")
      }
    }.onAppear {
      if let c = existing {
        values = c.values
        sleep = c.sleep
        contextNote = c.contextNote ?? ""
        walked = c.walked
      }
    }.sensoryFeedback(.selection, trigger: values)
      .alert(s.t("Could not save. Please retry."), isPresented: $saveFailed) {
        Button("OK") {}
      }
  }
}
struct ReflectionHero: View {
  @Environment(Store.self) var s
  @State private var starter = ""

  private var russian: Bool { s.settings.lang == "ru" }
  private var prompts: [String] {
    if russian {
      return [
        "Сейчас больше всего хочется…",
        "Мне трудно сказать вслух…",
        "Мне сейчас нужна поддержка или решение?",
      ]
    }
    return [
      "Right now, what I want most is…",
      "It’s hard for me to say out loud…",
      "Do I need support or a solution right now?",
    ]
  }

  private func clearStarter() { starter = "" }

  var body: some View {
    VStack(spacing: 12) {
      Text(starter.isEmpty ? s.t("What's on your mind?") : starter)
        .font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
      Text(russian
        ? "Нет сил писать? Можно ответить голосом. Хватит и одной фразы."
        : "Too tired to type? Say it out loud. One sentence is enough.")
        .font(.subheadline).foregroundStyle(.secondary)
      HStack(spacing: 18) {
        Wave()
        ComposeButton(prompt: starter, voice: true, label: "", onFinish: clearStarter)
        Wave().scaleEffect(x: -1, y: 1)
      }.padding(.vertical, 8)
      ComposeButton(prompt: starter, voice: false, label: s.t("Write instead"), onFinish: clearStarter)
      Menu {
        ForEach(prompts, id: \.self) { prompt in
          Button(prompt) { starter = prompt }
        }
        if !starter.isEmpty {
          Divider()
          Button(s.t("Write freely"), action: clearStarter)
        }
      } label: {
        Label(starter.isEmpty
          ? (russian ? "Не знаю, с чего начать" : "Not sure where to start?")
          : (russian ? "Сменить или убрать подсказку" : "Change or clear prompt"),
          systemImage: "text.bubble")
          .font(.subheadline.weight(.medium)).frame(minHeight: 44)
      }.accessibilityIdentifier("quickStart")
        .onChange(of: s.settings.lang) { _, _ in clearStarter() }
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
