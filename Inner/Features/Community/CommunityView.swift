import SwiftUI

struct CommunityView: View {
  @Environment(Store.self) private var store
  @AppStorage("CommunityEndpoint") private var endpoint = ""
  @State private var address = ""
  @State private var joined: URL?

  private var privateSpace: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(store.settings.lang == "ru" ? "Можно просто выговориться" : "Get it off your chest")
        .font(.title2.bold())
      Text(store.settings.lang == "ru"
        ? "Скажите вслух или напишите, что накопилось. Без советов и слушателей. В конце можно всё удалить или сохранить в дневнике."
        : "Say it out loud or write it down. No advice, no audience. When you finish, discard it or save it to your journal.")
      PrivateVentButton().primaryAction()
    }.tile(.mintWash)
  }

  var body: some View {
    Group {
      if store.demo {
        Page {
          privateSpace
          Text(store.settings.lang == "ru"
            ? "В демоверсии дневник временный. Обсуждение с другими людьми отключено."
            : "Your demo journal is temporary. Public discussion is disabled in this demo.")
            .font(.subheadline).foregroundStyle(.secondary)
        }
      } else if let joined {
        CommunityDiscussion(base: joined, parent: nil)
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              Button(store.t("Leave discussion")) { self.joined = nil }
            }
          }
      } else {
        Page {
          privateSpace
          Divider()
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
  @State private var preference = ReplyPreference.discussion
  @State private var status = ""
  @State private var reportTarget: CommunityPost?
  @State private var reporting = false

  private func postBody(_ post: CommunityPost) -> some View {
    let content = ReplyPreference.split(post.text)
    return VStack(alignment: .leading, spacing: 8) {
      if content.preference != .discussion {
        Label(store.t(content.preference.rawValue),
          systemImage: content.preference == .listen ? "ear" : "lightbulb")
          .font(.subheadline.bold()).foregroundStyle(Color.pine)
      }
      Text(content.body).foregroundStyle(Color.ink)
    }
  }

  private var api: CommunityAPI { CommunityAPI(base: base) }

  var body: some View {
    Page {
      if let parent {
        postBody(parent).font(.title3).tile(.mintWash)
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
                postBody(post)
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
      CommunityComposer(api: api, parent: parent, draft: $draft, preference: $preference) {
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
  let parent: CommunityPost?
  @Binding var draft: String
  @Binding var preference: ReplyPreference
  let didPublish: () -> Void
  @State private var publishing = false
  @State private var failed = false

  private var message: String {
    let choice: ReplyPreference = parent == nil ? preference : .discussion
    return choice.message(draft, title: store.t(choice.rawValue))
  }

  private var canPublish: Bool {
    !publishing && !message.isEmpty && message.unicodeScalars.count <= 2000
  }

  var body: some View {
    NavigationStack {
      Form {
        if let parent {
          let request = ReplyPreference.split(parent.text).preference
          if request != .discussion {
            Section(store.t(request.rawValue)) { Text(store.t(request.hint)) }
          }
        } else {
          Section {
            Picker(store.t("What kind of replies would you like?"), selection: $preference) {
              ForEach(ReplyPreference.allCases, id: \.self) { choice in
                Text(store.t(choice.rawValue)).tag(choice)
              }
            }.pickerStyle(.inline).disabled(publishing)
          } footer: {
            if preference != .discussion {
              Text(store.t("Your choice appears above your public post. It does not restrict replies."))
            }
          }
        }
        Section(store.t(parent == nil ? "What happened?" : "Write a reply")) {
          TextEditor(text: $draft).frame(minHeight: 140).disabled(publishing)
          Text("\(message.unicodeScalars.count) / 2000").font(.caption).foregroundStyle(.secondary)
        }
        if failed { Text(store.t("Could not publish. Your draft is here.")) }
        Button(store.t("Publish anonymously")) {
          guard canPublish else { return }
          publishing = true
          Task {
            defer { publishing = false }
            do {
              try await api.publish(text: message, intent: "discussion", parent: parent?.id)
              draft = ""
              preference = .discussion
              didPublish()
            } catch { failed = true }
          }
        }.disabled(!canPublish)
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
