import Foundation
import Security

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
}

private final class CommunityRedirectPolicy: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask,
                  willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                  completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

struct CommunityAPI {
  let base: URL
  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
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
    var request = request
    request.setValue(try ownerKey(), forHTTPHeaderField: "X-Owner-Key")
    let (data, response) = try await Self.session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw URLError(.badServerResponse)
    }
    return data
  }

  func list(parent: String?) async throws -> [CommunityPost] {
    let data = try await send(URLRequest(url: items(parent)))
    return try JSONDecoder().decode([CommunityPost].self, from: data)
  }

  func publish(text: String, intent: String, parent: String?) async throws {
    var request = URLRequest(url: items(parent))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(["text": text, "intent": intent])
    _ = try await send(request)
  }

  func report(id: String) async throws {
    var request = URLRequest(url: items(nil).appending(component: id).appending(path: "report"))
    request.httpMethod = "POST"
    _ = try await send(request)
  }
}
