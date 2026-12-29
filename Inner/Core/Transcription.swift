import AudioToolbox
import Foundation
import TinyASR

protocol TranscriptionService: Sendable {
  func transcribe(file: URL, language: String) async throws -> String
}

enum TranscriptionError: Error {
  case unavailable, invalidAudio, noSpeech, invalidResponse
}

enum TranscriptMerge {
  static func append(_ result: String, to text: String) -> String {
    let existing = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if existing.isEmpty { return result }
    if existing == result || existing.hasSuffix("\n\n" + result) { return text }
    return text + "\n\n" + result
  }
}

/// Serial execution bounds memory even when an earlier request is still cancelling.
actor TinyASRService: TranscriptionService {
  private struct Word: Decodable {
    let text: String
    let join: Bool?
  }

  private let resources: URL?
  init(resources: URL? = Bundle.main.resourceURL) {
    self.resources = resources
  }

  func transcribe(file: URL, language: String) async throws -> String {
    try Task.checkCancellation()
    guard ["en", "ru"].contains(language), let resources else {
      throw TranscriptionError.unavailable
    }
    guard FileManager.default.isReadableFile(atPath: file.path) else {
      throw TranscriptionError.invalidAudio
    }
    var input: ExtAudioFileRef?
    guard ExtAudioFileOpenURL(file as CFURL, &input) == noErr, let input else {
      throw TranscriptionError.invalidAudio
    }
    defer { ExtAudioFileDispose(input) }

    // Core Audio decodes AAC and resamples directly into one second of mono PCM.
    var format = AudioStreamBasicDescription(
      mSampleRate: 16_000, mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagsNativeFloatPacked,
      mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
      mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
    guard
      ExtAudioFileSetProperty(
        input, kExtAudioFileProperty_ClientDataFormat,
        UInt32(MemoryLayout.size(ofValue: format)), &format) == noErr
    else {
      throw TranscriptionError.invalidAudio
    }

    let recognizer = resources.appending(path: "en-ru-uk.tzf")
    let detector = resources.appending(path: "silero_vad.onnx")
    guard FileManager.default.isReadableFile(atPath: recognizer.path),
          FileManager.default.isReadableFile(atPath: detector.path) else {
      throw TranscriptionError.unavailable
    }
    var error = [CChar](repeating: 0, count: 512)
    guard let model = tinyasr_load_file(recognizer.path, detector.path, &error, 512) else {
      throw TranscriptionError.unavailable
    }
    defer { tinyasr_free(model) }
    try Task.checkCancellation()
    let decoder = JSONDecoder()
    var transcript = ""
    // Flush independent windows to avoid losing the tail of continuous speech.
    // Reuse the weights and keep at most 15 seconds of PCM between reads.
    func recognize(_ samples: ArraySlice<Float>) throws {
      guard !samples.isEmpty else { return }
      try Task.checkCancellation()
      guard let session = tinyasr_file_new(model, language, 2, &error, 512) else {
        throw TranscriptionError.unavailable
      }
      defer { tinyasr_file_free(session) }
      samples.withUnsafeBufferPointer {
        tinyasr_file_push(session, $0.baseAddress, $0.count)
      }
      tinyasr_file_finish(session)
      while true {
        try Task.checkCancellation()
        guard let json = tinyasr_file_next(session) else { break }
        let data = Data(bytes: json, count: strlen(json))
        let words = try decoder.decode([Word].self, from: data)
        for word in words {
          if !transcript.isEmpty && word.join != true { transcript.append(" ") }
          transcript.append(word.text)
        }
      }
    }

    var window = [Float]()
    let limit = 15 * 16_000
    window.reserveCapacity(limit)
    var samples = [Float](repeating: 0, count: 16_000)
    try samples.withUnsafeMutableBufferPointer { pcm in
      while true {
        try Task.checkCancellation()
        var frames = UInt32(min(pcm.count, limit - window.count))
        let buffer = AudioBuffer(
          mNumberChannels: 1, mDataByteSize: frames * 4, mData: pcm.baseAddress)
        var buffers = AudioBufferList(mNumberBuffers: 1, mBuffers: buffer)
        guard ExtAudioFileRead(input, &frames, &buffers) == noErr else {
          throw TranscriptionError.invalidAudio
        }
        if frames == 0 { break }
        window.append(contentsOf: pcm.prefix(Int(frames)))
        if window.count == limit {
          // Prefer the middle of a quiet 80 ms interval, retaining every sample.
          var cut = limit
          var best = Float.infinity
          for start in stride(from: 11 * 16_000, through: limit - 1280, by: 320) {
            let energy = window[start..<(start + 1280)].reduce(Float.zero) { $0 + $1 * $1 }
            if energy <= best {
              best = energy
              cut = start + 640
            }
          }
          try recognize(window.prefix(cut))
          window.removeFirst(cut)
        }
      }
    }
    try recognize(window[...])
    try Task.checkCancellation()
    transcript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !transcript.isEmpty else { throw TranscriptionError.noSpeech }
    return transcript
  }
}
