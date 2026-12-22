import AVFoundation
import SwiftData
import SwiftUI

struct Player: View {
  @Environment(Store.self) var s
  let file: URL
  @State private var player: AVAudioPlayer?
  @State private var playing = false
  @State private var failed = false
  @State private var time = 0.0
  @State private var speed: Float = 1
  func seek(_ value: Double) {
    time = min(player?.duration ?? 0, max(0, value))
    player?.currentTime = time
  }
  func play() {
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .spokenAudio)
      try session.setActive(true)
      if player == nil {
        player = try AVAudioPlayer(contentsOf: file)
        player?.enableRate = true
      }
      if time >= player?.duration ?? 0 { seek(0) }
      player?.rate = speed
      playing = player?.play() == true
      failed = !playing
    } catch { failed = true }
  }
  var body: some View {
    VStack(spacing: 16) {
      if let player {
        Slider(value: Binding(get: { time }, set: seek), in: 0...max(0.1, player.duration))
          .accessibilityLabel(s.t("Progress"))
        HStack {
          Text(clock(time))
          Spacer()
          Text(clock(player.duration))
        }.font(.caption.monospacedDigit())
      }
      HStack(spacing: 22) {
        if player != nil {
          Button {
            seek(time - 15)
          } label: {
            Image(systemName: "gobackward.15")
          }
        }
        Button {
          if playing {
            player?.pause()
            playing = false
          } else {
            play()
          }
        } label: {
          Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(
            .system(size: 54))
        }.accessibilityIdentifier("play").accessibilityLabel(s.t(playing ? "Pause" : "Play"))
        if player != nil {
          Button {
            seek(time + 15)
          } label: {
            Image(systemName: "goforward.15")
          }
          Menu(String(format: "%g×", speed)) {
            ForEach([Float(0.75), 1, 1.25, 1.5], id: \.self) { v in
              Button(String(format: "%g×", v)) {
                speed = v
                player?.rate = v
              }
            }
          }
        }
      }.font(.title2)
      if failed { Text(s.t("Recording unavailable.")) }
    }.frame(maxWidth: .infinity).tile()
      .task(id: playing) {
        while playing && !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(300))
          if let player {
            time = player.currentTime
            if !player.isPlaying { playing = false }
          }
        }
      }.onDisappear {
        player?.stop()
        player = nil
        playing = false
        try? AVAudioSession.sharedInstance().setActive(false)
      }
  }
}
