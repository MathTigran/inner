import CryptoKit
import SwiftData
import Foundation

enum BackupError: Error { case invalid, occupied, tooLarge }

extension JournalSnapshot {
  func media() throws -> [String] {
    guard userProfiles.count == 1, settings.count == 1,
          ["ru","en"].contains(settings[0].lang),
          Set(entries.map(\.id)).count == entries.count,
          Set(dailyCheckIns.map(\.day)).count == dailyCheckIns.count,
          dailyCheckIns.allSatisfy({ $0.values.count == 4 && $0.values.allSatisfy((1...5).contains) }),
          memories.allSatisfy({ (0..<10).contains($0.category) }),
          behavioralExperiments.allSatisfy({ (0..<4).contains($0.metric) && (1...366).contains($0.days) }),
          weekendPlans.allSatisfy({ $0.activities.allSatisfy { (0...3).contains($0.slot) } })
    else { throw BackupError.invalid }
    var files = [String]()
    for row in entries {
      if let clip = row.audio {
        guard clip.file == clip.id.uuidString + ".m4a" else { throw BackupError.invalid }
        files.append(clip.file)
      }
      if row.hasPhoto == true { files.append(row.id.uuidString + ".jpg") }
    }
    guard Set(files).count == files.count else { throw BackupError.invalid }
    return files
  }

  @MainActor func install(in store: Store, staging: URL) throws {
    let files = try media()
    let db = store.db
    try db.save()
    guard try store.emptyForRestore() else { throw BackupError.occupied }
    var installed = [URL]()
    do {
      // No suspension between checking the target and committing the transaction.
      for file in files {
        let target = store.folder.appending(path: file)
        try FileManager.default.moveItem(at: staging.appending(path: file), to: target)
        installed.append(target)
      }
      _ = userProfiles[0].restore(into: store.profile)
      _ = settings[0].restore(into: store.settings)
      store.settings.useModel = false
      for row in entries { db.insert(row.restore()) }
      for row in dailyCheckIns { db.insert(row.restore()) }
      for row in memories { db.insert(row.restore()) }
      for row in behavioralExperiments { db.insert(row.restore()) }
      for row in weeklyReports { db.insert(row.restore()) }
      for row in podcastEpisodes { db.insert(row.restore()) }
      for row in weekendPlans { db.insert(row.restore()) }
      for row in knowledgeItems { db.insert(row.restore()) }
      try db.save()
    } catch {
      db.rollback()
      for url in installed { try? FileManager.default.removeItem(at: url) }
      throw error
    }
  }
}

extension Store {
  func emptyForRestore() throws -> Bool {
    let p = profile
    guard !demo, !p.ready, !p.schedule, p.name.isEmpty, p.hobbies.isEmpty, p.work.isEmpty,
          p.favorites.isEmpty, p.relaxation.isEmpty, p.goals.isEmpty, p.pinnedGoalID == nil, p.pinnedGoalTitle == nil, p.challenges.isEmpty,
          p.interests.isEmpty else { return false }
    func empty<T: PersistentModel>(_ type: T.Type) throws -> Bool {
      var request = FetchDescriptor<T>()
      request.fetchLimit = 1
      return try db.fetch(request).isEmpty
    }
    return try empty(JournalEntry.self) && empty(DailyCheckIn.self) && empty(PersonalMemory.self)
      && empty(BehavioralExperiment.self) && empty(WeeklyReport.self) && empty(PodcastEpisode.self)
      && empty(WeekendPlan.self) && empty(KnowledgeItem.self)
  }
}

enum BackupFile {
  private static let magic = Data("THEINNER/1\n".utf8)
  private static let block = 512 * 1024
  private static let maxJSON = 32 * 1024 * 1024

