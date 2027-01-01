import SwiftData
import SwiftUI

extension Store {
  func invalidate(_ j: JournalEntry) {
    if let r = j.reflection {
      j.reflection = nil
      db.delete(r)
    }
    for m in db.all(PersonalMemory.self) where m.sources.contains(j.id) {
      m.sources.removeAll { $0 == j.id }
      m.updated = Date()
      m.confirmed = false
      if m.sources.isEmpty { db.delete(m) }
    }
    for r in db.all(WeeklyReport.self) where r.sources.contains(j.id) { db.delete(r) }
    for e in db.all(PodcastEpisode.self) where e.sources.contains(j.id) { db.delete(e) }
  }
  func remove(_ j: JournalEntry) {
    let file = j.audio?.file
    let photo = j.hasPhoto == true ? j.id.uuidString + ".jpg" : nil
    let ratingOnly = j.isDecision
    invalidate(j)
    for note in db.all(JournalEntry.self) {
      if note.pastID == j.id { note.pastID = nil }
      if note.rejectedPast?.contains(j.id) == true { note.rejectedPast?.removeAll { $0 == j.id } }
    }
    // Keep independently authored follow-ups when removing the original.
    for child in db.all(JournalEntry.self) where child.followUpTo == j.id {
      if ratingOnly && (child.benefit != nil || child.difference != nil) && child.bodyText.cleaned == nil && child.audio == nil && child.hasPhoto != true && child.tags.isEmpty {
        invalidate(child)
        db.delete(child)
      } else {
        child.clearDecisionLink()
      }
    }
    let identifier = j.id
    if let parent = j.followUpTo, let root = db.all(JournalEntry.self).first(where: { $0.id == parent }),
       root.situation == true {
      root.comparison = nil
      root.completedOn = nil
    }
    if let parent = j.followUpTo, j.effect != nil {
      let notes = db.all(JournalEntry.self)
      if let root = notes.first(where: { $0.id == parent }),
         !notes.contains(where: { $0.id != j.id && $0.followUpTo == parent && $0.benefit != nil && $0.benefit != .skipped && !$0.draft }) {
        root.comparison = nil
      }
    }
    db.delete(j)
    do {
      try db.save()
      lastJournalSave = nil
      if !demo { DecisionNotification.cancel(identifier) }
      if let photo { try FileManager.default.removeItem(at: folder.appending(path: photo)) }
      if let file { try FileManager.default.removeItem(at: folder.appending(path: file)) }
    } catch { db.rollback(); message = t("Could not save. Please retry.") }
  }
}
extension Store {
  func moodName(_ value: Int) -> String {
    let labels = ["Not rated", "Very low", "Low", "Neutral", "Good", "Very good"]
    return t(labels.indices.contains(value) ? labels[value] : labels[0])
  }
}

struct EntryMoodPicker: View {
  @Environment(Store.self) private var store
  @Binding var mood: Int
  var body: some View {
    Picker(store.t("Mood"), selection: $mood) {
      ForEach(0...5, id: \.self) { score in Text(store.moodName(score)).tag(score) }
    }.pickerStyle(.menu).accessibilityIdentifier("entryMood")
  }
}

