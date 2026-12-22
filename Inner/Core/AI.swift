import Security
import SwiftData
import SwiftUI

enum Operation: String, Codable, CaseIterable {
  case analyze, questions, memories, daily, weekly, podcast, experiment, summary, translate
}
struct Answer: Codable {
  var summary: String
  var observation = ""
  var question = ""
  var memory = ""
  var category = 9
  var action = ""
  var danger = false
  func validate() throws -> Self {
    guard (0...9).contains(category), !summary.isEmpty,
      [summary, observation, question, memory, action].allSatisfy({ $0.count <= 8000 })
    else { throw URLError(.cannotParseResponse) }
    return self
  }
}
protocol AIService {
  func run(_ kind: Operation, _ text: String) async throws -> Answer
}
extension AIService {
  func analyze(_ text: String) async throws -> Answer { try await run(.analyze, text) }
  func questions(_ text: String) async throws -> Answer { try await run(.questions, text) }
  func memories(_ text: String) async throws -> Answer { try await run(.memories, text) }
  func daily(_ text: String) async throws -> Answer { try await run(.daily, text) }
  func weekly(_ text: String) async throws -> Answer { try await run(.weekly, text) }
  func podcast(_ text: String) async throws -> Answer { try await run(.podcast, text) }
  func experiment(_ text: String) async throws -> Answer { try await run(.experiment, text) }
  func summarize(_ text: String) async throws -> Answer { try await run(.summary, text) }
}
let dangerText =
  "If you may be in immediate danger, contact local emergency services now. Move somewhere safer and ask someone you trust to stay with you."
let walk = "Take a short walk after work"
let morning = "Leave your phone aside for 20 minutes after waking"
func needsSafetyResponse(_ text: String) -> Bool {
  [
    "suicid", "kill myself", "hurt myself", "self-harm", "immediate danger", "end my life",
    "убить себя", "самоубий", "покончить с собой", "навредить себе", "в опасности",
  ].contains(where: text.lowercased().contains)
}
struct MockAIService: AIService {
  let t: (String) -> String
  func run(_ kind: Operation, _ text: String) async throws -> Answer {
    if needsSafetyResponse(text) {
      return Answer(summary: t(dangerText), danger: true)
    }
    let work = ["work", "работ"].contains(where: text.lowercased().contains)
    let quote = String(text.prefix(180))
    let action = t(work ? walk : morning)
    var a = Answer(
      summary: quote,
      observation: t(
        work
          ? "You mentioned work. A transition may be worth exploring."
          : "Which part of this moment matters most to you?"),
      question: t("What would make tomorrow a little easier?"), memory: quote,
      category: work ? 2 : 9, action: action)
    switch kind {
    case .questions: a.summary = a.question
    case .daily, .experiment: a.summary = action
    case .weekly, .podcast: a.summary = text
    case .translate: throw URLError(.unsupportedURL)
    default: break
    }
    return a
  }
}
enum Credential {
  static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Inner.Proxy",
    kSecAttrAccount as String: "token",
  ]
  static func set(_ token: String) throws {
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw URLError(.userAuthenticationRequired)
    }
    if token.isEmpty { return }
    var q = query
    q[kSecValueData as String] = Data(token.utf8)
    q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
      throw URLError(.userAuthenticationRequired)
    }
  }
  static func get() -> String {
    var q = query
    q[kSecReturnData as String] = true
    var value: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess, let data = value as? Data
    else { return "" }
    return String(decoding: data, as: UTF8.self)
  }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
struct RemoteAIService: AIService {
  let endpoint: String
  let lang: String
  func run(_ kind: Operation, _ text: String) async throws -> Answer {
    guard let url = URL(string: endpoint), url.scheme == "https", url.host != nil else {
      throw URLError(.badURL)
    }
    var request = URLRequest(url: url, timeoutInterval: 35)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("Bearer " + Credential.get(), forHTTPHeaderField: "Authorization")
    request.httpBody = try JSONEncoder().encode([
      "operation": kind.rawValue, "text": String(text.prefix(8000)), "lang": lang,
    ])
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    for attempt in 0...1 {
      try Task.checkCancellation()
      let (data, response) = try await session.data(for: request)
      let code = (response as? HTTPURLResponse)?.statusCode
      if attempt == 0 && [502, 503, 504].contains(code ?? 0) {
        try await Task.sleep(for: .seconds(1))
        continue
      }
      guard code == 200 else { throw URLError(.badServerResponse) }
      return try JSONDecoder().decode(Answer.self, from: data).validate()
    }
    throw URLError(.timedOut)
  }
}
extension Store {
  var service: any AIService {
    if settings.cloud && !demo {
      return RemoteAIService(endpoint: settings.endpoint, lang: settings.lang)
    }
    return MockAIService(t: t)
  }
}
struct AIButton: View {
  @Environment(Store.self) var s
  let kind: Operation
  let input: String
  let receive: (Answer) -> Void
  @State private var running = false
  @State private var failed = false
  var body: some View {
    VStack(alignment: .leading) {
      if running {
        Button(s.t("Cancel")) { running = false }
      } else {
        Button(
          s.t(
            kind == .translate
              ? "Translate to app language" : kind == .summary ? "Summarize" : "Reflect")
        ) { running = true }
        Text(
          s.t(
            s.settings.cloud
              ? "Sends up to 8,000 characters to your proxy and OpenAI."
              : "Local demo · excerpt and prompts")
        ).font(.caption).foregroundStyle(.secondary)
      }
      if failed { Text(s.t("Request failed. Check connection and settings.")) }
    }.task(id: running) {
      guard running else { return }
      failed = false
      do {
        let result = try await s.service.run(kind, input)
        try Task.checkCancellation()
        receive(result)
      } catch { if !Task.isCancelled { failed = true } }
      if !Task.isCancelled { running = false }
    }
  }
}
struct Reflect: View {
  @Environment(Store.self) var s
  let j: JournalEntry
  var body: some View {
    if let r = j.reflection {
      VStack(alignment: .leading, spacing: 12) {
        Text(s.t(r.local ? "Local demo" : "AI reflection")).font(.headline)
        if r.danger {
          Text(s.t(dangerText))
        } else {
          Text(r.summary)
          Text(r.observation)
          Text(r.question).bold()
          if !r.action.isEmpty { NavigationLink(r.action) { ExperimentForm(title: r.action) } }
        }
      }.tile(.lilac)
    } else {
      AIButton(kind: .analyze, input: j.bodyText) { a in
        let r = AIReflection()
        r.local = !s.settings.cloud
        r.danger = a.danger
        r.summary = a.summary
        r.observation = a.observation
        r.question = a.question
        r.action = a.action
        j.reflection = r
        if !a.danger && !a.memory.isEmpty {
          let m = PersonalMemory()
          m.statement = a.memory
          m.category = a.category
          m.sources = [j.id]
          s.db.insert(m)
        }
        s.save()
      }
    }
  }
}
