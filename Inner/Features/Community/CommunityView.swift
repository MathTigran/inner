import SwiftUI

struct CommunityView: View {
  @Environment(Store.self) private var store
  @AppStorage("CommunityEndpoint") private var endpoint = ""
  @State private var address = ""
  @State private var joined: URL?

  var body: some View {
    Group {
      if store.demo {
        ContentUnavailableView(store.t("Online discussion"), systemImage: "bubble.left.and.bubble.right",
          description: Text(store.t("Open the private version of Inner to join the discussion.")))
      } else if let joined {
        CommunityDiscussion(base: joined, parent: nil)
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              Button(store.t("Leave discussion")) { self.joined = nil }
            }
          }
      } else {
        Page {
          VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "bubble.left.and.bubble.right").font(.largeTitle).foregroundStyle(Color.pine)
            Text(store.t("Online discussion")).font(.title2.bold())
            Text(store.t("Posts and replies are public. Keep names and identifying details out of your text. Your journal stays on this device."))
          }.tile(.mintWash)
          VStack(alignment: .leading, spacing: 8) {
            Text(store.t("Community server")).font(.headline)
            TextField("https://", text: $address).keyboardType(.URL).textContentType(.URL)
              .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
            if !address.isEmpty && CommunityAPI.validURL(address) == nil {
              Text(store.t("Enter an HTTPS address.")).font(.footnote)
            }
          }
          Button(store.t("Join discussion")) {
            guard let url = CommunityAPI.validURL(address) else { return }
            endpoint = url.absoluteString
            joined = url
          }.primaryAction().disabled(CommunityAPI.validURL(address) == nil)
        }.onAppear {
          address = endpoint.isEmpty ? (Bundle.main.object(forInfoDictionaryKey: "CommunityBaseURL") as? String ?? "") : endpoint
        }
      }
    }.navigationTitle(store.t("Vent"))
  }
}

private struct CommunityDiscussion: View {
  @Environment(Store.self) private var store
  let base: URL
  let parent: CommunityPost?
  @State private var posts: [CommunityPost] = []
  @State private var loading = false
  @State private var composing = false
  @State private var draft = ""
  @State private var status = ""
  @State private var reportTarget: CommunityPost?
  @State private var reporting = false

  private var api: CommunityAPI { CommunityAPI(base: base) }

  var body: some View {
    Page {
      if let parent {
        Text(parent.text).font(.title3).tile(.mintWash)
        Text(store.t("Replies")).font(.headline)
      }
      Button(store.t(parent == nil ? "New post" : "Reply")) {
        composing = true
      }.primaryAction()
      if !status.isEmpty { Text(store.t(status)).font(.callout) }
      if loading { ProgressView() }
      if posts.isEmpty && !loading && status.isEmpty {
        Text(store.t(parent == nil ? "No posts yet" : "No replies yet")).foregroundStyle(.secondary)
      }
      ForEach(posts) { post in
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Text(store.t("Anonymous")).font(.caption.bold()).foregroundStyle(.secondary)
            Spacer()
            if post.owned {
              Remove(store.t("Delete")) {
                Task {
                  do {
                    try await api.delete(id: post.id)
                    await refresh()
                  } catch { status = "Could not delete. Try again." }
                }
              }
            } else {
              Button {
                reportTarget = post
              } label: { Image(systemName: "flag") }
                .accessibilityLabel(store.t("Report")).disabled(reporting)
            }
          }
          if parent == nil {
            NavigationLink {
              CommunityDiscussion(base: base, parent: post).navigationTitle(store.t("Replies"))
            } label: {
              VStack(alignment: .leading, spacing: 10) {
                Text(post.text).foregroundStyle(Color.ink)
                Label(store.t("Replies"), systemImage: "bubble.left").font(.subheadline)
              }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
          } else {
            Text(post.text)
          }
        }.tile()
      }
      Button(store.t("Refresh")) { Task { await refresh() } }.disabled(loading)
    }
    .task { await refresh() }
    .refreshable { await refresh() }
    .sheet(isPresented: $composing) {
      CommunityComposer(api: api, parent: parent?.id, draft: $draft) {
        composing = false
        Task { await refresh() }
      }
    }
    .confirmationDialog(store.t("Report this post?"), isPresented: Binding(
      get: { reportTarget != nil }, set: { if !$0 { reportTarget = nil } }),
      presenting: reportTarget
    ) { post in
      Button(store.t("Report"), role: .destructive) {
        Task {
          reporting = true
          defer { reporting = false }
          do {
            try await api.report(id: post.id)
            status = "Report sent"
          } catch { status = "Could not send the report. Try again." }
        }
      }
      Button(store.t("Cancel"), role: .cancel) {}
    }
  }

  @MainActor private func refresh() async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    do {
      let result = try await api.list(parent: parent?.id)
      try Task.checkCancellation()
      posts = result
      status = ""
    } catch {
      if !Task.isCancelled { status = "Could not load the discussion. Try again." }
    }
  }
}

private struct CommunityComposer: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  let api: CommunityAPI
  let parent: String?
  @Binding var draft: String
  let didPublish: () -> Void
  @State private var publishing = false
  @State private var failed = false

  var body: some View {
    NavigationStack {
      Form {
        Section(store.t(parent == nil ? "What happened?" : "Write a reply")) {
          TextEditor(text: $draft).frame(minHeight: 140).disabled(publishing)
          Text("\(draft.count) / 2000").font(.caption).foregroundStyle(.secondary)
        }
        if failed { Text(store.t("Could not publish. Your draft is here.")) }
        Button(store.t("Publish anonymously")) {
          guard !publishing else { return }
          publishing = true
          Task {
            defer { publishing = false }
            do {
              try await api.publish(text: draft.trimmingCharacters(in: .whitespacesAndNewlines),
                intent: "discussion", parent: parent)
              draft = ""
              didPublish()
            } catch { failed = true }
          }
        }.disabled(publishing || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.count > 2000)
        if publishing { ProgressView() }
      }
      .navigationTitle(store.t(parent == nil ? "New post" : "Reply"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(store.t("Cancel")) { dismiss() }.disabled(publishing)
        }
      }
    }.interactiveDismissDisabled(publishing)
  }
}