struct Journal: View {
  @Environment(Store.self) var s
  @Query(sort: \JournalEntry.created, order: .reverse) var entries: [JournalEntry]
  @State private var search = ""
  @State private var date = Date()
  @State private var filter = false
  @State private var mood: Int?
  @State private var showFilters = false
  @State private var tag = ""
  @State private var stars = false
  @State private var editingDraft: JournalEntry?
  var filtered: [JournalEntry] {
    entries.filter { j in
      (!filter || j.created.key == date.key) && (mood == nil || mood == j.mood)
        && (tag.isEmpty || j.tags.contains(tag)) && (!stars || j.favorite)
        && (search.isEmpty
          || ([j.bodyText, j.goalTitle ?? "", j.prompt, j.actionText ?? "", j.expectation ?? ""] + j.tags).joined(separator: " ")
            .localizedCaseInsensitiveContains(search))
    }
  }
  var body: some View {
    Page {
      GoalPin()
      HStack {
        ComposeButton(voice: true, label: "").scaleEffect(0.82)
        ComposeButton(voice: false, label: s.t("New entry"))
        Spacer()
        Button { showFilters = true } label: {
          Image(systemName: hasFilters ? "line.3.horizontal.decrease.circle.fill" : "slider.horizontal.3")
            .font(.title2).frame(width: 44, height: 44)
        }.accessibilityLabel(s.t("Filters")).accessibilityIdentifier("journalFilters")
      }
      if hasFilters {
        Text([stars ? s.t("Favorites") : nil, filter ? s.date(date) : nil,
              mood.map { s.t("Mood") + " · " + s.moodName($0) },
              tag.isEmpty ? nil : s.t("Feelings and topics") + " · " + tag]
          .compactMap { $0 }.joined(separator: "  ·  "))
          .font(.subheadline).foregroundStyle(Color.pine).accessibilityIdentifier("activeFilters")
      }
      if filter { DayLink(day: date) }
      let list = filtered
      if !search.isEmpty || hasFilters {
        Button(s.t("Clear filters")) { resetFilters() }
      }
      if list.isEmpty {
        ContentUnavailableView(
          s.t(hasFilters || !search.isEmpty ? "No matching entries" : "No entries here yet"), systemImage: "book.closed",
          description: Text(s.t(hasFilters || !search.isEmpty ? "Change the filters or clear the search." : "Write a few lines or record a moment.")))
      }
      ForEach(list) { j in
        if j.draft {
          Button { editingDraft = j } label: { preview(j) }.buttonStyle(.plain)
        } else {
          NavigationLink { EntryDetail(j: j) } label: { preview(j) }.buttonStyle(.plain)
        }
        Divider()
      }
    }.navigationTitle(s.t("Journal")).searchable(text: $search)
      .onChange(of: s.lastJournalSave) { _, id in if id != nil { resetFilters() } }
      .sheet(isPresented: $showFilters) { filterSheet }
      .sheet(item: $editingDraft) { Composer(j: $0) }
  }

  private var hasFilters: Bool { stars || filter || mood != nil || !tag.isEmpty }

