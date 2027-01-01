import SwiftUI

struct CommunityView: View {
  @Environment(Store.self) private var store
  @State private var joined = false
  @State private var connect = false
  @State private var reports: [CommunityAPI.Report] = []
  private let api = CommunityAPI(base: CommunityAPI.endpoint)

  var body: some View {
    Group {
      if joined && !store.demo {
        CommunityDiscussion(base: api.base, parent: nil, reports: $reports)
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              Button(store.t("Leave discussion")) { joined = false }
            }
          }
      } else {
        Page {
          VStack(alignment: .leading, spacing: 12) {
            Text(store.t("Some days you just need to say it.")).font(.title2.bold())
            Text(store.t("Read a story or join in. Everyone can see published comments."))
            if store.demo {
              Text(store.t("Open the private version of theinner to join the discussion.")).font(.subheadline)
            } else {
              Button { connect = true } label: {
                Label(store.t("Open public feed"),systemImage: "bubble.left.and.bubble.right")
                  .frame(maxWidth:.infinity)
              }.primaryAction().accessibilityIdentifier("enterFeed")
            }
          }.tile(.mintWash)
          SampleStories()
        }
        .sheet(isPresented: $connect) {
          NavigationStack {
            Page {
              Text(store.t("Posts and replies are public. Keep names and identifying details out of your text. Your journal stays on this device."))
              Text(store.t("Readers see no profile. The server sees your network address and a random installation key for moderation, blocking and deletion."))
              Text(store.t("Posts are reviewed by a moderator. Comments go public immediately after an automatic check. No threats, harassment, private details or advertising."))
              Link(store.t("Contact the team"),destination: URL(string:"https://theinner.online/#feedback")!)
              Button(store.t("Join discussion")) {
                connect = false
                joined = true
              }.primaryAction().accessibilityIdentifier("agreeFeed")
            }.navigationTitle(store.t("Online discussion")).navigationBarTitleDisplayMode(.inline)
              .toolbar { Button(store.t("Cancel")) { connect = false } }
          }
        }
      }
    }.navigationTitle(store.t("Vent")).privacySensitive()
  }
}

private struct SampleStories: View {
  @Environment(Store.self) var store
  var body: some View {
    Text(store.t("Fictional stories · offline")).font(.headline)
    ForEach(["I spent the whole day answering messages. Why does it feel like I got nothing done?",
             "I miss my friends. When Friday finally comes, I just want everyone to leave me alone.",
             "I took the evening off and kept thinking about what I should be doing. Does anyone else find it hard to rest?"], id: \.self) { sample in
      VStack(alignment: .leading, spacing: 12) {
        Text(store.t(sample)).font(.title3).lineSpacing(4)

      }.tile()
    }
  }
}

private struct CommunityDiscussion: View {
  @Environment(Store.self) private var store
  let base: URL
  let parent: CommunityPost?
  @Binding var reports: [CommunityAPI.Report]
  @State private var posts: [CommunityPost] = []
  @Environment(\.scenePhase) private var phase
  @State private var online: Bool?
  @State private var verified = false
  @State private var unavailable = false
  @State private var loadFailed = false
  @State private var tag: String?
  @State private var requestID = UUID()
  @State private var loading = false
  @State private var composing = false
  @State private var replyTarget: CommunityPost?
  @State private var draft = ""
  @State private var preference = ReplyPreference.discussion
  @State private var status = ""
  @State private var blockTarget: CommunityPost?
  @State private var reportTarget: CommunityPost?
  @State private var reporting = false
  @State private var reportNotice = ""

  private var teamLink: some View {
    let page = store.settings.lang == "ru" ? "https://theinner.online/ru/#feedback" : "https://theinner.online/#feedback"
    return Link(destination: URL(string: page)!) {
      Label(store.t("Contact the team"), systemImage: "envelope")
        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
    }.accessibilityIdentifier("feedContact")
  }

  private func postBody(_ post: CommunityPost) -> some View {
    let content = ReplyPreference.split(post.text)
    return VStack(alignment: .leading, spacing: 8) {
      if content.preference != .discussion {
        Label(store.t(content.preference.rawValue),
          systemImage: content.preference == .listen ? "ear" : "lightbulb")
          .font(.subheadline.bold()).foregroundStyle(Color.pine)
      }
      Text(verbatim: content.body).foregroundStyle(Color.ink)
    }
  }

  private var api: CommunityAPI { CommunityAPI(base: base) }

