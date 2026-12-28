import LocalAuthentication
import SwiftData
import SwiftUI

@MainActor @Observable final class Store {
  let container: ModelContainer
  var db: ModelContext { container.mainContext }
  let profile: UserProfile
  let settings: AppSettings
  let demo: Bool
  let folder: URL
  let transcription: any TranscriptionService
  var message: String?
  var switchMode: (Bool) -> Void = { _ in }
  var locale: Locale { Locale(identifier: settings.lang == "ru" ? "ru_RU" : "en_US") }
  func t(_ key: String) -> String {
    guard let path = Bundle.main.path(forResource: settings.lang, ofType: "lproj") else {
      return key
    }
    return Bundle(path: path)?.localizedString(forKey: key, value: key, table: nil) ?? key
  }
  func date(_ d: Date) -> String { d.formatted(.dateTime.weekday().month().day().locale(locale)) }
  func save() { do { try db.save() } catch { message = t("Could not save. Please retry.") } }
  init(demo: Bool = false, temporary: Bool = false,
       transcription: any TranscriptionService = TinyASRService()) throws {
    self.transcription = demo ? TinyASRService() : transcription
    self.demo = demo
    let memory = demo || temporary
    let dir = URL.applicationSupportDirectory.appending(
      path: demo ? "Sample" : temporary ? "Test" : "Private")
    folder = dir
    let fm = FileManager.default
    if memory && fm.fileExists(atPath: dir.path) { try fm.removeItem(at: dir) }
    try fm.createDirectory(
      at: dir, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.complete])
    var location = dir
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try location.setResourceValues(flags)
    for url in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
    where url.pathExtension == "caf" { try fm.removeItem(at: url) }
    let config =
      memory
      ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
      : ModelConfiguration(
        schema: schema, url: dir.appending(path: "Inner.store"), cloudKitDatabase: .none)
    let c = try ModelContainer(for: schema, configurations: [config])
    container = c
    let context = c.mainContext
    let p = try context.fetch(FetchDescriptor<UserProfile>()).first ?? UserProfile()
    let a = try context.fetch(FetchDescriptor<AppSettings>()).first ?? AppSettings()
    profile = p
    settings = a
    if !memory && (a.cloud || !a.endpoint.isEmpty) {
      try? Credential.set("")
      a.cloud = false
      a.endpoint = ""
    }
    if p.modelContext == nil { context.insert(p) }
    if a.modelContext == nil { context.insert(a) }
    if demo { seed() }
    try context.save()
  }
}
@main struct InnerApp: App {
  var body: some Scene { WindowGroup { Root() } }
}
struct Root: View {
  @Environment(\.scenePhase) var phase
  @State private var store: Store?
  @State private var failed = false
  @State private var locked = true
  @State private var busy = false
  var args: [String] { ProcessInfo.processInfo.arguments }
  func load(_ demo: Bool) {
    do {
      if let current = store, current.demo && !demo {
        try FileManager.default.removeItem(at: current.folder)
      }
      let next = try Store(demo: demo, temporary: args.contains("-isolated"))
      store?.switchMode = { _ in }
      next.switchMode = load
      store = next
      locked = next.settings.lock
      failed = false
    } catch { failed = true }
  }
  func unlock() {
    guard !busy else { return }
    busy = true
    Task {
      let ok = try? await LAContext().evaluatePolicy(
        .deviceOwnerAuthentication, localizedReason: store?.t("Unlock Inner") ?? "Inner")
      busy = false
      if ok == true { locked = false }
    }
  }
  var body: some View {
    Group {
      if failed {
        Button("Retry / Повторить") { load(false) }
      } else if let s = store {
        VStack(spacing: 0) {
          if s.demo {
            Button(s.t("Demo data · Exit")) { load(false) }.font(.footnote.bold()).padding(8).frame(
              maxWidth: .infinity
            ).background(Color.apricot)
          }
          if locked {
            Button(s.t("Unlock Inner"), action: unlock).primaryAction().onAppear { unlock() }
          } else if s.profile.ready {
            Tabs()
          } else {
            Welcome()
          }
        }
        .environment(s).environment(\.locale, s.locale).modelContainer(s.container).id(
          ObjectIdentifier(s)
        )
        .preferredColorScheme(s.settings.theme == 0 ? nil : s.settings.theme == 1 ? .light : .dark)
        .alert(
          s.message ?? "",
          isPresented: Binding(get: { s.message != nil }, set: { if !$0 { s.message = nil } })
        ) { Button("OK") { s.message = nil } }
      } else {
        ProgressView().onAppear { load(args.contains("-demo")) }
      }
    }.tint(.pine)
      .onChange(of: phase) { _, value in
        if value == .background {
          store?.save()
          if store?.settings.lock == true { locked = true }
        }
      }
      .privacySensitive()
      .overlay {
        if phase != .active && store?.settings.lock == true {
          Color.paper.ignoresSafeArea().overlay(Image(systemName: "lock").font(.largeTitle))
        }
      }
  }
}
struct Tabs: View {
  @Environment(Store.self) var s
  @State private var selection = 0
  var body: some View {
    TabView(selection: $selection) {
      NavigationStack { Today() }.tabItem { Label(s.t("Today"), systemImage: "sun.max") }.tag(0)
      NavigationStack { Journal() }.tabItem { Label(s.t("Journal"), systemImage: "book.closed") }
        .tag(1)
      NavigationStack { Insights() }.tabItem {
        Label(s.t("Insights"), systemImage: "chart.xyaxis.line")
      }.tag(2)
      NavigationStack { Library() }.tabItem { Label(s.t("Library"), systemImage: "books.vertical") }
        .tag(3)
      NavigationStack { CommunityView() }.tabItem { Label(s.t("Vent"), systemImage: "bubble.left.and.bubble.right") }.tag(4)
    }.onAppear { selection = Int(ProcessInfo.processInfo.environment["INNER_TAB"] ?? "") ?? 0 }
  }
}
