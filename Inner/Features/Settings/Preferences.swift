import LocalAuthentication
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct Archive: FileDocument {
  static var readableContentTypes: [UTType] { [.json, .plainText] }
  let data: Data
  init(_ data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    data = configuration.file.regularFileContents ?? Data()
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}
struct Preferences: View {
  @Environment(Store.self) var s
  @State private var document: Archive?
  @State private var exporting = false
  @State private var markdown = false
  @State private var error = false
  func export(_ md: Bool) {
    do {
      markdown = md
      if md {
        let text = s.db.all(JournalEntry.self).sorted { $0.created > $1.created }.map {
          "## " + $0.created.ISO8601Format() + "\n\n" + ($0.goalTitle.map { $0 + "\n\n" } ?? "") + $0.prompt + "\n\n" + $0.bodyText + "\n\n"
            + $0.tags.joined(separator: ", ") + "\n\n" + s.decisionMarkdown($0)
        }.joined(separator: "\n\n")
        document = Archive(Data(text.utf8))
      } else {
        document = Archive(try s.db.export())
      }
      exporting = true
    } catch { self.error = true }
  }
  func reminder(_ enabled: Bool) {
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: ["weekly"])
    s.settings.remind = false
    guard enabled else { return }
    Task {
      do {
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
          error = true
          return
        }
        let message = UNMutableNotificationContent()
        message.title = "theinner"
        message.body = s.t("Weekly reflection")
        let trigger = UNCalendarNotificationTrigger(
          dateMatching: DateComponents(hour: 18, weekday: 1), repeats: true)
        try await center.add(
          UNNotificationRequest(identifier: "weekly", content: message, trigger: trigger))
        s.settings.remind = true
        s.save()
      } catch { self.error = true }
    }
  }
  func erase() {
    do {
      let fm = FileManager.default
      for url in try fm.contentsOfDirectory(at: s.folder, includingPropertiesForKeys: nil)
      where ["m4a", "caf", "jpg"].contains(url.pathExtension) { try fm.removeItem(at: url) }
      if fm.fileExists(atPath: PrivateVentFiles.directory.path) {
        try fm.removeItem(at: PrivateVentFiles.directory)
      }
      try Credential.set("")
      let center = UNUserNotificationCenter.current()
      center.removeAllPendingNotificationRequests()
      center.removeAllDeliveredNotifications()
      try s.db.erase()
      UserDefaults.standard.removeObject(forKey:"StoryVoiceRU")
      UserDefaults.standard.removeObject(forKey:"StoryVoiceEN")
      s.switchMode(false)
    } catch { self.error = true }
  }
  var body: some View {
    @Bindable var p = s.profile
    @Bindable var a = s.settings
    Form {
      Section {
        ProfileFields()
        NavigationLink(s.t("My goals")) { Page { Choices(items: goals, selection: $p.goals) } }
        NavigationLink(s.t("My User Manual")) { UserManualView() }
        Picker(s.t("Appearance"), selection: $a.theme) {
          Text(s.t("System")).tag(0)
          Text(s.t("Light")).tag(1)
          Text(s.t("Dark")).tag(2)
        }
        Toggle(s.t("Keep original audio"), isOn: $a.retain)
      }
      Section {
        Toggle(s.t("Suggest similar entries after saving"), isOn: Binding(get: { a.suggestPast == true }, set: {
          a.suggestPast = $0
          s.save()
        }))
        Text(s.t("Only on this iPhone. Past text stays hidden until you open it.")).font(.footnote)
        Toggle(s.t("Show public feed"), isOn: Binding(get: { a.hideFeed != true }, set: {
          a.hideFeed = !$0
          s.save()
        }))
        Toggle(s.t("Use on-device AI for questions"), isOn: Binding(get: { a.useModel == true }, set: {
          a.useModel = $0
          s.save()
        }))
      } footer: {
        Text(s.t("When available, AI can choose a question from rating counts. Off by default. Your entries stay on this iPhone."))
      }
      if !s.demo {
        Section {
          Toggle(s.t("Sunday reminder · 18:00"), isOn: Binding(get: { a.remind }, set: reminder))
          Toggle(
            s.t("Device lock"),
            isOn: Binding(
              get: { a.lock },
              set: { value in
                Task {
                  do {
                    if try await LAContext().evaluatePolicy(
                      .deviceOwnerAuthentication, localizedReason: s.t("Unlock theinner"))
                    {
                      a.lock = value
                      s.save()
                    }
                  } catch { self.error = true }
                }
              }))
        }
        Section {
          NavigationLink { BackupScreen() } label: {
            Label(s.t("Backup and restore"), systemImage: "externaldrive")
          }.accessibilityIdentifier("backupSettings")
          Button(s.t("Export all · JSON")) { export(false) }
          Button(s.t("Export journal · Markdown")) { export(true) }
          Button(s.t("Explore demo")) { s.switchMode(true) }
          Remove(s.t("Delete all personal data")) { erase() }
        }
      }
      Section("theinner · " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")) {
        NavigationLink(s.t("Privacy policy")) {
          ScrollView { Text(s.t("Store privacy details")).padding().textSelection(.enabled) }
            .navigationTitle(s.t("Privacy policy"))
        }.accessibilityIdentifier("privacyPolicy")
        Text("tigran.alvandian@gmail.com").textSelection(.enabled)
        Text(s.t(privacy))
        Text(s.t("Stop collecting advice. Start testing it."))
      }
    }.navigationTitle(s.t("Settings"))
      .fileExporter(
        isPresented: $exporting, document: document, contentType: markdown ? .plainText : .json,
        defaultFilename: markdown ? "Journal.md" : "theinner.json"
      ) { result in
        if case .failure = result { error = true }
        document = nil
      }
      .alert(s.t("Could not complete the action. Check access and retry."), isPresented: $error) {
        Button("OK") {}
      }
  }
}
