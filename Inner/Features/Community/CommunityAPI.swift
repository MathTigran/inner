import Foundation
import Security
import Network

// Existing community servers accept only "discussion". A visible heading
// keeps the author's request readable on older clients as well.
enum ReplyPreference: String, CaseIterable {
  case discussion = "Open discussion"
  case listen = "Just venting"
  case advice = "Advice welcome"

  var hint: String {
    switch self {
    case .listen: return "They just want to be heard. Acknowledge how they feel without offering advice."
    case .advice: return "Advice is welcome. Share what helped you in a similar situation."
    case .discussion: return ""
    }
  }

  func message(_ draft: String, title: String) -> String {
    let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard self != .discussion, !body.isEmpty else { return body }
    return "[\(title)]\n\n" + body
  }

  // Keep recognizing these published headings even if the UI wording changes.
  static func split(_ text: String) -> (preference: Self, body: String) {
    for (heading, preference) in [
      ("Just venting", Self.listen), ("Просто выговориться", Self.listen),
      ("Advice welcome", Self.advice), ("Буду рад совету", Self.advice),
    ] {
      let prefix = "[\(heading)]\n\n"
      if text.hasPrefix(prefix), text.count > prefix.count {
        return (preference, String(text.dropFirst(prefix.count)))
      }
    }
    return (.discussion, text)
  }
}

struct CommunityPost: Decodable, Identifiable {
  let id: String
  let text: String
  let intent: String
  let owned: Bool
  let pending: Bool
  let replyTo: String?
  let replyCount: Int
}

private final class CommunityRedirectPolicy: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask,
                  willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                  completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

enum FeedSubmissionError: String, Error {
  case contact, conduct, spam, format, check_unavailable
  case limited

  var message: String {
    switch self {
    case .contact: return "Remove links, contact details or long numbers before posting."
    case .conduct: return "Please rephrase without threats or insults."
    case .spam: return "Remove requests for money, codes or promotional offers."
    case .format: return "Use visible text without hidden characters."
    case .check_unavailable: return "We couldn’t check your comment. It was not posted. Try again."
    case .limited: return "Too many requests. Wait a minute before trying again."
    }
  }
}

struct CommunityAPI {
  let base: URL
  static var endpoint: URL {
    #if targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("-local-feed") {
      return URL(string: "http://127.0.0.1:18742")!
    }
    #endif
    return URL(string: "https://theinner.online/api/community")!
  }
  func block(_ id: String) async throws {
    var request = URLRequest(url: items(nil).appending(component: id).appending(path: "block"))
    request.httpMethod = "POST"
    _ = try await send(request)
  }
  func erasePosts() async throws {
    var request = URLRequest(url: base.appending(path: "me"))
    request.httpMethod = "DELETE"
    _ = try await send(request)
  }
  func verifyService() async throws {
    struct Health: Decodable { let service: String; let review: String }
    let (data,response) = try await Self.session.data(from: base.appending(path:"health"))
    guard (response as? HTTPURLResponse)?.statusCode == 200,
          let info = try? JSONDecoder().decode(Health.self, from: data),
          info.service == "community", info.review == "required" else { throw URLError(.badServerResponse) }
  }

  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpAdditionalHeaders = ["User-Agent": "TheInner/Feed"]
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.urlCache = nil
    configuration.timeoutIntervalForRequest = 20
    return URLSession(configuration: configuration, delegate: CommunityRedirectPolicy(), delegateQueue: nil)
  }()

  static func validURL(_ raw: String) -> URL? {
    guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
          url.scheme?.lowercased() == "https", !(url.host ?? "").isEmpty,
          url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
    return url
  }

  // Scope the anonymous ownership credential to this exact community endpoint.
  private func ownerKey() throws -> String {
    let identity: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "Inner.Community",
      kSecAttrAccount as String: base.absoluteString
    ]
    var query = identity
    query[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data {
      return String(decoding: data, as: UTF8.self)
    }
    guard status == errSecItemNotFound else { throw URLError(.userAuthenticationRequired) }
    let key = UUID().uuidString + UUID().uuidString
    var record = identity
    record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    record[kSecValueData as String] = Data(key.utf8)
    let added = SecItemAdd(record as CFDictionary, nil)
    if added == errSecDuplicateItem { return try ownerKey() }
    guard added == errSecSuccess else { throw URLError(.userAuthenticationRequired) }
    return key
  }

  func delete(id: String) async throws {
    var request = URLRequest(url: items(nil).appending(component: id))
    request.httpMethod = "DELETE"
    _ = try await send(request)
  }

  private func items(_ parent: String?) -> URL {
    let posts = base.appending(path: "posts")
    guard let parent else { return posts }
    return posts.appending(component: parent).appending(path: "replies")
  }

  private func send(_ request: URLRequest) async throws -> Data {
    try await exchange(request).0
  }

  private func exchange(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    var request = request
    request.setValue(try ownerKey(), forHTTPHeaderField: "X-Owner-Key")
    let (data, response) = try await Self.session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    if http.statusCode == 429 { throw FeedSubmissionError.limited }
    if http.statusCode == 422 || http.statusCode == 503 {
      struct Rejection: Decodable { let detail: String }
      if let error = try? JSONDecoder().decode(Rejection.self, from: data),
         let reason = FeedSubmissionError(rawValue: error.detail) { throw reason }
    }
    if http.statusCode == 404 { throw URLError(.resourceUnavailable) }
    guard (200..<300).contains(http.statusCode)
      || (http.statusCode == 304 && request.value(forHTTPHeaderField: "If-None-Match") != nil) else {
      throw URLError(.badServerResponse)
    }
    return (data, http)
  }

  struct PageUpdate {
    let posts: [CommunityPost]
    let tag: String?
  }

  func list(parent: String?, tag: String?) async throws -> PageUpdate? {
    var request = URLRequest(url: items(parent))
    request.setValue(tag, forHTTPHeaderField: "If-None-Match")
    let (data, response) = try await exchange(request)
    guard response.statusCode != 304 else { return nil }
    return PageUpdate(posts: try JSONDecoder().decode([CommunityPost].self, from: data),
                      tag: response.value(forHTTPHeaderField: "ETag"))
  }

  static func connectivity() -> AsyncStream<Bool> {
    AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
      let monitor = NWPathMonitor()
      continuation.onTermination = { _ in monitor.cancel() }
      monitor.pathUpdateHandler = { path in continuation.yield(path.status == .satisfied) }
      monitor.start(queue: DispatchQueue(label: "theinner.feed.connectivity", qos: .utility))
    }
  }

  func publish(text: String, intent: String, parent: String?, replyTo: String? = nil) async throws {
    var request = URLRequest(url: items(parent))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    var body = ["text": text, "intent": intent]
    body["replyTo"] = replyTo
    request.httpBody = try JSONEncoder().encode(body)
    _ = try await send(request)
  }

  struct Report: Identifiable {
    let id = UUID()
    let messageID: String
    let isComment: Bool
  }

  func submit(_ report: Report) async throws {
    try await updateReport(report, method: "POST")
  }

  func withdraw(_ report: Report) async throws {
    try await updateReport(report, method: "DELETE")
  }

  private func updateReport(_ report: Report, method: String) async throws {
    var request = URLRequest(url: items(nil).appending(component: report.messageID).appending(path: "report"))
    request.httpMethod = method
    request.setValue(report.id.uuidString, forHTTPHeaderField: "X-Report-Receipt")
    _ = try await send(request)
  }
}