  private var filterSheet: some View {
    let topics = Set(entries.flatMap(\.tags)).filter { $0.cleaned != nil }.sorted()
    return NavigationStack {
      Form {
        Section {
          Toggle(s.t("Favorites only"), isOn: $stars)
          Toggle(s.t("Choose a day"), isOn: $filter)
          if filter {
            DatePicker(s.t("Date"), selection: $date, displayedComponents: .date)
              .datePickerStyle(.graphical)
          }
        }
        Section(s.t("Mood")) {
          Picker(s.t("Mood"), selection: $mood) {
            Text(s.t("Any mood")).tag(nil as Int?)
            ForEach([5,4,3,2,1,0], id: \.self) { score in
              Text(s.moodName(score)).tag(Optional(score))
            }
          }.pickerStyle(.inline).labelsHidden()
        }
        Section {
          if topics.isEmpty {
            Text(s.t("Mark a feeling or topic when you save a note.")).foregroundStyle(.secondary)
          } else {
            Picker(s.t("Feelings and topics"), selection: $tag) {
              Text(s.t("All feelings and topics")).tag("")
              ForEach(topics, id: \.self) { Text(verbatim: $0).tag($0) }
            }.pickerStyle(.inline).labelsHidden()
          }
        } header: {
          Text(s.t("Feelings and topics"))
        } footer: {
          Text(s.t("Only entries with the selected mood are shown. Feelings and topics are tags you added."))
        }
      }.navigationTitle(s.t("Filters")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(s.t("Reset")) { resetFilters() }.disabled(!hasFilters && search.isEmpty)
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(s.t("Done")) { showFilters = false }.accessibilityIdentifier("filtersDone")
          }
        }
    }
  }

  private func resetFilters() {
    stars = false
    filter = false
    mood = nil
    tag = ""
    search = ""
  }

  private func preview(_ j: JournalEntry) -> some View {
    let metadata = ([j.mood > 0 ? s.t("Mood") + " · " + s.moodName(j.mood) : ""] + j.tags)
      .filter { !$0.isEmpty }.joined(separator: " · ")
    return VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 8) {
        Text(j.created, format: .dateTime.day().month().year().hour().minute())
        Spacer(minLength: 0)
        if j.goalID != nil { Image(systemName: "target").accessibilityLabel(s.t("My goal")) }
        if j.isDecision { Image(systemName: "leaf") }
        if j.followUpTo != nil { Image(systemName: "arrow.turn.down.right") }
        if j.favorite { Image(systemName: "star.fill") }
        if j.audio != nil { Image(systemName: "waveform") }
        if j.hasPhoto == true { Image(systemName: "photo") }
        Image(systemName: "chevron.right").accessibilityHidden(true)
      }.font(.caption.bold()).foregroundStyle(Color.pine)
      if j.draft {
        Label(s.t("Draft"), systemImage: "doc.badge.clock").font(.caption.bold())
      } else if s.lastJournalSave == j.id {
        Label(s.t("Saved in Journal"), systemImage: "checkmark.circle.fill")
          .font(.subheadline.weight(.semibold)).foregroundStyle(Color.pine)
      }
      if !j.prompt.isEmpty { Text(j.prompt).font(.headline).lineLimit(2) }
      if j.bodyText.cleaned != nil || j.audio != nil || j.hasPhoto == true || j.benefit != nil || j.difference != nil {
        Text(j.shortPreview(s)).font(.body).foregroundStyle(Color.ink).lineSpacing(3).lineLimit(3)
      }
      if !metadata.isEmpty { Text(metadata).font(.subheadline).foregroundStyle(Color.pine) }
    }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
  }
}
struct EntryDetail: View {
  @Environment(Store.self) var s
  @Environment(\.dismiss) var dismiss
  @Bindable var j: JournalEntry
  @State private var edit = false
  @State private var showChanges: Bool

  init(j: JournalEntry, showChanges: Bool = false) {
    self._j = Bindable(wrappedValue: j)
    _showChanges = State(initialValue: showChanges)
  }

