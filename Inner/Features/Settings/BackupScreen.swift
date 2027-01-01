import SwiftUI
import UniformTypeIdentifiers

private struct SaveBackup: UIViewControllerRepresentable {
  let url: URL
  let done: (Bool) -> Void
  final class Coordinator: NSObject, UIDocumentPickerDelegate {
    let finish: (Bool) -> Void
    init(_ finish: @escaping (Bool) -> Void) { self.finish = finish }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
      finish(!urls.isEmpty)
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(false) }
  }
  func makeCoordinator() -> Coordinator { Coordinator(done) }
  func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
    let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    picker.delegate = context.coordinator
    return picker
  }
  func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

struct BackupScreen: View {
  @Environment(Store.self) private var s
  @Environment(\.scenePhase) private var phase
  @State private var code = ""
  @State private var restoreKey = ""
  @State private var status = ""
  @State private var busy = false
  @State private var exporting = false
  @State private var importing = false
  @State private var confirm = false
  @State private var output: URL?
  @State private var selected: URL?
  @State private var acknowledged = false
  @State private var copied = false

  var body: some View {
    Form {
      Section {
        Label(s.t("Your journal, photos, recordings and history"), systemImage: "lock.shield")
          .font(.headline)
        Text(s.t("Each copy needs its own recovery key. Keep it separately. We cannot replace it."))
        if code.isEmpty {
          Button(s.t("Create recovery key")) {
            code = BackupFile.newCode()
            acknowledged = false
            copied = false
            status = ""
          }.accessibilityIdentifier("createKey")
        } else {
          Text(verbatim: code).font(.system(.body, design: .monospaced)).privacySensitive()
          Button(s.t(copied ? "Copied for 2 minutes" : "Copy recovery key")) {
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: code]],
              options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
            copied = true
          }
          Toggle(s.t("I saved the key separately"), isOn: $acknowledged)
          Button(s.t("Save encrypted copy to Files")) {
            Task { await export() }
          }.disabled(!acknowledged)
        }
      } footer: {
        Text(s.t("The copy includes drafts. Files saved outside the app stay there after you delete your journal."))
      }
      Section {
        SecureField(s.t("Recovery key"), text: $restoreKey).textInputAutocapitalization(.never)
          .autocorrectionDisabled().accessibilityIdentifier("restoreKey")
        Button(s.t("Choose a backup")) { importing = true }
          .disabled((try? BackupFile.key(restoreKey)) == nil)
      } header: {
        Text(s.t("Restore on this iPhone"))
      } footer: {
        Text(s.t("Only an empty journal with a blank profile can be restored. Reminders, AI and public posts are not transferred. Device lock stays unchanged."))
      }
    }
    .navigationTitle(s.t("Backup and restore")).navigationBarTitleDisplayMode(.inline)
    .disabled(busy).navigationBarBackButtonHidden(busy)
    .overlay {
      if busy { ProgressView().padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)) }
      if phase != .active { Color.paper.ignoresSafeArea() }
    }
    .sheet(isPresented: $exporting, onDismiss: cleanup) {
      if let output {
        SaveBackup(url: output) { ok in
          exporting = false
          status = ok ? "Backup saved. Keep the matching key." : "Export cancelled"
          if ok { code = "" }
        }
      }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
      switch result {
      case .success(let url): selected = url; confirm = true
      case .failure: status = "Could not open this file."
      }
    }
    .confirmationDialog(s.t("Restore this backup on this iPhone?"), isPresented: $confirm, titleVisibility: .visible) {
      Button(s.t("Restore")) { if let selected { Task { await restore(selected) } } }
      Button(s.t("Cancel"), role: .cancel) { selected = nil }
    }
    .alert(s.t(status), isPresented: Binding(get: { !status.isEmpty }, set: { if !$0 { status = "" } })) {
      Button("OK") {}
    }
  }

  private func cleanup() {
    if let output { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
    output = nil
  }

  @MainActor private func export() async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      try s.db.save()
      let snapshot = try JournalSnapshot(s.db)
      let url = try BackupFile.workspace().appending(path: "TheInner-" + Date().key + ".inner")
      output = url
      try await BackupFile.write(snapshot, from: s.folder, to: url, code: code)
      guard !s.locking else { cleanup(); return }
      exporting = true
    } catch {
      cleanup()
      status = "Backup failed. Check storage and attachments."
    }
  }

  @MainActor private func restore(_ url: URL) async {
    guard !busy else { return }
    busy = true
    defer { busy = false; selected = nil }
    do {
      guard try s.emptyForRestore() else { throw BackupError.occupied }
      let staging = try BackupFile.workspace()
      defer { try? FileManager.default.removeItem(at: staging) }
      let snapshot = try await BackupFile.read(url, into: staging, code: restoreKey)
      guard !s.locking else { return }
      try snapshot.install(in: s, staging: staging)
      restoreKey = ""
      status = "Journal restored. Re-enable any reminders you need."
    } catch BackupError.occupied {
      status = "This journal already contains data. Nothing was replaced."
    } catch {
      status = "Restore failed. Check the key, file and available storage."
    }
  }
}
