import SwiftData
import SwiftUI

extension Color {
  static func adaptive(_ light: Int, _ dark: Int) -> Color {
    Color(
      uiColor: UIColor { traits in
        let n = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(
          red: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255,
          blue: CGFloat(n & 255) / 255, alpha: 1)
      })
  }
  static let paper = adaptive(0xF7F7F2, 0x111713)
  static let panel = adaptive(0xffffff, 0x1B241E)
  static let ink = adaptive(0x202923, 0xF1F4F0)
  static let pine = adaptive(0x527D65, 0xA0CEAE)
  static let mintWash = adaptive(0xDFEDE3, 0x203F32)
  static let lilac = adaptive(0xE9E5F5, 0x37324A)
  static let apricot = adaptive(0xF7E5D6, 0x463429)
}
extension View {
  func tile(_ color: Color = .panel) -> some View {
    frame(maxWidth: .infinity, alignment: .leading).padding(20).background(
      color, in: RoundedRectangle(cornerRadius: 24)
    ).shadow(color: .black.opacity(0.025), radius: 8, y: 4)
  }
  func primaryAction() -> some View {
    font(.headline).buttonStyle(.borderedProminent).controlSize(.large).buttonBorderShape(.capsule)
      .tint(Color(red: 0.26, green: 0.43, blue: 0.33)).foregroundStyle(.white)
  }
}
struct Page<Content: View>: View {
  @ViewBuilder var content: () -> Content
  var body: some View {
    ScrollView { LazyVStack(alignment: .leading, spacing: 22, content: content).padding(20) }
      .background(Color.paper).scrollDismissesKeyboard(.interactively)
  }
}
struct Bloom: View {
  @Environment(\.accessibilityReduceMotion) var reduce
  @State private var open = false
  var body: some View {
    ZStack {
      ForEach(0..<8, id: \.self) { i in
        Ellipse().fill(Color.pine.opacity(0.12)).overlay(
          Ellipse().stroke(Color.pine.opacity(0.32), lineWidth: 1)
        )
        .scaleEffect(x: 0.48, y: 0.79).offset(y: -20).rotationEffect(.degrees(Double(i) * 45))
      }
      Circle().fill(Color.apricot).frame(width: 45)
    }.aspectRatio(1, contentMode: .fit).scaleEffect(open ? 1 : 0.88)
      .onAppear {
        if !reduce { withAnimation(.easeInOut(duration: 4).repeatForever()) { open = true } }
      }.accessibilityHidden(true)
  }
}
struct Remove: View {
  var title: String
  var action: () -> Void
  @State private var ask = false
  init(_ title: String, _ action: @escaping () -> Void) {
    self.title = title
    self.action = action
  }
  var body: some View {
    Button(role: .destructive) {
      ask = true
    } label: {
      Label(title, systemImage: "trash")
    }
    .confirmationDialog(title, isPresented: $ask, titleVisibility: .visible) {
      Button(title, role: .destructive, action: action)
    }
  }
}
