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
      if m.sources.isEmpty { db.delete(m) }
    }
    for r in db.all(WeeklyReport.self) where r.sources.contains(j.id) { db.delete(r) }
    for e in db.all(PodcastEpisode.self) where e.sources.contains(j.id) { db.delete(e) }
  }
  func remove(_ j: JournalEntry) {
    let file = j.audio?.file
    invalidate(j)
    // Keep independently authored follow-ups when removing the original.
    for child in db.all(JournalEntry.self) where child.followUpTo == j.id {
      child.followUpTo = nil
    }
    db.delete(j)
    do {
      try db.save()
      if let file { try FileManager.default.removeItem(at: folder.appending(path: file)) }
    } catch { message = t("Could not save. Please retry.") }
  }
}
struct Journal: View {
  @Environment(Store.self) var s
  @Query(sort: \JournalEntry.created, order: .reverse) var entries: [JournalEntry]
  @State private var search = ""
  @State private var date = Date()
  @State private var filter = false
  @State private var mood = 0
  @State private var tag = ""
  @State private var stars = false
  var filtered: [JournalEntry] {
    entries.filter { j in
      (!filter || j.created.key == date.key) && (mood == 0 || mood == j.mood)
        && (tag.isEmpty || j.tags.contains(tag)) && (!stars || j.favorite)
        && (search.isEmpty
          || ([j.bodyText, j.prompt] + j.tags).joined(separator: " ")
            .localizedCaseInsensitiveContains(search))
    }
  }
  var body: some View {
    Page {
      HStack {
        ComposeButton(voice: true, label: "").scaleEffect(0.82)
        ComposeButton(voice: false, label: s.t("New entry"))
        Spacer()
        Menu {
          Toggle(s.t("Favorites"), isOn: $stars)
          Toggle(s.t("Date"), isOn: $filter)
          Picker(s.t("Mood"), selection: $mood) {
            Text(s.t("All")).tag(0)
            ForEach(1...5, id: \.self) { Text("\($0)").tag($0) }
          }
          Picker(s.t("Topic"), selection: $tag) {
            Text(s.t("All")).tag("")
            ForEach(Set(entries.flatMap(\.tags)).sorted(), id: \.self) { Text($0).tag($0) }
          }
          Button(s.t("Reset")) {
            stars = false
            filter = false
            mood = 0
            tag = ""
            search = ""
          }
        } label: {
          Image(systemName: "slider.horizontal.3").font(.title2).frame(width: 44, height: 44)
        }.accessibilityLabel(s.t("Filters"))
      }
      if filter {
        DatePicker(s.t("Date"), selection: $date, displayedComponents: .date).datePickerStyle(
          .graphical)
      }
      let list = filtered
      if list.isEmpty {
        ContentUnavailableView(
          s.t("No entries here yet"), systemImage: "book.closed",
          description: Text(s.t("Write a few lines or record a moment.")))
      }
      ForEach(list) { j in
        NavigationLink {
          EntryDetail(j: j)
        } label: {
          VStack(alignment: .leading, spacing: 9) {
            HStack {
              Text(j.created, format: .dateTime.day().month().year().hour().minute())
              Spacer()
              if j.followUpTo != nil { Image(systemName: "arrow.turn.down.right") }
              if j.draft { Text(s.t("Draft")) }
              if j.favorite { Image(systemName: "star.fill") }
              if j.audio != nil { Image(systemName: "waveform") }
            }.font(.caption.bold()).foregroundStyle(Color.pine)
            Text(
              j.prompt.isEmpty
                ? (j.bodyText.isEmpty
                  ? s.t("Voice note")
                  : j.bodyText.split(whereSeparator: { $0.isWhitespace }).prefix(5).joined(
                    separator: " "))
                : j.prompt
            ).font(.headline).lineLimit(1)
            if !j.bodyText.isEmpty { Text(j.bodyText).lineLimit(3).foregroundStyle(.secondary) }
            Text(
              ([j.mood > 0 ? s.t("Mood") + " \(j.mood)" : ""] + j.tags).filter { !$0.isEmpty }
                .joined(separator: " · ")
            ).font(.caption).foregroundStyle(Color.pine)
          }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(.plain)
        Divider()
      }
    }.navigationTitle(s.t("Journal")).searchable(text: $search)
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
      Text(j.created, style: .date).font(.title2.bold())
      if !j.draft && j.followUpTo == nil && j.created < Date().midnight {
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
      if !j.prompt.isEmpty { Text(j.prompt).font(.headline) }
      Text(j.bodyText).font(.title3).lineSpacing(6).textSelection(.enabled)
      if let clip = j.audio { Player(file: s.folder.appending(path: clip.file)) }
      if !j.draft { EntryThread(entry: j) }
      if !j.draft && !j.bodyText.isEmpty { Reflect(j: j) }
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
                Text(item.bodyText.isEmpty ? s.t("Voice note") : item.bodyText)
                  .lineLimit(3).multilineTextAlignment(.leading)
              }
            }
          }
        }
      }.tile(.mintWash)
    }
  }
}
