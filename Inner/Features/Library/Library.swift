import SwiftData
import SwiftUI

let cards = [
  [
    "Sleep consistency",
    "A regular wake time gives your day a predictable starting point. Choose a time that fits both work and quieter days.",
    "What gets in the way of a steady morning?", "Wake within one half-hour window",
    "https://www.cdc.gov/sleep/about/index.html",
  ],
  [
    "Attention",
    "An unfinished task can compete with the next one. Leave a short note about where to resume.",
    "Where does your attention wander?", "Write a handoff note before switching tasks",
  ],
  [
    "Mental fatigue",
    "Some tasks ask more of you late in the day. Try moving a demanding decision to a quieter hour.",
    "When does work feel hardest?", walk,
  ],
  [
    "Habit formation",
    "An existing routine can remind you of a small new step. Pair two actions that naturally fit together.",
    "Which cue is reliable?", "Read one page after breakfast",
  ],
  [
    "Recovery", "Rest can look different each day. Try changing the setting when work ends.",
    "What feels restorative?", walk,
  ],
  [
    "Stress management",
    "A pause can give you space to choose a response. Notice your surroundings before answering a difficult message.",
    "What can wait?", "Pause before replying",
    "https://www.who.int/publications/i/item/9789240003927",
  ],
  [
    "Decision-making",
    "A short list of criteria can simplify a choice. Write down what matters before exploring options.",
    "Which criterion matters most?", "Name two criteria before a choice",
  ],
  [
    "Digital distraction",
    "A visible phone can invite a quick check. Choose a place for it away from your desk.",
    "Which app pulls you in?", morning,
  ],
  [
    "Motivation",
    "Starting is its own task. Make the first step small enough to try on a busy day.",
    "What takes two minutes?", "Study for two minutes before social media",
  ],
  [
    "Reflection",
    "A concrete moment can be easier to revisit than an entire day. Start with one detail you remember clearly.",
    "What surprised you today?", "Write one sentence before bed",
  ],
]
struct Library: View {
  @Environment(Store.self) var s
  @Query(sort: \KnowledgeItem.created, order: .reverse) var items: [KnowledgeItem]
  @State private var saved = false
  @State private var add = false
  var body: some View {
    Page {
      EpisodeLink()
      Toggle(s.t("Saved only"), isOn: $saved)
      ForEach(items.filter { $0.kind != "card" && $0.kind != "episode" }) { item in
        NavigationLink(item.title) { KnowledgeDetail(item: item) }
      }
      ForEach(cards.indices, id: \.self) { i in
        let card = cards[i]
        let item = items.first { $0.kind == "card" && $0.title == card[0] }
        if !saved || item?.saved == true {
          NavigationLink {
            Article(card: card)
          } label: {
            VStack(alignment: .leading, spacing: 9) {
              HStack {
                Text(s.t(card[0])).font(.title3.bold())
                Spacer()
                if item?.saved == true { Image(systemName: "bookmark.fill") }
                if item?.read == true { Image(systemName: "checkmark") }
              }
              Text(s.t(card[2])).foregroundStyle(.secondary)
              Text(s.t("1 min read")).font(.caption)
            }.multilineTextAlignment(.leading).tile([Color.mintWash, .lilac, .apricot][i % 3])
          }.buttonStyle(.plain)
        }
      }
    }.navigationTitle(s.t("Library")).toolbar { Button(s.t("Add")) { add = true } }.sheet(
      isPresented: $add
    ) { AddKnowledge() }
  }
}
struct Article: View {
  @Environment(Store.self) var s
  @Query var items: [KnowledgeItem]
  let card: [String]
  var item: KnowledgeItem? { items.first { $0.kind == "card" && $0.title == card[0] } }
  func update(_ save: Bool) {
    let k = item ?? KnowledgeItem()
    if k.modelContext == nil {
      k.title = card[0]
      k.kind = "card"
      k.saved = false
      s.db.insert(k)
    }
    if save { k.saved.toggle() } else { k.read.toggle() }
    s.save()
  }
  var body: some View {
    Page {
      Text(s.t(card[0])).font(.largeTitle.bold())
      HStack {
        Button(s.t(item?.saved == true ? "Unsave" : "Save")) { update(true) }
        Spacer()
        Button(s.t(item?.read == true ? "Mark unread" : "Mark as read")) { update(false) }
      }
      Text(s.t(card[1])).font(.title3).lineSpacing(6)
      if card.count > 4, let url = URL(string: card[4]) { Link(s.t("Source"), destination: url) }
      Text(s.t(card[2])).tile(.lilac)
      ComposeButton(prompt: s.t(card[2]), voice: false, label: s.t("New entry"))
      NavigationLink(s.t(card[3])) { ExperimentForm(title: card[3]) }
    }
  }
}
struct AddKnowledge: View {
  @Environment(Store.self) var s
  @Environment(\.dismiss) var dismiss
  @State private var text = ""
  @State private var link = ""
  var valid: Bool {
    link.isEmpty
      ? !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      : URL(string: link)?.host != nil
        && ["https", "http"].contains(URL(string: link)?.scheme ?? "")
  }
  var body: some View {
    NavigationStack {
      Form {
        TextField("URL", text: $link).keyboardType(.URL).textInputAutocapitalization(.never)
        TextField(s.t("Paste text"), text: $text, axis: .vertical).lineLimit(5...)
        Button(s.t("Save")) {
          let k = KnowledgeItem()
          k.title = text.isEmpty ? link : String(text.prefix(60))
          k.content = text
          k.url = link
          s.db.insert(k)
          s.save()
          dismiss()
        }.disabled(!valid)
      }.navigationTitle(s.t("Add"))
    }
  }
}
struct KnowledgeDetail: View {
  @Environment(Store.self) var s
  @Environment(\.dismiss) var dismiss
  let item: KnowledgeItem
  var body: some View {
    Page {
      if !item.url.isEmpty, let url = URL(string: item.url) { Link(item.url, destination: url) }
      if !item.content.isEmpty {
        Text(item.content)
        if s.settings.cloud {
          ForEach([Operation.summary, .translate], id: \.rawValue) { kind in
            AIButton(kind: kind, input: item.content) { a in
              item.result = a.danger ? s.t(dangerText) : a.summary
              s.save()
            }
          }
        } else {
          Text(s.t("Enable cloud AI in Settings for summaries and translation."))
        }
        if !item.result.isEmpty { Text(item.result).tile(.mintWash) }
        NavigationLink(s.t("Start an experiment")) { ExperimentForm(title: item.title) }
      }
      ComposeButton(prompt: item.title, voice: false, label: s.t("New entry"))
      Remove(s.t("Delete")) {
        dismiss()
        s.db.delete(item)
        s.save()
      }
    }
  }
}

