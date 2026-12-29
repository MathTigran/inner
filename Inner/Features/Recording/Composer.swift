import AVFoundation
import SwiftData
import SwiftUI

@MainActor @Observable final class Recorder {
  var audio: AVAudioRecorder?
  var paused = false
  var levels = Array(repeating: CGFloat(4), count: 32)
  var seconds = 0.0
  var failed = false
  var pending = false
  var abandoned = false
  func begin(_ s: Store, _ j: JournalEntry) async {
    abandoned = false
    failed = false
    pending = true
    defer { pending = false }
    guard await AVAudioApplication.requestRecordPermission(), !Task.isCancelled, !abandoned else {
      failed = true
      return
    }
    do {
      let clip = JournalAudio()
      clip.file = clip.id.uuidString + ".m4a"
      let url = s.folder.appending(path: clip.file)
      let recorder = try await Task.detached(priority: .userInitiated) {
        () throws -> AVAudioRecorder in
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
        try session.setActive(true)
        let recorder = try AVAudioRecorder(
          url: url,
          settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22050, AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 48000,
          ])
        recorder.isMeteringEnabled = true
        guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
        return recorder
      }.value
      guard !Task.isCancelled && !abandoned && j.modelContext != nil else {
        recorder.stop()
        recorder.deleteRecording()
        return
      }
      j.audio = clip
      audio = recorder
      s.save()
    } catch { failed = true }
  }
  func sample() {
    guard let audio, !paused else { return }
    if !audio.isRecording {
      paused = true
      return
    }
    audio.updateMeters()
    seconds = audio.currentTime
    levels.removeFirst()
    levels.append(max(4, CGFloat(54 + audio.averagePower(forChannel: 0))))
  }
  func toggle() {
    guard let audio else { return }
    if paused {
      paused = !audio.record()
      failed = paused
    } else {
      audio.pause()
      paused = true
    }
  }
  func stop(_ j: JournalEntry) {
    guard let audio else { return }
    j.audio?.duration = max(seconds, audio.currentTime)
    audio.stop()
    self.audio = nil
    try? AVAudioSession.sharedInstance().setActive(false)
  }
}
struct ComposeButton: View {
  @Environment(Store.self) var s
  var prompt = ""
  let voice: Bool
  let label: String
  var onFinish: (() -> Void)? = nil
  @State private var draft: JournalEntry?
  var body: some View {
    Button {
      let j = JournalEntry()
      j.prompt = prompt
      j.mood = s.db.all(DailyCheckIn.self).first { $0.day == Date().key }?.values.first ?? 0
      s.db.insert(j)
      draft = j
    } label: {
      if voice {
        Image(systemName: "mic.fill").font(.largeTitle).foregroundStyle(Color.paper).frame(
          width: 84, height: 84
        ).background(Color.pine, in: Circle()).shadow(
          color: Color.pine.opacity(0.25), radius: 9, y: 5)
      } else {
        Label(label, systemImage: "square.and.pencil").font(.headline).multilineTextAlignment(
          .leading)
      }
    }.accessibilityLabel(voice ? s.t("Record") : label).accessibilityIdentifier(
      voice ? "record" : "write"
    )
    .sheet(item: $draft, onDismiss: onFinish) { Composer(j: $0, voice: voice) }
  }
}
struct Composer: View {
  @Environment(Store.self) var s
  @Environment(\.dismiss) var dismiss
  @Environment(\.scenePhase) var phase
  @Bindable var j: JournalEntry
  var voice = false
  @State private var mic = Recorder()
  @State private var keep = true
  @State private var confirmAudioRemoval = false
  @State private var transcribing = false
  @State private var recordingLanguage = "en"
  @State private var transcriptionStatus = ""
  @State private var error = false
  @State private var original = ""
  @State private var saved = false
  @State private var originalTags = [String]()
  @State private var originalMood = 0
  @State private var guide: JournalGuide?
  @State private var promptStep = 0
  @State private var response = ""
  @State private var adviceVisible = false
  @State private var hidden = false
  private func saveEntry(removeAudio: Bool = false) {
    if original != j.bodyText && !j.draft { s.invalidate(j) }
    j.tags = j.tags.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    j.draft = false
    let removed = removeAudio && !empty ? j.audio : nil
    let removedFile = removed?.file
    if let removed {
      j.audio = nil
      s.db.delete(removed)
    }
    do {
      try s.db.save()
      saved = true
      if let removedFile {
        try FileManager.default.removeItem(at: s.folder.appending(path: removedFile))
      }
      dismiss()
    } catch { self.error = true }
  }
  private func guidance(_ guide: JournalGuide) -> some View {
    let prompt = guide.prompt(draft: response, step: promptStep)
    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top) {
        Text(s.t(prompt.question)).font(.headline).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button {
          hidden = true
        } label: {
          Image(systemName: "xmark.circle")
        }
        .accessibilityLabel(s.t("Write freely"))
      }
      if adviceVisible && !prompt.idea.isEmpty {
        Text(s.t(prompt.idea) + (prompt.personal.isEmpty ? "" : " · " + prompt.personal))
          .font(.subheadline)
      }
      if !prompt.idea.isEmpty {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 18) { guideButtons }
          VStack(alignment: .leading, spacing: 12) { guideButtons }
        }.font(.subheadline.weight(.medium))
      }
    }.tile(.mintWash)
  }
  @ViewBuilder private var guideButtons: some View {
    Button(s.t(adviceVisible ? "Hide idea" : "A small idea")) {
      if !adviceVisible {
        let text = String(j.bodyText.suffix(1200))
        if response != text {
          response = text
          promptStep = 0
        }
      }
      adviceVisible.toggle()
    }
    Button(s.t("Ask another question")) {
      let text = String(j.bodyText.suffix(1200))
      let previous = guide?.prompt(draft: response, step: promptStep).question
      promptStep = response == text ? promptStep + 1 : 0
      response = text
      if guide?.prompt(draft: text, step: promptStep).question == previous { promptStep += 1 }
      adviceVisible = false
    }.accessibilityIdentifier("followUp")
  }
  var empty: Bool { j.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  var body: some View {
    NavigationStack {
      Page {
        if !j.prompt.isEmpty { Text(j.prompt).font(.headline) }
        if let guide, !hidden { guidance(guide) }
        if mic.pending { ProgressView(s.t("Record")) }
        if mic.failed {
          Text(s.t("Recording unavailable. Check microphone access in Settings or write below."))
        }
        if mic.audio != nil {
          VStack(spacing: 18) {
            Wave(levels: mic.levels)
            Text(clock(mic.seconds)).font(.title.monospacedDigit())
            HStack {
              Button(s.t(mic.paused ? "Resume" : "Pause")) { mic.toggle() }
              Button(s.t("Finish recording")) {
                mic.stop(j)
                s.save()
              }.primaryAction()
            }
          }.frame(maxWidth: .infinity).tile(.mintWash)
            .task {
              while !Task.isCancelled {
                mic.sample()
                try? await Task.sleep(for: .milliseconds(125))
              }
            }
        } else if let clip = j.audio {
          Player(file: s.folder.appending(path: clip.file))
          TranscriptPanel(running: $transcribing, language: $recordingLanguage,
                          message: transcribing ? "" : transcriptionStatus)
          Toggle(
            s.t("Keep original audio"), isOn: Binding(get: { empty || keep }, set: { keep = $0 })
          ).disabled(empty)
        } else if !mic.pending {
          Button {
            Task { await mic.begin(s, j) }
          } label: {
            Label(s.t("Record"), systemImage: "mic.fill")
          }
        }
        TextField(s.t("Write your thoughts…"), text: $j.bodyText, axis: .vertical).lineLimit(6...)
          .tile().accessibilityIdentifier("body")
        TextField(
          s.t("Topics, separated by commas"),
          text: Binding(
            get: { j.tags.joined(separator: ",") },
            set: { j.tags = $0.components(separatedBy: ",") })
        ).tile()
        Picker(s.t("Mood"), selection: $j.mood) {
          Text("–").tag(0)
          ForEach(1...5, id: \.self) { Text("\($0)").tag($0) }
        }.pickerStyle(.segmented)
        if j.draft && !mic.pending && !transcribing {
          Remove(s.t("Discard draft")) {
            mic.stop(j)
            s.remove(j)
            dismiss()
          }
        }
      }.navigationTitle(s.t("Journal")).navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(s.t("Close")) { dismiss() }.disabled(mic.audio != nil)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(s.t("Save")) {
            if j.audio != nil && !keep && !empty {
              confirmAudioRemoval = true
            } else {
              saveEntry()
            }
          }.disabled(mic.audio != nil || mic.pending || transcribing || (empty && j.audio == nil))
            .accessibilityIdentifier("saveEntry")
        }
      }
    }.interactiveDismissDisabled(mic.audio != nil)
      .confirmationDialog(
        s.t("Save without the original recording?"), isPresented: $confirmAudioRemoval,
        titleVisibility: .visible
      ) {
        Button(s.t("Keep original audio")) {
          keep = true
          saveEntry()
        }
        Button(s.t("Delete recording and save text"), role: .destructive) {
          saveEntry(removeAudio: true)
        }
        Button(s.t("Cancel"), role: .cancel) {}
      }
      .alert(s.t("Could not save. Please retry."), isPresented: $error) { Button("OK") {} }
      .task(id: transcribing) {
        guard transcribing, let clip = j.audio else { return }
        transcriptionStatus = ""
        do {
          let result = try await s.transcription.transcribe(
            file: s.folder.appending(path: clip.file), language: recordingLanguage)
          try Task.checkCancellation()
          guard transcribing, j.audio?.id == clip.id else { return }
          j.bodyText = TranscriptMerge.append(result, to: j.bodyText)
          transcriptionStatus = "Review the transcript in your entry below."
          if j.draft { s.save() }
        } catch {
          guard !Task.isCancelled else { return }
          if case TranscriptionError.noSpeech = error {
            transcriptionStatus = "No speech detected. Check the recording and language."
          } else {
            transcriptionStatus = "Could not transcribe. Keep your recording and try again."
          }
        }
        transcribing = false
      }
      .task {
        recordingLanguage = s.settings.lang
        original = j.bodyText
        originalTags = j.tags
        originalMood = j.mood
        keep = !j.draft || s.settings.retain
        if j.draft && j.prompt.isEmpty {
          response = String(j.bodyText.suffix(1200))
          guide = s.journalGuide()
        }
        if voice { await mic.begin(s, j) }
      }
      .onChange(of: phase) { _, v in
        if v == .background {
          transcribing = false
          if mic.pending { mic.abandoned = true }
          mic.stop(j)
          s.save()
        }
      }
      .onDisappear {
        mic.abandoned = true
        mic.stop(j)
        if !saved && !j.draft {
          j.bodyText = original
          j.tags = originalTags
          j.mood = originalMood
        }
        if j.draft && j.audio == nil && empty && j.modelContext != nil { s.db.delete(j) }
        s.save()
      }
  }
}
func clock(_ seconds: Double) -> String {
  String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
}

