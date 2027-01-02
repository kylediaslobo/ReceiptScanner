import Foundation
import Security

/// The signed-in user's tokens, kept in the Keychain between launches.
struct Session: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userID: String
    var email: String
}

/// A non-2xx answer from Supabase.
struct HTTPError: Error {
    let status: Int
    let body: Data

    /// Edge Functions answer {"error": "..."}; the database and auth use "message", "msg" or "error_description".
    var serverMessage: String? {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        for key in ["error", "message", "msg", "error_description"] {
            if let text = object[key] as? String, !text.isEmpty { return text }
        }
        return nil
    }

    var userMessage: String {
        // 429 is a rate limit, mostly on sign-in and account creation attempts.
        if status == 429 { return "Too many attempts. Wait a few minutes, then try again." }
        // The database turns away an account whose plan it hasn't confirmed.
        if let serverMessage, serverMessage.contains("row-level security") {
            return "Your plan couldn't be confirmed, so that didn't go through. Close SlipHappens, open it again, and try once more."
        }
        if let serverMessage { return serverMessage }
        return "The server said no (\(status)). Try again."
    }
}

/// Talks to Supabase over its REST endpoints: auth, the receipts table, photo storage and the Edge
/// Functions. Plain URLSession, so the app has no third-party dependencies.
actor Supabase {
    static let bucket = "receipt-images"

    private let baseURL: URL
    private let anonKey: String
    private let urlSession: URLSession
    private var session: Session?
    private var refreshTask: Task<Session, Error>?
    private var onSessionEnded: (@Sendable () -> Void)?

    /// The app passes only the first two. `session` and `protocolClasses` let the tests stand in
    /// for a signed-in user and for the server.
    init(baseURL: URL, anonKey: String, session: Session? = SessionStore.load(), protocolClasses: [AnyClass] = []) {
        self.baseURL = baseURL
        self.anonKey = anonKey
        let configuration = URLSessionConfiguration.default
        // Uploading a photo can take a while on a slow connection.
        configuration.timeoutIntervalForRequest = 60
        if !protocolClasses.isEmpty { configuration.protocolClasses = protocolClasses }
        self.urlSession = URLSession(configuration: configuration)
        self.session = session
    }

    /// Called when the saved sign-in stops working, so the app can show the sign-in screen.
    func setOnSessionEnded(_ handler: @escaping @Sendable () -> Void) {
        onSessionEnded = handler
    }

    var currentSession: Session? { session }

    // MARK: Auth

    func signIn(email: String, password: String) async throws -> Session {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let request = makeRequest("POST", "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "password")], body: body)
        return try store(try await send(request))
    }

    /// Creates an account. Returns the session when the server signs the new user in straight
    /// away, or nil when they have to confirm their email first.
    func signUp(email: String, password: String) async throws -> Session? {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let answer = try await send(makeRequest("POST", "auth/v1/signup", body: body))
        let object = try? JSONSerialization.jsonObject(with: answer) as? [String: Any]
        guard object?["access_token"] != nil else { return nil }
        return try store(answer)
    }

    func signOut() async {
        if let token = session?.accessToken {
            var request = makeRequest("POST", "auth/v1/logout")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await send(request)
        }
        clearSession()
    }

    /// Removes the account with its receipts and photos, through the delete-account Edge Function.
    func deleteAccount() async throws {
        _ = try await authed(makeRequest("POST", "functions/v1/delete-account", body: Data("{}".utf8)))
        clearSession()
    }

    private func clearSession() {
        session = nil
        SessionStore.clear()
    }

    private func store(_ tokenResponse: Data) throws -> Session {
        struct TokenResponse: Decodable {
            struct User: Decodable {
                let id: String
                let email: String?
            }

            let access_token: String
            let refresh_token: String
            let expires_in: Double
            let user: User
        }
        let decoded = try JSONDecoder().decode(TokenResponse.self, from: tokenResponse)
        let fresh = Session(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token,
            expiresAt: Date().addingTimeInterval(decoded.expires_in),
            userID: decoded.user.id,
            email: decoded.user.email ?? ""
        )
        session = fresh
        SessionStore.save(fresh)
        return fresh
    }

    private func validSession() async throws -> Session {
        guard let session else { throw AppError.signedOut }
        if session.expiresAt.timeIntervalSinceNow > 60 { return session }
        return try await refresh()
    }

    /// Swaps the refresh token for new tokens. Concurrent callers share one request.
    private func refresh() async throws -> Session {
        if let refreshTask { return try await refreshTask.value }
        guard let current = session else { throw AppError.signedOut }

        let task = Task { try await self.requestRefresh(current.refreshToken) }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            return try await task.value
        } catch let error as HTTPError where [400, 401, 403].contains(error.status) {
            // The refresh token was revoked or has expired.
            clearSession()
            onSessionEnded?()
            throw AppError.signedOut
        }
    }

    private func requestRefresh(_ refreshToken: String) async throws -> Session {
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])
        let request = makeRequest("POST", "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "refresh_token")], body: body)
        return try store(try await send(request))
    }

    // MARK: Updates

    /// The newest TestFlight build that has been announced, or nil. Needs no sign-in.
    func latestAnnouncedBuild() async throws -> Int? {
        let answer = try await send(makeRequest("POST", "rest/v1/rpc/latest_app_build", body: Data("{}".utf8)))
        return try JSONDecoder().decode(Int?.self, from: answer)
    }

    /// Whether the signed-in account may use the app without the paid plan.
    func hasFreeAccess() async throws -> Bool {
        try decode(try await authed(makeRequest("POST", "rest/v1/rpc/has_free_access", body: Data("{}".utf8))))
    }

    /// Shows the server Apple's signed copy of this Apple ID's plan. The server checks the
    /// signature and then serves the signed-in account until the plan ends.
    func registerPlan(signedTransaction: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["transaction": signedTransaction])
        _ = try await authed(makeRequest("POST", "functions/v1/register-plan", body: body))
    }

    // MARK: Receipts

    /// Every receipt, newest expense first.
    func listReceipts() async throws -> [Receipt] {
        let query = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "expense_date.desc,created_at.desc"),
        ]
        return try decode(try await authed(makeRequest("GET", "rest/v1/receipts", query: query)))
    }

    func receipt(id: String) async throws -> Receipt {
        let query = [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "id", value: "eq.\(id)")]
        let rows: [Receipt] = try decode(try await authed(makeRequest("GET", "rest/v1/receipts", query: query)))
        guard let receipt = rows.first else { throw AppError("This receipt couldn't be found.") }
        return receipt
    }

    func deleteReceipt(id: String) async throws {
        let query = [URLQueryItem(name: "id", value: "eq.\(id)")]
        _ = try await authed(makeRequest("DELETE", "rest/v1/receipts", query: query))
    }

    /// Deletes every receipt dated in `month`. Their photos are cleared out by the server.
    func deleteReceipts(in month: YearMonth) async throws {
        let query = [
            URLQueryItem(name: "expense_date", value: "gte.\(month.firstDay)"),
            URLQueryItem(name: "expense_date", value: "lte.\(month.lastDay)"),
        ]
        _ = try await authed(makeRequest("DELETE", "rest/v1/receipts", query: query))
    }

    /// Deletes every receipt dated before `month`. Their photos are cleared out by the server.
    func deleteReceipts(before month: YearMonth) async throws {
        let query = [URLQueryItem(name: "expense_date", value: "lt.\(month.firstDay)")]
        _ = try await authed(makeRequest("DELETE", "rest/v1/receipts", query: query))
    }

    /// Inserts or updates the receipt. Returns the receipt id.
    func save(_ draft: ReceiptDraft) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: draft.saveParams)
        return try decode(try await authed(makeRequest("POST", "rest/v1/rpc/save_receipt", body: body)))
    }

    /// Nature-of-expense and both company values from recent receipts, newest first, for suggestions.
    func pastChoices() async throws -> [PastChoice] {
        let query = [
            URLQueryItem(name: "select", value: "nature_of_expense,company,visited_company"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "300"),
        ]
        return try decode(try await authed(makeRequest("GET", "rest/v1/receipts", query: query)))
    }

    // MARK: Photos

    /// Uploads a JPEG to {userId}/{random}.jpg and returns that storage path.
    func uploadImage(_ jpeg: Data) async throws -> String {
        let userID = try await validSession().userID
        let path = "\(userID)/\(UUID().uuidString.lowercased()).jpg"
        var request = makeRequest("POST", "storage/v1/object/\(Self.bucket)/\(path)", body: jpeg, contentType: "image/jpeg")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        _ = try await authed(request)
        return path
    }

    func downloadImage(path: String) async throws -> Data {
        try await authed(makeRequest("GET", "storage/v1/object/\(Self.bucket)/\(path)"))
    }

    /// The signed-in user's newest photos, for the "Recent photos" recovery screen.
    func recentImages() async throws -> [StoredImage] {
        let request = makeRequest("POST", "rest/v1/rpc/list_recent_receipt_images", body: Data("{}".utf8))
        return try decode(try await authed(request))
    }

    // MARK: Plumbing

    private func makeRequest(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        contentType: String = "application/json"
    ) -> URLRequest {
        var url = baseURL.appendingPathComponent(path)
        if !query.isEmpty, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = query
            url = components.url ?? url
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// Sends the request as the signed-in user. If the token turns out to be stale, refreshes it once and retries.
    private func authed(_ base: URLRequest) async throws -> Data {
        var request = base
        let token = try await validSession().accessToken
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            return try await send(request)
        } catch let error as HTTPError where error.status == 401 {
            let fresh = try await refresh().accessToken
            request.setValue("Bearer \(fresh)", forHTTPHeaderField: "Authorization")
            return try await send(request)
        }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AppError("Something went wrong. Try again.") }
        guard (200..<300).contains(http.statusCode) else { throw HTTPError(status: http.statusCode, body: data) }
        return data
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        try JSONDecoder().decode(T.self, from: data)
    }
}

/// Keeps the session in the Keychain, so it survives restarts and stays out of backups in plain text.
enum SessionStore {
    private static let service = Bundle.main.bundleIdentifier ?? "receipt-scanner"
    private static let account = "supabase-session"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func load() -> Session? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    static func save(_ session: Session) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        SecItemDelete(baseQuery as CFDictionary)
        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}