  var body: some View {
    Page {
      if unavailable {
        Text(store.t("This discussion is no longer available."))
      } else {
        discussion
      }
    }
    .task(id: phase == .active && !composing && !unavailable) {
      guard phase == .active, !composing, !unavailable else { return }
      for await connected in CommunityAPI.connectivity() {
        guard !Task.isCancelled else { return }
        online = connected
      }
    }
    .task(id: phase == .active && !composing && online == true && !unavailable) {
      guard phase == .active, !composing, online == true, !unavailable else { return }
      while !Task.isCancelled {
        await refresh(automatic: true)
        if unavailable { return }
        do { try await Task.sleep(for: .seconds(loadFailed ? 30 : 15)) }
        catch { return }
      }
    }
    .scrollBounceBehavior(.always, axes: .vertical)
    .refreshable { await refresh() }
    .accessibilityAction(named: Text(store.t("Refresh"))) { Task { await refresh() } }
    .safeAreaInset(edge: .bottom, spacing: 0) { reportBanner }
    .sheet(isPresented: $composing) {
      CommunityComposer(api: api, parent: parent, replyTarget: replyTarget, draft: $draft, preference: $preference) {
        composing = false
      }
    }
  }

  private var feedCaption: some View {
    Text(store.t("Public posts · No profiles")).font(.subheadline.bold()).foregroundStyle(.secondary)
  }

  @ViewBuilder private var discussion: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let parent {
        postBody(parent).font(.title3).tile(.mintWash)
        Text(store.t("Comments")).font(.headline)
      }
      if parent == nil {
        ViewThatFits(in: .horizontal) {
          HStack {
            feedCaption.fixedSize()
            Spacer(minLength: 10)
            teamLink.fixedSize()
          }
          VStack(alignment: .leading, spacing: 0) {
            feedCaption
            teamLink
          }
        }
      }
      Button(store.t(parent == nil ? "New post" : "Add a public comment")) {
        replyTarget = nil
        composing = true
      }.primaryAction().disabled(!verified).accessibilityIdentifier("publicComposer")
      if online == false {
        Label(store.t("Offline. Updates resume when you reconnect."), systemImage: "wifi.slash")
          .font(.footnote)
      } else if loadFailed {
        Text(store.t("Could not load the discussion. Retrying automatically.")).font(.footnote)
      }
      if !status.isEmpty { Text(store.t(status)).font(.callout) }
      if loading && posts.isEmpty { ProgressView() }
      if verified && online == true && !loadFailed && posts.isEmpty && !loading && status.isEmpty {
        Text(store.t(parent == nil ? "No posts yet" : "No replies yet")).foregroundStyle(.secondary)
      }
      ForEach(posts) { post in
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            VStack(alignment: .leading, spacing: 3) {
              Text(store.t(post.owned ? "You" : "Anonymous")).font(.caption.bold())
              if post.pending {
                Text(store.t(parent == nil ? "Awaiting review" : "Hidden from other readers")).font(.caption).foregroundStyle(.secondary)
              }
            }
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
              Button { blockTarget = post } label: { Image(systemName: "person.crop.circle.badge.minus") }
                .accessibilityLabel(store.t("Block author")).frame(minWidth: 42, minHeight: 44)
              Button {
                reportTarget = post
              } label: { Image(systemName: "flag").frame(width: 44, height: 44) }
                .accessibilityLabel(store.t("Report")).disabled(reporting)
            }
          }
          if post.pending {
            postBody(post)
          } else if parent == nil {
            NavigationLink {
              CommunityDiscussion(base: base, parent: post, reports: $reports).navigationTitle(store.t("Comments"))
            } label: {
              VStack(alignment: .leading, spacing: 10) {
                postBody(post)
                Label(store.t("Comments") + " · " + String(post.replyCount), systemImage: "bubble.left").font(.subheadline)
              }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
          } else {
            if let target = post.replyTo, let original = posts.first(where: { $0.id == target }) {
              Label(String(original.text.prefix(100)), systemImage: "arrowshape.turn.up.left")
                .lineLimit(2).font(.footnote).foregroundStyle(.secondary)
            }
            Text(verbatim: post.text)
            Button(store.t("Reply publicly")) {
              replyTarget = post
              composing = true
            }.accessibilityIdentifier("replyToComment")
          }
        }.tile()
      }
      if parent == nil && verified {
        Remove(store.t("Delete all my public posts and replies")) {
          Task {
            do {
              try await api.erasePosts()
              await refresh()
            } catch { status = "Could not delete. Try again." }
          }
        }
      }
    }
    .confirmationDialog(store.t("Block this author and hide their posts?"), isPresented: Binding(
      get: { blockTarget != nil }, set: { if !$0 { blockTarget = nil } }), titleVisibility: .visible,
      presenting: blockTarget) { post in
        Button(store.t("Block author"), role: .destructive) {
          Task {
            do {
              try await api.block(post.id)
              posts.removeAll { $0.id == post.id }
              await refresh()
            } catch { status = "Could not block. Try again." }
          }
        }
      }
    .alert(store.t(parent == nil ? "Report this post?" : "Report this comment?"), isPresented: Binding(
      get: { reportTarget != nil }, set: { if !$0 { reportTarget = nil } }),
      presenting: reportTarget
    ) { post in
      Button(store.t("Send report"), role: .destructive) {
        let report = CommunityAPI.Report(messageID: post.id, isComment: parent != nil)
        Task { await changeReport(report, withdrawing: false) }
      }
      Button(store.t("Cancel"), role: .cancel) {}
    } message: { _ in
      Text(store.t("This hides the message for review. You can withdraw your report here."))
    }
  }

  @ViewBuilder private var reportBanner: some View {
    if reporting || !reportNotice.isEmpty || !reports.isEmpty {
      HStack(spacing: 10) {
        if reporting {
          ProgressView().frame(maxWidth: .infinity, minHeight: 44)
        } else {
          if !reportNotice.isEmpty {
            Text(store.t(reportNotice))
          } else if let report = reports.last {
            Text(store.t(report.isComment ? "Comment reported" : "Post reported"))
          }
          Spacer(minLength: 0)
          if let report = reports.last, reportNotice.isEmpty || reportNotice == "Could not withdraw. Try again." {
            Button(store.t("Withdraw report")) {
              Task { await changeReport(report, withdrawing: true) }
            }.fontWeight(.semibold).frame(minHeight: 44).accessibilityIdentifier("withdrawReport")
          }
          Button {
            if reportNotice.isEmpty { _ = reports.popLast() }
            reportNotice = ""
          } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
            .accessibilityLabel(store.t("Dismiss"))
        }
      }.font(.subheadline).fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 12).padding(.bottom, 6)
    }
  }

  @MainActor private func changeReport(_ report: CommunityAPI.Report, withdrawing: Bool) async {
    guard !reporting else { return }
    reporting = true
    defer { reporting = false }
    reportNotice = ""
    do {
      if withdrawing {
        try await api.withdraw(report)
        reports.removeAll { $0.id == report.id }
        reportNotice = "Report withdrawn"
      } else {
        try await api.submit(report)
        reports.append(report)
        posts.removeAll { $0.id == report.messageID }
      }
      await refresh()
    } catch {
      if withdrawing && (error as? URLError)?.code == .resourceUnavailable {
        reports.removeAll { $0.id == report.id }
        reportNotice = "This report is no longer active."
        await refresh()
      } else {
        reportNotice = withdrawing ? "Could not withdraw. Try again." : "Could not send the report. Try again."
      }
    }
  }

  @MainActor private func refresh(automatic: Bool = false) async {
    guard !Task.isCancelled, !unavailable, online != false else { return }
    // A user action or reconnect can supersede an in-flight poll.
    let id = UUID()
    requestID = id
    loading = true
    defer { if requestID == id { loading = false } }
    do {
      if !verified {
        try await api.verifyService()
        guard !Task.isCancelled, requestID == id else { return }
        verified = true
      }
      let update = try await api.list(parent: parent?.id, tag: automatic ? tag : nil)
      guard !Task.isCancelled, requestID == id else { return }
      if let update {
        posts = update.posts
        tag = update.tag
      }
      loadFailed = false
      if !automatic { status = "" }
    } catch {
      guard !Task.isCancelled, requestID == id else { return }
      if parent != nil && (error as? URLError)?.code == .resourceUnavailable {
        posts = []
        unavailable = true
      } else {
        loadFailed = true
      }
    }
  }
}

