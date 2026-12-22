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
  @State private var token = ""
  @State private var endpoint = ""
  @State private var error = false
  func export(_ md: Bool) {
    do {
      markdown = md
      if md {
        let text = s.db.all(JournalEntry.self).sorted { $0.created > $1.created }.map {
          "## " + $0.created.ISO8601Format() + "\n\n" + $0.prompt + "\n\n" + $0.bodyText + "\n\n"
            + $0.tags.joined(separator: ", ")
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
        message.title = "Inner"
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
      where ["m4a", "caf"].contains(url.pathExtension) { try fm.removeItem(at: url) }
      try Credential.set("")
      let center = UNUserNotificationCenter.current()
      center.removeAllPendingNotificationRequests()
      center.removeAllDeliveredNotifications()
      try s.db.erase()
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
        NavigationLink(s.t("My User Manual")) { Page { Manual() } }
        Picker(s.t("Appearance"), selection: $a.theme) {
          Text(s.t("System")).tag(0)
          Text(s.t("Light")).tag(1)
          Text(s.t("Dark")).tag(2)
        }
        Toggle(s.t("Keep original audio"), isOn: $a.retain)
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
                      .deviceOwnerAuthentication, localizedReason: s.t("Unlock Inner"))
                    {
                      a.lock = value
                      s.save()
                    }
                  } catch { self.error = true }
                }
              }))
        }
        Section(s.t("Cloud AI")) {
          Text(
            s.t(
              "Only when you request a reflection, summary or translation, the selected text goes to your HTTPS proxy and OpenAI. Audio stays local."
            )
          ).font(.footnote)
          if !a.cloud {
            TextField("https://…/reflect", text: $endpoint).textInputAutocapitalization(.never)
              .autocorrectionDisabled()
            SecureField(s.t("Proxy token"), text: $token)
          }
          Toggle(
            s.t("Allow cloud processing"),
            isOn: Binding(
              get: { a.cloud },
              set: { value in
                do {
                  try Credential.set(value ? token : "")
                  a.endpoint = endpoint
                  a.cloud = value
                  token = ""
                  s.save()
                } catch { self.error = true }
              })
          ).disabled(
            !a.cloud
              && (token.isEmpty || URL(string: endpoint)?.scheme != "https"
                || URL(string: endpoint)?.host == nil)
          )
        }
        Section {
          Button(s.t("Export all · JSON")) { export(false) }
          Button(s.t("Export journal · Markdown")) { export(true) }
          Button(s.t("Explore demo")) { s.switchMode(true) }
          Remove(s.t("Delete all personal data")) { erase() }
        }
      }
      Section("Inner · 1.0") {
        Text(s.t(privacy))
        Text(s.t("Understand yourself better every week."))
      }
    }.navigationTitle(s.t("Settings")).onAppear { endpoint = a.endpoint }
      .fileExporter(
        isPresented: $exporting, document: document, contentType: markdown ? .plainText : .json,
        defaultFilename: markdown ? "Journal.md" : "Inner.json"
      ) { result in
        if case .failure = result { error = true }
        document = nil
      }
      .alert(s.t("Could not complete the action. Check access and retry."), isPresented: $error) {
        Button("OK") {}
      }
  }
}