struct EpisodeLink: View {
  @Environment(Store.self) var s
  var body: some View {
    NavigationLink {
      Episodes()
    } label: {
      HStack {
        Label(s.t("Episodes"), systemImage: "headphones").font(.headline)
        Spacer()
        Image(systemName: "chevron.right").font(.caption.bold())
      }.tile(.mintWash)
    }
  }
}

struct ShowEpisode: Identifiable {
  let show: String
  let title: String
  let url: URL
  var id: String { url.absoluteString }

  static let featured = [
    ShowEpisode(
      show: "Huberman Lab",
      title: "Focus Toolkit: Tools to Improve Your Focus & Concentration",
      url: URL(
        string:
          "https://www.hubermanlab.com/episode/focus-toolkit-tools-to-improve-your-focus-and-concentration"
      )!),
    ShowEpisode(
      show: "The Diary Of A CEO",
      title: "Are You Building Habits That Will Actually Last? James Clear's Truth",
      url: URL(
        string:
          "https://podcasts.apple.com/ca/podcast/are-you-building-habits-that-will-actually-last-james/id1291423644?i=1000740799288"
      )!),
  ]
}

struct Episodes: View {
  @Environment(Store.self) var s
  @Query(
    filter: #Predicate<KnowledgeItem> { $0.kind == "episode" }, sort: \KnowledgeItem.created,
    order: .reverse)
  private var bookmarks: [KnowledgeItem]
  @State private var savedOnly = false
  @State private var adding = false
  @State private var title = ""
  @State private var link = ""

