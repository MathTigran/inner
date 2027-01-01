import SwiftUI
import SwiftData
import PhotosUI
import ImageIO

struct CaptureExtras {
  var goalMoment: GoalMoment?
  var tags = [String]()
  var custom = ""
  var onlyJournal = false
  var mood = 0
  var photo: Data?
  var difference: Difference?
  var allTags: [String] {
    guard let word = custom.cleaned, !tags.contains(word) else { return tags }
    return tags + [word]
  }
}

struct NoteDetails: View {
  @Environment(Store.self) private var s
  @Binding var extras: CaptureExtras
  @Binding var loading: Bool
  let showPrivacy: Bool
  let hasReturn: Bool
  @State private var picked: PhotosPickerItem?
  @State private var failed = false
  @State private var recent = [String]()

  static func jpeg(_ data: Data) async -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                   kCGImageSourceCreateThumbnailWithTransform: true,
                   kCGImageSourceThumbnailMaxPixelSize: 1280] as CFDictionary
    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
    return UIImage(cgImage: cg).jpegData(compressionQuality: 0.8)
  }
  var body: some View {
    let photoTitle = s.t("Add a photo")
    Section {
      DisclosureGroup {
        ForEach(recent, id: \.self) { tag in
          Button {
            if extras.tags.contains(tag) { extras.tags.removeAll { $0 == tag } }
            else { extras.tags.append(tag) }
          } label: {
            Label(tag, systemImage: extras.tags.contains(tag) ? "checkmark.circle.fill" : "circle")
              .frame(minHeight: 34)
          }.buttonStyle(.borderless)
        }
        TextField(s.t("Your own word"), text: $extras.custom).accessibilityIdentifier("customFeeling")
      } label: {
        Label(extras.allTags.isEmpty ? s.t("Feelings and topics") : extras.allTags.joined(separator: " · "),
              systemImage: "tag").lineLimit(2)
      }.accessibilityIdentifier("feelings")
      EntryMoodPicker(mood: $extras.mood)
      if let data = extras.photo, let image = UIImage(data: data) {
        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200)
        Button(s.t("Remove photo"), role: .destructive) { extras.photo = nil; picked = nil }
      } else if loading {
        ProgressView()
      } else {
        PhotosPicker(selection: $picked, matching: .images) {
          Label(photoTitle, systemImage: "photo")
        }
      }
      if showPrivacy {
        Toggle(s.t(hasReturn ? "Exclude from reviews" : "Only in my journal"), isOn: $extras.onlyJournal)
          .accessibilityIdentifier("journalOnly")
        if extras.onlyJournal {
          Text(s.t(hasReturn
            ? "Keep the return date. Leave this entry and its results out of insights and the weekly story."
            : "Skip reminders from past notes, insights and the weekly story for this entry."))
            .font(.footnote).foregroundStyle(.secondary)
        }
      }
      if failed { Text(s.t("Could not load this photo. Try a local image.")).font(.footnote) }
    }
    .onAppear {
      var request = FetchDescriptor<JournalEntry>(predicate: #Predicate { !$0.draft && ($0.excludeStats == nil || $0.excludeStats == false) },
                                                   sortBy: [SortDescriptor(\.created, order: .reverse)])
      request.fetchLimit = 40
      let past = (try? s.db.fetch(request)) ?? []
      var seen = Set<String>()
      let defaults = ["Calm","Worried","Tired","Excited","Frustrated","Grateful"].map { s.t($0) }
      let saved = past.flatMap(\.tags).filter { seen.insert($0).inserted }.prefix(5)
      recent = Array(saved) + defaults.filter { !saved.contains($0) }
    }
    .task(id: picked) {
      guard let picked else { return }
      loading = true
      failed = false
      defer { loading = false }
      if let data = try? await picked.loadTransferable(type: Data.self),
         let jpeg = await NoteDetails.jpeg(data), !Task.isCancelled {
        extras.photo = jpeg
      } else if !Task.isCancelled {
        failed = true
        self.picked = nil
      }
    }
  }
}

struct SituationButton: View {
  @Environment(Store.self) private var s
  @State private var show = false
  var body: some View {
    Button { show = true } label: {
      Label(s.t("Revisit a situation"), systemImage: "calendar.badge.clock")
        .frame(maxWidth: .infinity, minHeight: 44)
    }.accessibilityIdentifier("startSituation")
      .sheet(isPresented: $show) { PrivateVentSheet(asSituation: true) }
  }
}

struct SituationRating: View {
  @Environment(Store.self) private var s
  let parent: JournalEntry
  @Binding var choice: Difference?
  var body: some View {
    Section {
      Text(parent.decisionName).font(.headline)
      if let expectation = parent.expectation {
        Text(expectation).foregroundStyle(.secondary)
        ForEach(Difference.allCases, id: \.self) { value in
          Button {
            choice = value == choice ? nil : value
          } label: {
            Label(s.t(value.label), systemImage: value == choice ? "checkmark.circle.fill" : "circle")
              .frame(minHeight: 34)
          }.accessibilityIdentifier("outcome-" + value.rawValue)
        }
      }
    } header: {
      Text(s.t(parent.expectation == nil ? "How did it go?" : "Compared with my expectation"))
    }
  }
}

// A situation is resolved once. A repeated action continues to collect attempts.
extension JournalEntry {
  func linkResult(to root: JournalEntry, benefit: Benefit?, difference: Difference?) -> Bool {
    followUpTo = root.id
    excludeStats = root.excludeStats
    if root.situation == true {
      let rating = root.expectation == nil ? nil : difference?.rawValue
      comparison = rating
      root.comparison = rating
      root.completedOn = created
      root.revisit = nil
      root.notifyOnReturn = false
      return true
    }
    effect = (benefit ?? .unsure).rawValue
    return root.consumeReturn(at: created)
  }
}

struct FirstCheck: View {
  @Environment(Store.self) private var s
  @Query private var checks: [DailyCheckIn]
  @State private var show = false
  var body: some View {
    Button { show = true } label: {
      Label(s.t("Daily check-in"), systemImage: "face.smiling").frame(minHeight: 44)
    }.accessibilityIdentifier("quickCheck")
      .sheet(isPresented: $show) { CheckForm(existing: checks.first { $0.day == Date().key }) }
  }
}

struct LookBack: View {
  @Environment(Store.self) private var s
  @Query private var notes: [JournalEntry]
  @State private var hidden = false
  init(now: Date = .now) {
    let start = now.midnight.adding(days: -7)
    _notes = Query(filter: #Predicate<JournalEntry> { !$0.draft && $0.created >= start })
  }
  var body: some View {
    if !hidden, let entry = JournalEntry.recentForReview(in: notes, now: .now) {
      HStack {
        NavigationLink { EntryDetail(j: entry, showChanges: true) } label: {
          VStack(alignment: .leading, spacing: 5) {
            Text(s.date(entry.created)).font(.caption)
            Text(s.t("What has changed since that day?")).font(.headline).multilineTextAlignment(.leading)
          }
        }.accessibilityIdentifier("lookBack")
        Spacer()
        Button { hidden = true } label: {
          Image(systemName: "xmark").frame(width: 44, height: 44)
        }.accessibilityLabel(s.t("Close"))
      }.tile(.lilac)
    }
  }
}