private struct CommunityComposer: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  let api: CommunityAPI
  let parent: CommunityPost?
  let replyTarget: CommunityPost?
  @Binding var draft: String
  @Binding var preference: ReplyPreference
  let didPublish: () -> Void
  @State private var publishing = false
  @State private var failure: String?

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
        Text(store.t(parent == nil ? "Only you see “You” on this device. Everyone else sees “Anonymous”. Your text is public after review. Leave out names, contacts and identifying details." :
          "Comments are public immediately after an automatic check. Other readers see “Anonymous”. Leave out names and contact details."))
          .font(.subheadline).foregroundStyle(.secondary)
        if let replyTarget {
          Text(verbatim: replyTarget.text).font(.subheadline).lineLimit(4)
        }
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
          TextEditor(text: $draft).accessibilityIdentifier("publicDraft").frame(minHeight: 140).disabled(publishing)
          Text("\(message.unicodeScalars.count) / 2000").font(.caption).foregroundStyle(.secondary)
        }
        if let failure {
          Text(store.t(failure)).font(.callout).foregroundStyle(.primary)
            .accessibilityIdentifier("feedSubmissionError")
        }
        Button(store.t("Publish anonymously")) {
          guard canPublish else { return }
          failure = nil
          publishing = true
          Task {
            defer { publishing = false }
            do {
              try await api.publish(text: message, intent: "discussion", parent: parent?.id, replyTo: replyTarget?.id)
              draft = ""
              preference = .discussion
              didPublish()
            } catch let error as FeedSubmissionError {
              failure = error.message
            } catch { failure = "Could not publish. Your draft is here." }
          }
        }.disabled(!canPublish).accessibilityIdentifier("submitPost")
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