  static func newCode() -> String {
    SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64EncodedString() }
  }
  static func key(_ code: String) throws -> SymmetricKey {
    guard let data = Data(base64Encoded: code.filter { !$0.isWhitespace }), data.count == 32
    else { throw BackupError.invalid }
    return SymmetricKey(data: data)
  }

  private static let prefix = "InnerTransfer-"

  // Call once at process launch, before any export or restore can start.
  static func sweepInterruptedTransfers(in directory: URL = .temporaryDirectory) {
    let fm = FileManager.default
    guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
    for url in items where url.lastPathComponent.hasPrefix(prefix) {
      guard UUID(uuidString: String(url.lastPathComponent.dropFirst(prefix.count))) != nil,
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
      try? fm.removeItem(at: url)
    }
  }

  static func workspace() throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: prefix + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
      attributes: [.protectionKey: FileProtectionType.complete])
    return folder
  }

  // Bind each encrypted record to the archive, attachment and chunk position.
  // Empty encrypted records mark end-of-file, including for the final attachment.
  static func write(_ snapshot: JournalSnapshot, from folder: URL, to url: URL, code: String) async throws {
    let names = try snapshot.media()
    let json = try JSONEncoder().encode(snapshot)
    guard json.count <= maxJSON else { throw BackupError.tooLarge }
    let key = try key(code)
    let header = magic + Data(UUID().uuidString.utf8)
    try header.write(to: url, options: [.withoutOverwriting, .completeFileProtection])
    let output = try FileHandle(forWritingTo: url)
    defer { try? output.close() }
    try output.seekToEnd()
    func put(_ data: Data, _ name: String, _ index: Int) throws {
      try Task.checkCancellation()
      let aad = header + Data("\(name)/\(index)".utf8)
      guard let record = try AES.GCM.seal(data, using: key, authenticating: aad).combined else { throw BackupError.invalid }
      var size = UInt32(record.count).bigEndian
      try output.write(contentsOf: withUnsafeBytes(of: &size) { Data($0) })
      try output.write(contentsOf: record)
    }
    try put(json, "manifest", 0)
    for name in names {
      let input = try FileHandle(forReadingFrom: folder.appending(path: name))
      defer { try? input.close() }
      var index = 0
      while let data = try input.read(upToCount: block), !data.isEmpty {
        try put(data, name, index)
        index += 1
      }
      guard index > 0 else { throw BackupError.invalid }
      try put(Data(), name, index)
    }
    try output.synchronize()
  }

  static func read(_ url: URL, into staging: URL, code: String) async throws -> JournalSnapshot {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    let key = try key(code)
    let input = try FileHandle(forReadingFrom: url)
    defer { try? input.close() }
    func exact(_ count: Int) throws -> Data {
      guard let data = try input.read(upToCount: count), data.count == count else { throw BackupError.invalid }
      return data
    }
    let header = try exact(magic.count + 36)
    guard header.starts(with: magic) else { throw BackupError.invalid }
    func get(_ name: String, _ index: Int, limit: Int) throws -> Data {
      try Task.checkCancellation()
      let size = try exact(4).reduce(0) { $0 * 256 + Int($1) }
      guard (28...(limit + 28)).contains(size) else { throw BackupError.invalid }
      let box = try AES.GCM.SealedBox(combined: exact(size))
      return try AES.GCM.open(box, using: key, authenticating: header + Data("\(name)/\(index)".utf8))
    }
    let snapshot = try JSONDecoder().decode(JournalSnapshot.self, from: get("manifest", 0, limit: maxJSON))
    for name in try snapshot.media() {
      let target = staging.appending(path: name)
      try Data().write(to: target, options: [.withoutOverwriting, .completeFileProtection])
      let output = try FileHandle(forWritingTo: target)
      defer { try? output.close() }
      var index = 0
      while true {
        let data = try get(name, index, limit: block)
        if data.isEmpty { break }
        try output.write(contentsOf: data)
        index += 1
      }
      guard index > 0 else { throw BackupError.invalid }
    }
    guard (try input.read(upToCount: 1) ?? Data()).isEmpty else { throw BackupError.invalid }
    return snapshot
  }
}