/// Uses only local observations. No draft or profile text is sent to a service.
struct JournalGuide {
  var today: [Int] = []
  var yesterday: [Int] = []
  var todayNote = ""
  var yesterdayNote = ""
  var yesterdayMood: Int?
  var relaxation = ""
  var focusGoal = false
  var evening = false

  struct Prompt {
    let question: String
    let idea: String
    var personal = ""
  }

  private func demanding(_ scores: [Int]) -> Bool {
    scores.count >= 3 && (scores[0] <= 2 || scores[1] <= 2 || scores[2] >= 4)
  }

  func prompt(draft: String, step: Int) -> Prompt {
    let current = draft.lowercased()
    if needsSafetyResponse(current) {
      return Prompt(question: dangerText, idea: "")
    }
    let previous = yesterdayNote.lowercased()
    let context = (draft.isEmpty ? todayNote : draft).lowercased()
    let difficult = [
      "terrible", "awful", "rough day", "bad day", "hard day", "exhausted",
      "ужасн", "тяжёл", "тяжел", "вымотан", "кошмар",
    ]
    let rest =
      relaxation.split(whereSeparator: { ",;\n".contains($0) })
      .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    let recovery =
      rest.isEmpty
      ? "Try leaving ten minutes free before your next task. Notice how you feel afterward."
      : "One way you like to unwind"
    var options: [Prompt] = []
    if !current.isEmpty {
      if ["better", "relieved", "легче", "лучше"].contains(where: current.contains) {
        options.append(
          Prompt(
            question: "What changed just before things started to feel a little easier?",
            idea: "Write down one detail you might want to repeat next time."))
      }
      if difficult.contains(where: current.contains) {
        options.append(
          Prompt(
            question: "Which moment felt hardest, and what did you need then?",
            idea: recovery, personal: rest))
      }
    }
    if ["work", "meeting", "deadline", "работ", "встреч", "дедлайн"].contains(
      where: context.contains)
    {
      options.append(
        Prompt(
          question: "What part of work is still on your mind?",
          idea: "Write down one next step for tomorrow so you can leave it there for tonight."))
    }
    if demanding(yesterday) {
      let improved = today.count >= 3 && !demanding(today)
      options.append(
        Prompt(
          question: improved
            ? "Your check-in looks a little lighter today. What feels different from yesterday?"
            : "Yesterday’s check-in looked tough. How are you feeling today? Has anything eased?",
          idea: recovery, personal: rest))
    } else if difficult.contains(where: previous.contains) || (yesterdayMood ?? 3) <= 2 {
      options.append(
        Prompt(
          question:
            "Thinking back to yesterday, how are you today? Does anything feel a little easier?",
          idea: recovery, personal: rest))
    }
    if demanding(today) || difficult.contains(where: context.contains) {
      options.append(
        Prompt(
          question: "What would take a little pressure off the rest of today?",
          idea: recovery, personal: rest))
    } else if today.first ?? 0 >= 4 {
      options.append(
        Prompt(
          question: "You rated your mood highly today. What moment would you like to remember?",
          idea: "Write down one detail you might want to repeat next time."))
    }
    if focusGoal || ["focus", "distract", "фокус", "отвлек"].contains(where: context.contains) {
      options.append(
        Prompt(
          question: "When was it easiest to concentrate today? What was around you?",
          idea: "Try giving one task ten quiet minutes and see what helps you stay with it."))
    }
    if !rest.isEmpty {
      options.append(
        Prompt(
          question: "What kind of rest would feel good right now?",
          idea: recovery, personal: rest))
    }
    options.append(
      Prompt(
        question: evening
          ? "How was your day? What stayed with you?" : "How’s your day going so far?",
        idea: "Start with one moment. Describe what happened and how you felt."))
    options.append(
      Prompt(
        question: "What do you wish someone had asked you today?",
        idea: "Try answering in one sentence, in your own words."))
    return options[step % options.count]
  }
}

