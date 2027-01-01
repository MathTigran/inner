import AVFoundation
import SwiftUI

// Only one passage is queued at once. Skipping and speed changes invalidate
// the old utterance before it can advance a different story.
@MainActor @Observable
final class LocalNarrator: NSObject, AVSpeechSynthesizerDelegate {
  private var synthesizer: AVSpeechSynthesizer?
  private var activeID: ObjectIdentifier?
  private var script: [String] = []
  private var voice: AVSpeechSynthesisVoice?
  private(set) var position = 0
  private(set) var playing = false
  private(set) var paused = false
  private(set) var failed = false
  private(set) var speed: Float = 1

  func toggle(_ words: [String], language: String, preferred: AVSpeechSynthesisVoice? = nil) {
    if playing {
      if paused {
        if synthesizer?.continueSpeaking() == true { paused = false }
        else { speak() }
      } else {
        paused = true
        if synthesizer?.pauseSpeaking(at: .immediate) != true { cancelLine() }
      }
      return
    }
    guard !words.isEmpty else { return }
    failed = false
    script = words
    voice = preferred ?? AVSpeechSynthesisVoice(language: language == "ru" ? "ru-RU" : "en-US")
    guard voice != nil else { failed = true; return }
    if position >= script.count { position = 0 }
    speak()
  }

  private func speak() {
    cancelLine()
    guard script.indices.contains(position) else { stop(); return }
    let engine = synthesizer ?? AVSpeechSynthesizer()
    engine.delegate = self
    synthesizer = engine
    let utterance = AVSpeechUtterance(string: script[position])
    utterance.voice = voice
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9 * speed
    utterance.postUtteranceDelay = 0.35
    activeID = ObjectIdentifier(utterance)
    playing = true
    paused = false
    engine.speak(utterance)
  }

  func changeSpeed(_ newValue: Float) {
    speed = newValue
    if playing { seek(position) }
  }
  func seek(_ newPosition: Int) {
    cancelLine()
    position = max(0, newPosition)
    if playing && !paused { speak() }
  }
  private func cancelLine() {
    activeID = nil
    synthesizer?.stopSpeaking(at: .immediate)
  }
  func stop() {
    cancelLine()
    synthesizer?.delegate = nil
    synthesizer = nil
    voice = nil
    script = []
    position = 0
    playing = false
    paused = false
    failed = false
  }
  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    let identity = ObjectIdentifier(utterance)
    Task { @MainActor [weak self] in
      guard let self, activeID == identity, !paused else { return }
      activeID = nil
      position += 1
      speak()
    }
  }
}

