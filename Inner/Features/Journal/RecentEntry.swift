import SwiftData
import SwiftUI

// Only an identifier lives in memory. Resolve fresh from the store so edits,
// exclusions and deletions never leave a stale copy of private text here.
struct RecentEntry: View {
  @Environment(Store.self) private var s
  @Query private var result: [JournalEntry]
  @State private var draft: JournalEntry?

  init(saved: UUID?) {
    var request = FetchDescriptor<JournalEntry>(sortBy: [SortDescriptor(\.created, order: .reverse)])
    if let saved { request.predicate = #Predicate { $0.id == saved } }
    request.fetchLimit = 1
    _result = Query(request)
  }

  var body: some View {
    if let note = result.first {
      Group {
        if note.draft {
          Button { draft = note } label: { row(note) }
        } else {
          NavigationLink { EntryDetail(j: note) } label: { row(note) }
        }
      }.buttonStyle(.plain).accessibilityIdentifier("recentEntry")
        .sheet(item: $draft) { Composer(j: $0) }
      if s.lastJournalSave == note.id { RecallButton(note: note, home: true).id(note.id) }
    }
  }

  private func row(_ note: JournalEntry) -> some View {
    let saved = s.lastJournalSave == note.id
    let label = note.draft ? "Draft saved in Journal" : saved ? "Saved in Journal" : "Latest journal entry"
    return HStack(spacing: 12) {
      Image(systemName: note.draft ? "doc.badge.clock" : saved ? "checkmark.circle.fill" : "book.closed")
        .foregroundStyle(Color.pine).font(.title3)
      VStack(alignment: .leading, spacing: 5) {
        Text(s.t(label)).font(.caption.bold()).foregroundStyle(Color.pine)
        if note.isPrivateOnly || note.draft {
          Text(s.t(note.draft ? "Resume a private draft" : "Open private entry")).font(.subheadline)
        } else {
          Text(note.shortPreview(s)).font(.body).foregroundStyle(Color.ink).lineLimit(2)
        }
        Text(note.created, format: .dateTime.day().month().hour().minute().locale(s.locale))
          .font(.caption).foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.pine)
    }.multilineTextAlignment(.leading).padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 20))
      .contentShape(Rectangle())
  }
}

extension JournalEntry {
  @MainActor func shortPreview(_ store: Store) -> String {
    if let text = bodyText.cleaned { return String(text.prefix(160)) }
    if let result = benefit?.label ?? difference?.label { return store.t(result) }
    if let topic = tags.first { return topic }
    if mood > 0 { return store.t("Mood") + " · " + store.moodName(mood) }
    return store.t(audio != nil ? "Voice note" : hasPhoto == true ? "Photo" : "Open journal entry")
  }
}