extension Store {
  func journalGuide(now: Date = Date()) -> JournalGuide {
    let start = now.midnight.adding(days: -1)
    let end = now.midnight.adding(days: 1)
    let checks =
      (try? db.fetch(
        FetchDescriptor<DailyCheckIn>(
          predicate: #Predicate { $0.created >= start && $0.created < end }))) ?? []
    let today = checks.first { $0.day == now.key }
    let yesterday = checks.first { $0.day == start.key }
    var request = FetchDescriptor<JournalEntry>(
      predicate: #Predicate { !$0.draft && $0.created >= start && $0.created <= now },
      sortBy: [SortDescriptor(\.created, order: .reverse)])
    request.fetchLimit = 12
    let entries = (try? db.fetch(request)) ?? []
    let previous = entries.filter { $0.created.key == start.key }
    let latest = entries.first { $0.created.key == now.key }
    return JournalGuide(
      today: today?.values ?? [], yesterday: yesterday?.values ?? [],
      todayNote: today?.contextNote ?? latest.map { String($0.bodyText.prefix(600)) } ?? "",
      yesterdayNote: ([yesterday?.contextNote ?? ""]
        + previous.map { String($0.bodyText.prefix(600)) }).joined(separator: " "),
      yesterdayMood: previous.first(where: { $0.mood > 0 })?.mood,
      relaxation: profile.relaxation, focusGoal: profile.goals.contains("Improve focus"),
      evening: now.hour >= 17)
  }
}
