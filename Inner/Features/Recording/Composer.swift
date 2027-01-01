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
        guard recorder.prepareToRecord() else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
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
  var followUpTo: UUID? = nil
  var onFinish: (() -> Void)? = nil
  @State private var draft: JournalEntry?
  var body: some View {
    Button {
      let j = JournalEntry()
      j.prompt = prompt
      j.followUpTo = followUpTo
      if let parent = followUpTo {
        let request = FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == parent })
        j.excludeStats = (try? s.db.fetch(request).first)?.isPrivateOnly ?? true
      }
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
      s.lastJournalSave = j.id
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
        if j.draft, let goal = s.profile.pin, j.goalID == nil || j.goalID == goal.id {
          GoalPicker(goal: goal, moment: Binding(get: { j.goalMoment }, set: { j.attach($0, to: goal) })).tile(.mintWash)
        }
        if !j.prompt.isEmpty { Text(j.prompt).font(.headline) }
        if let guide, !hidden { guidance(guide) }
        if j.hasPhoto == true, let image = UIImage(contentsOfFile: s.folder.appending(path: j.id.uuidString + ".jpg").path) {
          Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200)
        }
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
        EntryMoodPicker(mood: $j.mood)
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
          }.disabled(mic.audio != nil || mic.pending || transcribing || (empty && j.audio == nil && j.hasPhoto != true && j.tags.allSatisfy { $0.cleaned == nil }))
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
          if case TranscriptionError.unavailable = error {
            transcriptionStatus = "The offline speech model is unavailable. You can still save the recording."
          } else if case TranscriptionError.invalidAudio = error {
            transcriptionStatus = "Cannot read this recording. Check playback or type your note."
          } else if case TranscriptionError.noSpeech = error {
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
        if j.draft && j.prompt.isEmpty && !j.isPrivateOnly {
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
        if j.draft && j.audio == nil && j.hasPhoto != true && j.tags.isEmpty && empty && j.modelContext != nil { s.db.delete(j) }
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
    let entries = ((try? db.fetch(request)) ?? []).filter { !$0.isPrivateOnly }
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

// Separate from the public Vent community. Opening this sheet never inserts a draft.
struct PrivateVentButton: View {
  static let icon = "lock.fill"
  @Environment(Store.self) private var s
  @State private var open = false

  var prominent = false
  var onClose: () -> Void = {}

  private var button: some View {
    Button { open = true } label: {
      Label(s.t("Private note"),
            systemImage: PrivateVentButton.icon)
        .frame(maxWidth: .infinity, minHeight: 44)
    }
  }

  var body: some View {
    Group {
      if prominent { button.primaryAction() } else { button }
    }
    .accessibilityIdentifier("privateVent")
    .onAppear { PrivateVentFiles.cleanUpOnce() }
    .sheet(isPresented: $open, onDismiss: onClose) { PrivateVentSheet() }
  }
}

enum PrivateVentFiles {
  static let directory = URL.temporaryDirectory.appending(path: "InnerPrivateVent", directoryHint: .isDirectory)

  // A force quit may interrupt normal cleanup. Sweep once before any sheet opens.
  private static let sweep: Void = { _ = try? FileManager.default.removeItem(at: directory) }()
  static func cleanUpOnce() { _ = sweep }
}

// These questions are fixed. The tag picker reuses eligible labels. These prompts never analyze a draft.
enum VentIntent: String, CaseIterable {
  case listen = "Just let it out"
  case words = "Find the words"
  case perspective = "Get some perspective"
  case next = "Choose one next step"

  var question: String? {
    switch self {
    case .listen: return nil
    case .words: return "If someone could hear you right now, what would you want them to understand?"
    case .perspective: return "Imagine a friend told you this story. What would you notice first?"
    case .next: return "What is one small thing you could do now? What can wait?"
    }
  }
}

// Lives only on the current Store, never in SwiftData. The protected audio file
// is handed back to the editor after device authentication.
struct InterruptedCapture: Identifiable {
  let id = UUID()
  let parent: JournalEntry?
  let direct, decision, situation: Bool
  let extras: CaptureExtras
  let text, expected, idea, source: String
  let scheduled: Bool
  let when: Date
  let notify: Bool
  let selected: Benefit?
  let intent: VentIntent
  let audioURL: URL?
  let language: String
  let keepAudio: Bool
}

struct PrivateVentSheet: View {
  let parent: JournalEntry?
  let direct, situation: Bool
  @State private var extras = CaptureExtras()
  @State private var loadingPhoto = false
  @State private var decision: Bool
  @State private var expected = ""
  @State private var idea = ""
  @State private var source = ""
  @State private var scheduled = false
  @State private var when = Date().adding(days: 7)
  @State private var notify = false
  @State private var selected: Benefit?

  private let restoring: InterruptedCapture?
  @State private var discarded = false
  init(parent: JournalEntry? = nil, asDecision: Bool = false, asSituation: Bool = false, forGoal: Bool = false, restoring: InterruptedCapture? = nil) {
    self.restoring = restoring
    self.parent = parent
    direct = asDecision
    situation = restoring?.situation ?? asSituation
    if forGoal { _extras = State(initialValue: CaptureExtras(goalMoment: .thought)) }
    if asSituation {
      _scheduled = State(initialValue: true)
      _when = State(initialValue: Date().adding(days: 1))
    }
    _decision = State(initialValue: restoring?.decision ?? asDecision)
    if let draft = restoring {
      _extras = State(initialValue: draft.extras)
      _text = State(initialValue: draft.text)
      _expected = State(initialValue: draft.expected)
      _idea = State(initialValue: draft.idea)
      _source = State(initialValue: draft.source)
      _scheduled = State(initialValue: draft.scheduled)
      _when = State(initialValue: draft.when)
      _notify = State(initialValue: draft.notify)
      _selected = State(initialValue: draft.selected)
      _intent = State(initialValue: draft.intent)
      _audioURL = State(initialValue: draft.audioURL)
    }
  }
  private var hasDetails: Bool {
    expected.cleaned != nil || idea.cleaned != nil || source.cleaned != nil || selected != nil || extras.difference != nil
  }
  private var canSave: Bool {
    if situation { return hasText || audioURL != nil }
    if parent?.situation == true { return hasText || audioURL != nil || extras.difference != nil }
    if parent != nil { return !empty || selected != nil }
    if decision { return hasText || audioURL != nil || idea.cleaned != nil }
    return !empty
  }

  @State private var intent: VentIntent = .listen
  @Environment(Store.self) private var s
  @Environment(\.scenePhase) private var phase
  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  @State private var audioURL: URL?
  @State private var mic: AVAudioRecorder?
  @State private var elapsed = 0.0
  @State private var requesting = false
  @State private var saved = false
  @State private var confirmDiscard = false
  @State private var confirmAudio = false
  @State private var error = ""

  @State private var transcribing = false
  @State private var language = "en"
  @State private var transcriptionStatus = ""
  @State private var keepAudio = true
  @State private var confirmTextOnly = false
  @State private var draftPending = false
  private enum Field { case text, action, expectation, origin }
  @FocusState private var field: Field?

  private var ru: Bool { s.settings.lang == "ru" }
  private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  private var empty: Bool { !hasText && audioURL == nil && extras.photo == nil && extras.allTags.isEmpty && extras.mood == 0 }
  private var busy: Bool { requesting || mic != nil || transcribing || loadingPhoto }

  var body: some View {
    NavigationStack {
      ScrollViewReader { reader in
      Form {
        if let parent, parent.situation == true {
          SituationRating(parent: parent, choice: $extras.difference)
        } else if let parent {
          Section {
            Text(parent.decisionName).font(.headline).accessibilityIdentifier("ratingSubject")
            BenefitButtons(selected: $selected)
          } header: {
            Text(s.t("How did it go?"))
          } footer: {
            Text(s.t("A rating is enough. Add a note if you like."))
          }
        }
        if parent == nil, let goal = s.profile.pin {
          Section { GoalPicker(goal: goal, moment: $extras.goalMoment) }
        }
        Section {
          TextField(s.t(parent != nil ? "What happened" : situation ? "What is coming up?" : direct ? "What I’ll try…" : "Write your thoughts…"), text: $text, axis: .vertical)
            .lineLimit(4...12).focused($field, equals: .text).autocorrectionDisabled()
            .accessibilityIdentifier("privateVentText")
          recordingControls
        } footer: {
          Text(s.t("Private on this iPhone. Save before quitting the app."))
        }
        if situation {
          Section {
            TextField(s.t("What do you expect? (optional)"), text: $expected, axis: .vertical)
              .focused($field, equals: .expectation).id(Field.expectation)
              .accessibilityIdentifier("expectation")
            ReviewDateFields(scheduled: $scheduled, when: $when, notify: $notify)
          }
        } else if parent == nil {
          Section {
            if !direct {
              Toggle(s.t("I want to try this"), isOn: $decision).accessibilityIdentifier("makeDecision")
            }
            if decision {
              if !direct {
                TextField(s.t("What I'll try"), text: $idea, axis: .vertical)
                  .focused($field, equals: .action).id(Field.action).accessibilityIdentifier("actionText")
                if hasText {
                  Text(s.t("Leave the action blank to use your note.")).font(.footnote).foregroundStyle(.secondary)
                }
              }
              TextField(s.t("My expectation"), text: $expected, axis: .vertical)
                .focused($field, equals: .expectation).id(Field.expectation)
                .accessibilityIdentifier("expectation")
              TextField(s.t("Source (optional)"), text: $source)
                .focused($field, equals: .origin).id(Field.origin)
              ReviewDateFields(scheduled: $scheduled, when: $when, notify: $notify)
            }
          }
        }
        if let parent {
          if parent.situation != true, let value = parent.expectation { Section(s.t("My expectation")) { Text(value) } }
        } else if !decision && !situation {
        Section {
          Picker(s.t("What would help?"), selection: $intent) {
            ForEach(VentIntent.allCases, id: \.self) { choice in
              Text(s.t(choice.rawValue)).tag(choice)
            }
          }.pickerStyle(.menu).accessibilityIdentifier("ventIntent")
          if let question = intent.question {
            Text(s.t(question)).font(.body.weight(.medium))
              .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("ventQuestion")
          }
        }
        }
        NoteDetails(extras: $extras, loading: $loadingPhoto, showPrivacy: parent == nil, hasReturn: decision || situation)
        if s.demo {
          Text(ru ? "В демоверсии дневник временный." : "The demo journal is temporary.").font(.footnote)
        }
      }
      .scrollDismissesKeyboard(.interactively)
      .task(id: field) {
        guard let field, field != .text else { return }
        try? await Task.sleep(for: .milliseconds(320))
        if !Task.isCancelled { reader.scrollTo(field, anchor: .center) }
      }
      }
      .scrollContentBackground(.hidden).background(Color.paper)
      .navigationTitle(parent != nil ? s.t("Add a result") : situation ? s.t("Revisit a situation") : decision ? s.t("Try an idea") : (ru ? "Только для себя" : "Vent in private"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(s.t("Close")) {
            requesting = false
            transcribing = false
            stop()
            if empty && !hasDetails { dismiss() } else { confirmDiscard = true }
          }.confirmationDialog(ru ? "Удалить временную заметку?" : "Delete this temporary note?",
                               isPresented: $confirmDiscard, titleVisibility: .visible) {
            if !situation && !decision && parent == nil && canSave && !hasDetails {
              Button(s.t("Save draft")) {
                if audioURL != nil && hasText && !keepAudio {
                  draftPending = true
                  confirmTextOnly = true
                } else { save(asDraft: true) }
              }.accessibilityIdentifier("keepDraft")
            }
            Button(s.t("Delete"), role: .destructive) { discard(close: true) }
            Button(s.t("Cancel"), role: .cancel) {}
          }
        }
        if field != nil {
          ToolbarItem(placement: .confirmationAction) {
            Button { field = nil } label: { Image(systemName: "keyboard.chevron.compact.down") }
              .accessibilityLabel(s.t("Hide keyboard"))
          }
        }
      }
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 8) {
          if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.red) }
          Button {
            draftPending = false
            if audioURL != nil && hasText && !keepAudio { confirmTextOnly = true }
            else { save() }
          } label: {
            Text(s.t(parent != nil ? "Save result" : situation ? "Save situation" : decision ? "Save experiment" : "Save to journal")).frame(maxWidth: .infinity)
          }.primaryAction().disabled(!canSave || busy || saved).accessibilityIdentifier("savePrivateVent")
            .confirmationDialog(s.t("Save without the original recording?"), isPresented: $confirmTextOnly,
                                titleVisibility: .visible) {
              Button(s.t("Keep original audio")) { save(asDraft: draftPending) }
              Button(s.t("Delete recording and save text"), role: .destructive) { save(includeAudio: false, asDraft: draftPending) }
              Button(s.t("Cancel"), role: .cancel) {}
            }
        }.padding(.horizontal).padding(.vertical, 10).background(Color.paper)
      }
    }
    .interactiveDismissDisabled(!empty || busy || hasDetails)
    .privacySensitive()
    .overlay { if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() } }
    .onAppear {
      PrivateVentFiles.cleanUpOnce()
      language = restoring?.language ?? s.settings.lang
      keepAudio = restoring?.keepAudio ?? s.settings.retain
    }
    .task(id: requesting) { if requesting { await start() } }
    .task(id: transcribing) { if transcribing { await transcribe() } }
    .onChange(of: phase) { _, value in
      if value == .background { requesting = false; transcribing = false; stop() }
    }
    .onDisappear {
      requesting = false
      transcribing = false
      stop()
      if s.locking && !saved && !discarded && (!empty || hasDetails) {
        s.interruptedCapture = InterruptedCapture(parent: parent, direct: direct, decision: decision, situation: situation, extras: extras,
          text: text, expected: expected, idea: idea, source: source, scheduled: scheduled,
          when: when, notify: notify, selected: selected, intent: intent, audioURL: audioURL,
          language: language, keepAudio: keepAudio)
      } else { try? removeAudio() }
    }
  }

  @ViewBuilder private var recordingControls: some View {
    if requesting {
      ProgressView(s.t("Record"))
    } else if let mic {
      Button(action: stop) {
        Label(s.t("Finish recording") + " · " + clock(elapsed), systemImage: "stop.circle")
          .monospacedDigit()
      }.task {
        while !Task.isCancelled && mic.isRecording {
          elapsed = mic.currentTime
          try? await Task.sleep(for: .milliseconds(250))
        }
        if !Task.isCancelled && self.mic === mic { stop() }
      }
    } else if let audioURL {
      Player(file: audioURL)
      TranscriptPanel(running: $transcribing, language: $language,
                      message: transcribing ? "" : transcriptionStatus)
      if hasText {
        Toggle(s.t("Keep original audio"), isOn: $keepAudio)
      }
      Button(ru ? "Удалить аудио" : "Remove audio", role: .destructive) { confirmAudio = true }
        .disabled(transcribing)
        .confirmationDialog(ru ? "Удалить аудио?" : "Remove audio?", isPresented: $confirmAudio,
                            titleVisibility: .visible) {
          Button(s.t("Delete"), role: .destructive) { discard(close: false) }
        }
    } else {
      Button {
        field = nil
        error = ""
        transcriptionStatus = ""
        requesting = true
      } label: {
        Label(ru ? "Записать голос · до 5 минут" : "Record voice · up to 5 minutes", systemImage: "mic.fill")
      }.accessibilityIdentifier("privateRecord")
    }
  }

  @MainActor private func transcribe() async {
    guard let file = audioURL else { transcribing = false; return }
    transcriptionStatus = ""
    do {
      let result = try await s.transcription.transcribe(file: file, language: language)
      try Task.checkCancellation()
      guard transcribing, audioURL == file else { return }
      text = TranscriptMerge.append(result, to: text)
      transcriptionStatus = "Review the transcript before saving."
    } catch {
      guard !Task.isCancelled else { return }
      if case TranscriptionError.unavailable = error {
        transcriptionStatus = "The offline speech model is unavailable. You can still save the recording."
      } else if case TranscriptionError.noSpeech = error {
        transcriptionStatus = "No speech detected. Check the recording and language."
      } else {
        transcriptionStatus = "Could not transcribe. Keep your recording and try again."
      }
    }
    transcribing = false
  }

  // Recorder.begin requires an inserted JournalEntry and saves it immediately.
  // Keep this recording outside the journal until the user explicitly opts in.
  @MainActor private func start() async {
    defer { requesting = false }
    let allowed = await AVAudioApplication.requestRecordPermission()
    guard !Task.isCancelled, requesting, phase != .background else { return }
    guard allowed else {
      error = ru ? "Разрешите доступ к микрофону в настройках или введите текст."
        : "Allow microphone access in Settings or type instead."
      return
    }
    let url = PrivateVentFiles.directory.appending(path: UUID().uuidString + ".m4a")
    let session = AVAudioSession.sharedInstance()
    do {
      try FileManager.default.createDirectory(at: PrivateVentFiles.directory,
        withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
      try session.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
      try session.setActive(true)
      let recorder = try AVAudioRecorder(url: url, settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22050,
        AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48000,
      ])
      guard recorder.prepareToRecord() else { throw CocoaError(.fileWriteUnknown) }
      try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
      guard recorder.record(forDuration: 300) else { throw CocoaError(.fileWriteUnknown) }
      error = ""
      elapsed = 0
      audioURL = url
      mic = recorder
    } catch {
      try? FileManager.default.removeItem(at: url)
      try? session.setActive(false)
      self.error = s.t("Recording unavailable.")
    }
  }

  private func stop() {
    guard let mic else { return }
    mic.stop()
    self.mic = nil
    try? AVAudioSession.sharedInstance().setActive(false)
  }

  private func removeAudio() throws {
    guard let audioURL else { return }
    do { try FileManager.default.removeItem(at: audioURL) }
    catch let failure as CocoaError where failure.code == .fileNoSuchFile { /* Already purged. */ }
    self.audioURL = nil
  }

  private func discard(close: Bool) {
    stop()
    do {
      try removeAudio()
      error = ""
      if close { discarded = true; text = ""; dismiss() }
    } catch {
      self.error = ru ? "Не удалось удалить аудио. Повторите попытку." : "Could not delete audio. Try again."
    }
  }

  private func save(includeAudio: Bool = true, asDraft: Bool = false) {
    guard !saved, !busy, canSave, includeAudio || hasText else { return }
    let context = s.db
    var copy: URL?
    var imageCopy: URL?
    do {
      var consumedReturn = false
      let entry = JournalEntry()
      entry.bodyText = text
      entry.tags = extras.allTags
      entry.mood = extras.mood
      if parent == nil { entry.attach(extras.goalMoment, to: s.profile.pin) }
      entry.draft = asDraft
      if parent == nil { entry.excludeStats = extras.onlyJournal }
      if let parent {
        guard parent.isDecision, parent.completedOn == nil, parent.pausedOn == nil, parent.modelContext != nil else {
          throw CocoaError(.validationMissingMandatoryProperty)
        }
        consumedReturn = entry.linkResult(to: parent, benefit: selected, difference: extras.difference)
        try s.reviewSources([parent.id])
      } else if decision || situation {
        if situation { entry.situation = true }
        entry.actionText = idea.cleaned ?? text.cleaned ?? s.t("Voice note")
        entry.expectation = expected.cleaned
        entry.originLabel = source.cleaned
        entry.setReturn(scheduled ? when : nil, notify: notify && !s.demo)
        if !hasText { entry.bodyText = entry.actionText ?? "" }
      }
      if includeAudio, let audioURL {
        let clip = JournalAudio()
        clip.duration = try AVAudioPlayer(contentsOf: audioURL).duration
        guard clip.duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        clip.file = clip.id.uuidString + ".m4a"
        let target = s.folder.appending(path: clip.file)
        try FileManager.default.copyItem(at: audioURL, to: target)
        copy = target
        entry.audio = clip
      }
      if let data = extras.photo {
        let target = s.folder.appending(path: entry.id.uuidString + ".jpg")
        try data.write(to: target, options: [.atomic, .completeFileProtection])
        imageCopy = target
        entry.hasPhoto = true
      }
      context.insert(entry)
      try context.save()
      s.lastJournalSave = entry.id
      saved = true
      if consumedReturn, let parent, !s.demo { DecisionNotification.cancel(parent.id) }
      if entry.notifyOnReturn == true { Task { await s.syncReminder(entry) } }
      try? removeAudio()
      text = ""
      dismiss()
    } catch {
      context.rollback()
      if let copy { try? FileManager.default.removeItem(at: copy) }
      if let imageCopy { try? FileManager.default.removeItem(at: imageCopy) }
      self.error = s.t("Could not save. Please retry.")
    }
  }
}