  var validURL: URL? {
    guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
      ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
      let host = url.host, !host.isEmpty
    else { return nil }
    return url
  }
  var list: [ShowEpisode] {
    let custom = bookmarks.compactMap { item -> ShowEpisode? in
      guard !ShowEpisode.featured.contains(where: { $0.id == item.url }),
        let url = URL(string: item.url)
      else { return nil }
      return ShowEpisode(show: item.origin, title: item.title, url: url)
    }
    return custom
      + ShowEpisode.featured.filter { episode in
        !savedOnly || bookmarks.contains { $0.url == episode.id }
      }
  }
  func save(_ episode: ShowEpisode) {
    guard !bookmarks.contains(where: { $0.url == episode.id }) else { return }
    let item = KnowledgeItem()
    item.kind = "episode"
    item.origin = episode.show
    item.title = episode.title
    item.url = episode.id
    item.saved = true
    s.db.insert(item)
    s.save()
  }
  var body: some View {
    Page {
      Toggle(s.t("Saved only"), isOn: $savedOnly)
      if list.isEmpty {
        ContentUnavailableView(s.t("No saved episodes yet"), systemImage: "bookmark")
      }
      ForEach(list) { episode in
        let item = bookmarks.first { $0.url == episode.id }
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text(episode.show).font(.subheadline.bold()).foregroundStyle(Color.pine)
            Spacer()
            if ShowEpisode.featured.contains(where: { $0.id == episode.id }) {
              Button {
                if let item {
                  s.db.delete(item)
                  s.save()
                } else {
                  save(episode)
                }
              } label: {
                Image(systemName: item == nil ? "bookmark" : "bookmark.fill").frame(
                  width: 44, height: 44)
              }.accessibilityLabel(s.t(item == nil ? "Save" : "Unsave"))
                .accessibilityIdentifier("episodeBookmark")
            } else if let item {
              Remove(s.t("Delete")) {
                s.db.delete(item)
                s.save()
              }
            }
          }
          Text(episode.title).font(.title3.bold())
          Link(destination: episode.url) {
            Label(s.t("Open episode"), systemImage: "arrow.up.right.square")
          }
          ComposeButton(
            prompt: episode.show + " · " + episode.title, voice: false, label: s.t("New entry"))
        }.tile()
      }
    }.navigationTitle(s.t("Episodes"))
      .toolbar { Button(s.t("Add")) { adding = true } }
      .sheet(isPresented: $adding) {
        NavigationStack {
          Form {
            TextField(s.t("Title"), text: $title)
            TextField(s.t("Podcast or video URL"), text: $link)
              .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            if let url = validURL, bookmarks.contains(where: { $0.url == url.absoluteString }) {
              Text(s.t("Already saved"))
            }
          }.navigationTitle(s.t("Add episode"))
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button(s.t("Cancel")) { adding = false }
              }
              ToolbarItem(placement: .confirmationAction) {
                Button(s.t("Save")) {
                  guard let url = validURL else { return }
                  let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                  save(
                    ShowEpisode(
                      show: url.host ?? "", title: name.isEmpty ? url.absoluteString : name,
                      url: url))
                  adding = false
                  title = ""
                  link = ""
                }.disabled(
                  validURL == nil || bookmarks.contains { $0.url == validURL?.absoluteString })
              }
            }
        }
      }
  }
}
