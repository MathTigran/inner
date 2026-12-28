import Foundation

@main struct Check {
  static func main() async throws {
    let service = TinyASRService(
      resources: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(
        path: "Inner/Resources/ASR"))
    func audio(_ file: String) -> URL {
      URL(fileURLWithPath: CommandLine.arguments[1] + "/" + file + ".m4a")
    }
    for code in ["en", "ru"] {
      let value = try await service.transcribe(file: audio("speech-" + code), language: code)
      precondition(value.lowercased().contains(code == "ru" ? "парке" : "park"))
      let combined = TranscriptMerge.append(value, to: "Draft")
      precondition(
        TranscriptMerge.append(value, to: combined) == combined && combined.hasPrefix("Draft\n\n"))
      print(code, "ok")
    }
    do {
      _ = try await service.transcribe(file: audio("silence"), language: "ru")
      fatalError("silence")
    } catch TranscriptionError.noSpeech { print("silence ok") }
    do {
      _ = try await service.transcribe(file: audio("missing"), language: "en")
      fatalError("missing")
    } catch TranscriptionError.invalidAudio { print("missing ok") }
    let long = audio("long")
    let task = Task { try await service.transcribe(file: long, language: "en") }
    try await Task.sleep(nanoseconds: 100_000_000)
    task.cancel()
    do {
      _ = try await task.value
      fatalError("cancel")
    } catch is CancellationError { print("cancel ok") }
    let result = try await service.transcribe(file: long, language: "en")
    precondition(result.lowercased().components(separatedBy: "park").count == 19)
    print("18 repetitions ok")
    let story = try await service.transcribe(file: audio("speech-story"), language: "en")
      .lowercased()
    precondition(["library", "tea", "mountains"].allSatisfy { story.contains($0) })
    print("story ok")
  }
}
