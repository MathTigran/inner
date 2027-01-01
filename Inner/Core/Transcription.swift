import AudioToolbox
import Foundation
import Speech
typealias LocalTranscriber = DeviceSpeech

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


struct DeviceSpeech: TranscriptionService {
  func transcribe(file: URL, language: String) async throws -> String {
    try Task.checkCancellation()
    guard file.isFileURL, FileManager.default.isReadableFile(atPath: file.path) else {
      throw TranscriptionError.invalidAudio
    }
    guard ["ru","en"].contains(language),
          let engine = SFSpeechRecognizer(locale: Locale(identifier: language == "ru" ? "ru-RU" : "en-US")),
          engine.supportsOnDeviceRecognition else { throw TranscriptionError.unavailable }
    let status = await withCheckedContinuation { continuation in
      SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
    }
    try Task.checkCancellation()
    guard status == .authorized, engine.supportsOnDeviceRecognition else {
      throw TranscriptionError.unavailable
    }
    let request = SFSpeechURLRecognitionRequest(url: file)
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = false
    let stream = AsyncThrowingStream<String, Error> { continuation in
      let task = engine.recognitionTask(with: request) { result, error in
        if let result, result.isFinal {
          if let text = result.bestTranscription.formattedString.cleaned {
            continuation.yield(text)
            continuation.finish()
          } else { continuation.finish(throwing: TranscriptionError.noSpeech) }
        } else if let error { continuation.finish(throwing: error) }
      }
      let timeout = Task {
        do { try await Task.sleep(for: .seconds(90)) } catch { return }
        continuation.finish(throwing: TranscriptionError.unavailable)
      }
      continuation.onTermination = { _ in
        timeout.cancel()
        task.cancel()
        _ = engine
      }
    }
    for try await text in stream {
      try Task.checkCancellation()
      return text
    }
    try Task.checkCancellation()
    throw TranscriptionError.noSpeech
  }
}
