import LocalAuthentication
import UserNotifications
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
  var lastJournalSave: UUID?
  var message: String?
  var interruptedCapture: InterruptedCapture?
  var locking = false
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
       transcription: any TranscriptionService = LocalTranscriber()) throws {
    self.transcription = demo ? LocalTranscriber() : transcription
    self.demo = demo
    // Only UI tests can request a private, persistent fixture across process launches.
    var fixture: UUID?
    #if DEBUG
    if temporary && !demo, let id = ProcessInfo.processInfo.environment["INNER_FIXTURE"] {
      fixture = UUID(uuidString: id)
    }
    #endif
    let memory = demo || (temporary && fixture == nil)
    let storage = fixture.map { "Test-" + $0.uuidString } ?? (demo ? "Sample" : temporary ? "Test" : "Private")
    let dir = URL.applicationSupportDirectory.appending(
      path: storage)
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
    #if DEBUG
    if fixture != nil, ProcessInfo.processInfo.environment["INNER_SIX_WRITING_DAYS"] == "1",
       try context.fetchCount(FetchDescriptor<JournalEntry>()) == 0 {
      for offset in 1...6 {
        let entry = JournalEntry()
        entry.created = Date().midnight.adding(days: -offset)
        entry.bodyText = "Garden"
        entry.draft = false
        context.insert(entry)
      }
    }
    #endif
    try context.save()
  }
}
@main struct InnerApp: App {
  init() {
    BackupFile.sweepInterruptedTransfers()
    PrivateVentFiles.cleanUpOnce()
    UNUserNotificationCenter.current().delegate = DecisionNotification.shared
  }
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
        .deviceOwnerAuthentication, localizedReason: store?.t("Unlock theinner") ?? "theinner")
      busy = false
      if ok == true && phase != .background { store?.locking = false; locked = false }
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
            Button(s.t("Unlock theinner"), action: unlock).primaryAction().onAppear { unlock() }
          } else {
            Tabs()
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
          store?.lastJournalSave = nil
          store?.save()
          if store?.settings.lock == true { store?.locking = true; locked = true }
        }
      }
      .privacySensitive()
      .overlay {
        if phase != .active {
          Color.paper.ignoresSafeArea().overlay(Image(systemName: "lock").font(.largeTitle))
        }
      }
  }
}
struct Tabs: View {
  private enum Tab: Hashable { case journal, discover, capture, experiments, feed }
  @State private var activeTab: Tab = .capture
  @Environment(Store.self) var s
  @State private var route = DecisionNotification.route
  @State private var selected: JournalEntry?
  @State private var restored: InterruptedCapture?
  private func openReminder() {
    guard let id = route.id, !s.demo, restored == nil, s.interruptedCapture == nil else { return }
    route.id = nil
    let fetch = FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == id })
    if let item = try? s.db.fetch(fetch).first, item.isDecision, item.completedOn == nil, item.pausedOn == nil { selected = item }
  }
  var body: some View {
    TabView(selection: $activeTab) {
      NavigationStack { Journal() }
        .tabItem { Label(s.t("Journal"), systemImage: "book.closed") }.tag(Tab.journal)
      NavigationStack { DiscoverView() }
        .tabItem { Label(s.t("Discover"), systemImage: "chart.xyaxis.line") }.tag(Tab.discover)
      NavigationStack {
        if s.profile.ready { Today() } else { Welcome() }
      }.tabItem { Label(s.t("Capture"), systemImage: "square.and.pencil") }.tag(Tab.capture)
      NavigationStack { DecisionList() }
        .tabItem { Label(s.t("Experiments"), systemImage: "leaf") }.tag(Tab.experiments)
      if s.settings.hideFeed != true {
        NavigationStack { CommunityView() }
          .tabItem { Label(s.t("Feed"), systemImage: "bubble.left.and.bubble.right") }.tag(Tab.feed)
      }
    }.onAppear {
      if let draft = s.interruptedCapture {
        restored = draft
        s.interruptedCapture = nil
      } else { openReminder() }
    }.onChange(of: route.id) { _, _ in openReminder() }
    .sheet(item: $restored, onDismiss: openReminder) { draft in
      PrivateVentSheet(parent: draft.parent, asDecision: draft.direct, restoring: draft)
    }.sheet(item: $selected) { item in
      NavigationStack {
        EntryDetail(j: item).toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(s.t("Close")) { selected = nil } }
        }
      }
    }
  }
}