struct NarrationPlayer: View {
  @Environment(Store.self) var s
  @Environment(\.scenePhase) private var phase
  @State private var reader = LocalNarrator()
  @State private var choices: [AVSpeechSynthesisVoice] = []
  @State private var sample = LocalNarrator()
  @AppStorage("StoryVoiceRU") private var russian = ""
  @AppStorage("StoryVoiceEN") private var english = ""
  @State private var demoChoice = ""
  @State private var choosing = false
  var choice: Binding<String> {
    if s.demo { return $demoChoice }
    return language == "ru" ? $russian : $english
  }
  var selectedVoice: AVSpeechSynthesisVoice? {
    choices.first { $0.identifier == choice.wrappedValue } ?? choices.first
  }
  private func label(_ voice: AVSpeechSynthesisVoice) -> String {
    let quality = voice.quality == .premium ? " · Premium" : voice.quality == .enhanced ? " · " + s.t("Enhanced") : ""
    return voice.name + " · " + voice.language + quality
  }
  let story: WeekStory
  let language: String
  private var words: [String] { story.passages.map(\.words) }
  var body: some View {
    VStack(spacing: 14) {
      Button {
        choosing.toggle()
        if !choosing { sample.stop() }
      } label: {
        HStack {
          Text(s.t("Narrator") + " · " + (selectedVoice?.name ?? s.t("System")))
          Spacer()
          Image(systemName: choosing ? "chevron.up" : "chevron.down")
        }.frame(minHeight: 40)
      }.accessibilityIdentifier("chooseVoice")
      if choosing {
        VStack(alignment: .leading,spacing: 8) {
          Picker(s.t("Voice"), selection: choice) {
            Text(s.t("Best available")).tag("")
            ForEach(choices, id: \.identifier) { voice in
              Text(label(voice)).tag(voice.identifier)
            }
          }.pickerStyle(.menu)
          Button {
            reader.stop()
            if sample.playing { sample.stop() }
            else { sample.toggle([s.t("Listen to the sound of this voice. Here is where the story begins.")], language: language, preferred: selectedVoice) }
          } label: {
            Label(s.t(sample.playing ? "Stop" : "Preview voice"), systemImage:"speaker.wave.2")
          }.accessibilityIdentifier("previewVoice")
          Text(s.t("For more natural voices, download an enhanced voice in iPhone Accessibility settings, then reopen this screen."))
            .font(.footnote).foregroundStyle(.secondary)
        }.padding(.top, 8)
      }
      HStack {
        Label("\(reader.position + 1) / \(story.passages.count)", systemImage: "waveform")
          .font(.subheadline.monospacedDigit()).accessibilityIdentifier("storyProgress")
        Spacer()
        Menu(String(format: "%g×", reader.speed)) {
          ForEach([Float(0.8),1,1.15,1.3], id: \.self) { value in
            Button(String(format: "%g×",value)) { reader.changeSpeed(value) }
          }
        }.accessibilityLabel(s.t("Reading speed"))
      }
      ProgressView(value: Double(reader.position + 1), total: Double(story.passages.count))
      HStack(spacing: 28) {
        Button { reader.seek(reader.position - 1) } label: {
          Image(systemName: "backward.end.fill").frame(width: 44,height: 44)
        }.disabled(reader.position <= 0).accessibilityLabel(s.t("Previous passage"))
        Button { sample.stop(); reader.toggle(words,language: language, preferred: selectedVoice) } label: {
          Image(systemName: reader.playing && !reader.paused ? "pause.circle.fill" : "play.circle.fill")
            .font(.system(size: 62))
        }.accessibilityLabel(s.t(!reader.playing ? "Play" : reader.paused ? "Resume" : "Pause"))
          .accessibilityIdentifier("storyPlay")
        Button { reader.seek(reader.position + 1) } label: {
          Image(systemName: "forward.end.fill").frame(width: 44,height: 44)
        }.disabled(reader.position + 1 >= story.passages.count).accessibilityLabel(s.t("Next passage"))
          .accessibilityIdentifier("storyForward")
      }.font(.title2)
      if reader.playing { Button(s.t("Stop")) { reader.stop(); sample.stop() }.accessibilityIdentifier("storyStop") }
      if reader.failed || sample.failed { Text(s.t("No voice available. Read the summary instead.")) }
    }.tile(.mintWash)
      .task(id: language) {
        let local = language == "ru" ? "ru-RU" : "en-US"
        let standard = AVSpeechSynthesisVoice(language: local)?.identifier
        choices = AVSpeechSynthesisVoice.speechVoices().filter {
          $0.language.hasPrefix(language + "-") && !$0.voiceTraits.contains(.isPersonalVoice) &&
            !$0.voiceTraits.contains(.isNoveltyVoice)
        }.sorted { a, b in
          if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
          if (a.language == local) != (b.language == local) { return a.language == local }
          if (a.identifier == standard) != (b.identifier == standard) { return a.identifier == standard }
          return a.name < b.name
        }
        if !choices.contains(where: { $0.identifier == choice.wrappedValue }) { choice.wrappedValue = "" }
      }
      .onChange(of: choice.wrappedValue) { _,_ in reader.stop(); sample.stop() }
      .onChange(of: words) { _,_ in reader.stop() }
      .onChange(of: phase) { _, state in if state != .active { reader.stop(); sample.stop() } }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in reader.stop() }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { info in
        if let reason = info.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
           reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { reader.stop(); sample.stop() }
      }
      .onDisappear { reader.stop(); sample.stop() }
  }
}