  var body: some View {
    Page {
      HStack {
        Text(j.created, style: .date).font(.title2.bold())
        Spacer()
        if !j.draft && !j.isPrivateOnly { JoyButton(entry: j) }
      }
      if !j.draft && !j.isDecision && j.followUpTo == nil && j.created < Date().midnight {
        let russian = s.settings.lang == "ru"
        let thenAndNow = russian
          ? "Как вы себя чувствуете сейчас по сравнению с тем днём?"
          : "How do you feel now compared with that day?"
        let support = russian ? "Что вам помогло с тех пор?" : "What has helped you since then?"
        DisclosureGroup(russian ? "Что изменилось?" : "What’s changed?", isExpanded: $showChanges) {
          VStack(alignment: .leading, spacing: 12) {
            Text(thenAndNow)
            Text(support)
            ComposeButton(
              prompt: thenAndNow + "\n" + support, voice: false,
              label: s.t("Add a follow-up"), followUpTo: j.id)
          }.padding(.top, 8)
        }
      }
      if j.draft {
        Button(s.t("Resume a private draft")) { edit = true }.primaryAction()
      }
      if j.isDecision { DecisionDetail(root: j) }
      if j.hasPhoto == true, let photo = UIImage(contentsOfFile: s.folder.appending(path: j.id.uuidString + ".jpg").path) {
        Image(uiImage: photo).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 18))
          .accessibilityLabel(s.t("Photo"))
      }
      if !j.tags.isEmpty { Text(j.tags.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.pine) }
      if j.followUpTo != nil, let difference = j.difference { Text(s.t(difference.label)).font(.headline) }
      if j.benefit != nil { EditBenefit(entry: j) }
      if !j.prompt.isEmpty { Text(j.prompt).font(.headline) }
      if !j.bodyText.isEmpty && j.actionText != j.bodyText {
        Text(j.bodyText).font(.title3).lineSpacing(6).textSelection(.enabled)
      }
      if !j.isDecision && !j.draft && j.followUpTo == nil { DecisionDetail(root: j) }
      RecallButton(note: j, home: false)
      if let clip = j.audio { Player(file: s.folder.appending(path: clip.file)) }
      if !j.draft { EntryGoal(note: j); EntryThread(entry: j) }
      if !j.draft && !j.isDecision && j.followUpTo == nil {
        Toggle(s.t("Include in observations"), isOn: Binding(get: { !j.isPrivateOnly }, set: { enabled in
          s.updateDecision(j, invalidate: !enabled) {
            j.excludeStats = !enabled
            for related in s.db.all(JournalEntry.self) where related.followUpTo == j.id {
              related.excludeStats = !enabled
            }
          }
        }))
      }
      if !j.draft && !j.isDecision && j.benefit == nil && !j.bodyText.isEmpty && !j.isPrivateOnly { Reflect(j: j) }
      if !j.draft && !j.isPrivateOnly { LessonButton(sourceIDs: [j.id]) }
      Manual(source: j.id)
      Remove(s.t("Delete entry and dependent reports")) {
        dismiss()
        s.remove(j)
      }
    }.toolbar {
      Button {
        j.favorite.toggle()
        s.save()
      } label: {
        Image(systemName: j.favorite ? "star.fill" : "star")
      }.accessibilityLabel(s.t("Favorites"))
      Button(s.t("Edit")) { edit = true }
    }.sheet(isPresented: $edit) { Composer(j: j) }
  }
}

private struct EntryThread: View {
  @Environment(Store.self) var s
  @Query private var related: [JournalEntry]
  private let showingOriginal: Bool

  init(entry: JournalEntry) {
    showingOriginal = entry.followUpTo != nil
    if let parent = entry.followUpTo {
      _related = Query(filter: #Predicate<JournalEntry> { $0.id == parent && !$0.draft })
    } else {
      let parent: UUID? = entry.id
      _related = Query(
        filter: #Predicate<JournalEntry> { $0.followUpTo == parent && !$0.draft },
        sort: \.created)
    }
  }

  var body: some View {
    if !related.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text(s.t(showingOriginal ? "Original entry" : "Follow-ups")).font(.headline)
        if !showingOriginal {
          Text(s.settings.lang == "ru"
            ? "Если удалить исходную запись, продолжения останутся в дневнике."
            : "Deleting the original leaves the follow-ups in your journal.")
            .font(.footnote).foregroundStyle(.secondary)
        }
        ForEach(related) { item in
          if showingOriginal {
            DisclosureGroup(s.date(item.created)) {
              if !item.bodyText.isEmpty { Text(item.bodyText).textSelection(.enabled) }
              if let clip = item.audio { Player(file: s.folder.appending(path: clip.file)) }
            }
          } else {
            NavigationLink {
              EntryDetail(j: item)
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(s.date(item.created)).font(.caption)
                if let d = item.difference { Text(s.t(d.label)).font(.headline) }
                if let b = item.benefit { Text(s.t(b.label)).font(.headline) }
                Text(item.bodyText.isEmpty ? (item.audio == nil ? "" : s.t("Voice note")) : item.bodyText)
                  .lineLimit(3).multilineTextAlignment(.leading)
              }
            }
          }
        }
      }.tile(.mintWash)
    }
  }
}
