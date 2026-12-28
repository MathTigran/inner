import SwiftUI

struct TranscriptPanel: View {
  @Environment(Store.self) private var store
  @Binding var running: Bool
  @Binding var language: String
  let message: String

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Picker(store.t("Recording language"), selection: $language) {
        Text("English").tag("en")
        Text("Русский").tag("ru")
      }.pickerStyle(.segmented).disabled(running)
      if running {
        HStack {
          ProgressView(store.t("Transcribing…"))
          Spacer()
          Button(store.t("Cancel")) { running = false }
        }
      } else {
        Button {
          running = true
        } label: {
          Label(store.t("Transcribe"), systemImage: "text.quote")
        }.primaryAction().accessibilityIdentifier("transcribe")
      }
      Text(store.t("TinyASR · On this device"))
        .font(.footnote).foregroundStyle(.secondary)
      if !message.isEmpty { Text(store.t(message)).font(.subheadline) }
    }
  }
}
