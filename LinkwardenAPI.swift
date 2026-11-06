import Foundation
import AppKit
import OSLog
import Security

private let preservedFormatLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.example.LachlanMacWarden",
    category: "PreservedFormats"
)

struct LinkwardenCredentials: Equatable {
    var baseURL: URL
    var apiKey: String
}

enum LinkwardenAPIError: LocalizedError {
    case missingCredentials
    case invalidBaseURL
    case invalidResponse
    case userContentDomainNotConfigured
    case serverStatus(Int, String)
    case decodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            "Add your Linkwarden server URL and API key first."
        case .invalidBaseURL:
            "The Linkwarden server URL is not valid."
        case .invalidResponse:
            "The server returned an unexpected response."
        case .userContentDomainNotConfigured:
            "This Linkwarden server does not use a user content domain."
        case .serverStatus(let statusCode, let message):
            "Linkwarden returned HTTP \(statusCode): \(message)"
        case .decodingFailed(let message):
            "Could not read the Linkwarden response: \(message)"
        }
    }
}

private func safePreservedFormatLogMessage(for error: Error) -> String {
    guard let error = error as? LinkwardenAPIError else {
        return "Transport failure"
    }

    return switch error {
    case .missingCredentials:
        "Missing credentials"
    case .invalidBaseURL:
        "Invalid server URL"
    case .invalidResponse:
        "Invalid server response"
    case .userContentDomainNotConfigured:
        "User content domain unavailable"
    case .serverStatus(let statusCode, _):
        "HTTP \(statusCode)"
    case .decodingFailed:
        "Response decoding failed"
    }
}

enum PreservedFormat: Int, Identifiable, Sendable {
    case screenshotPNG = 0
    case screenshotJPEG = 1
    case pdf = 2
    case readable = 3
    case webpage = 4

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .screenshotPNG, .screenshotJPEG:
            "Screenshot"
        case .pdf:
            "PDF"
        case .readable:
            "Readable"
        case .webpage:
            "Webpage"
        }
    }

    var displayTitle: String {
        String(localized: title)
    }

    var systemImage: String {
        switch self {
        case .screenshotPNG, .screenshotJPEG:
            "photo"
        case .pdf:
            "doc"
        case .readable:
            "doc.text"
        case .webpage:
            "globe"
        }
    }

    var fileExtension: String {
        switch self {
        case .screenshotPNG:
            "png"
        case .screenshotJPEG:
            "jpg"
        case .pdf:
            "pdf"
        case .readable:
            "json"
        case .webpage:
            "html"
        }
    }

    var openAccessibilityLabel: LocalizedStringResource {
        switch self {
        case .screenshotPNG, .screenshotJPEG:
            "Open Screenshot"
        case .pdf:
            "Open PDF"
        case .readable:
            "Open Readable"
        case .webpage:
            "Open Webpage"
        }
    }

    static func screenshot(for path: String) -> PreservedFormat {
        path.lowercased().hasSuffix(".png") ? .screenshotPNG : .screenshotJPEG
    }
}

struct LinkwardenLink: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    var name: String?
    var type: String?
    var description: String?
    var collectionId: Int?
    var url: String?
    var textContent: String?
    var preview: String?
    var image: String?
    var pdf: String?
    var readable: String?
    var monolith: String?
    var lastPreserved: String?
    var createdAt: String?
    var updatedAt: String?
    var tags: [LinkwardenTag]?
    var collection: LinkwardenCollection?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case type
        case description
        case collectionId
        case url
        case textContent
        case preview
        case image
        case pdf
        case readable
        case monolith
        case lastPreserved
        case createdAt
        case updatedAt
        case tags
        case collection
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)?.htmlEntityDecoded
        type = try container.decodeIfPresent(String.self, forKey: .type)
        description = try container.decodeIfPresent(String.self, forKey: .description)?.htmlEntityDecoded
        collectionId = try container.decodeIfPresent(Int.self, forKey: .collectionId)
        url = try container.decodeIfPresent(String.self, forKey: .url)
        textContent = try container.decodeIfPresent(String.self, forKey: .textContent)
        preview = try container.decodeIfPresent(String.self, forKey: .preview)
        image = try container.decodeIfPresent(String.self, forKey: .image)
        pdf = try container.decodeIfPresent(String.self, forKey: .pdf)
        readable = try container.decodeIfPresent(String.self, forKey: .readable)
        monolith = try container.decodeIfPresent(String.self, forKey: .monolith)
        lastPreserved = try container.decodeIfPresent(String.self, forKey: .lastPreserved)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        tags = try container.decodeIfPresent([LinkwardenTag].self, forKey: .tags)
        collection = try container.decodeIfPresent(LinkwardenCollection.self, forKey: .collection)
    }

    init(
        id: Int,
        name: String?,
        type: String?,
        description: String?,
        collectionId: Int?,
        url: String?,
        textContent: String?,
        preview: String?,
        image: String?,
        pdf: String?,
        readable: String?,
        monolith: String?,
        lastPreserved: String?,
        createdAt: String?,
        updatedAt: String?,
        tags: [LinkwardenTag]?,
        collection: LinkwardenCollection?
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.description = description
        self.collectionId = collectionId
        self.url = url
        self.textContent = textContent
        self.preview = preview
        self.image = image
        self.pdf = pdf
        self.readable = readable
        self.monolith = monolith
        self.lastPreserved = lastPreserved
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.tags = tags
        self.collection = collection
    }

    var displayName: String {
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedName.isEmpty {
            return trimmedName
        }

        return host ?? url ?? "Untitled Link"
    }

    var host: String? {
        guard let url, let components = URLComponents(string: url) else {
            return nil
        }
        return components.host
    }

    var isPreserved: Bool {
        [image, pdf, readable, monolith].contains { value in
            guard let value else { return false }
            return !value.isEmpty && value != "unavailable"
        }
    }

    var preservedFormats: [PreservedFormat] {
        var formats: [PreservedFormat] = []

        if isAvailable(monolith) {
            formats.append(.webpage)
        }
        if let image, isAvailable(image) {
            formats.append(.screenshot(for: image))
        }
        if isAvailable(pdf) {
            formats.append(.pdf)
        }
        if isAvailable(readable) {
            formats.append(.readable)
        }

        return formats
    }

    private func isAvailable(_ value: String?) -> Bool {
        guard let value else { return false }
        return !value.isEmpty && value != "unavailable"
    }
}

struct LinkwardenCollection: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    var name: String
    var description: String?
    var color: String?
    var parentId: Int?
    var isPublic: Bool?
    var ownerId: Int?
    var count: Count?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case color
        case parentId
        case isPublic
        case ownerId
        case count = "_count"
    }

    var linkCount: Int? {
        count?.links
    }

    struct Count: Codable, Hashable, Sendable {
        var links: Int?
    }
}

struct LinkwardenTag: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    var name: String
    var ownerId: Int?
    var count: Count?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case ownerId
        case count = "_count"
    }

    var linkCount: Int? {
        count?.links
    }

    struct Count: Codable, Hashable, Sendable {
        var links: Int?
    }
}

struct NewLinkDraft {
    var name = ""
    var url = ""
    var description = ""
    var collection: LinkwardenCollection?
    var tags: [LinkwardenTag] = []
}

struct LinkwardenCredentialStore {
    private let baseURLKey = "linkwarden.baseURL"
    private let service = "LinkMacWarden.LinkwardenAPIKey"
    private let account = "default"

    func load() -> LinkwardenCredentials? {
        guard
            let baseURLString = UserDefaults.standard.string(forKey: baseURLKey),
            let baseURL = URL(string: baseURLString),
            let apiKey = readAPIKey(),
            !apiKey.isEmpty
        else {
            return nil
        }

        return LinkwardenCredentials(baseURL: baseURL, apiKey: apiKey)
    }

    func save(_ credentials: LinkwardenCredentials) throws {
        UserDefaults.standard.set(credentials.baseURL.absoluteString, forKey: baseURLKey)
        try saveAPIKey(credentials.apiKey)
    }

    func clear() {
        UserDefaults.standard.removeObject(forKey: baseURLKey)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func readAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }

    private func saveAPIKey(_ apiKey: String) throws {
        let encodedKey = Data(apiKey.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: encodedKey]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        guard updateStatus == errSecItemNotFound else {
            throw LinkwardenAPIError.serverStatus(Int(updateStatus), "Could not update the API key in Keychain.")
        }

        var newItem = query
        newItem[kSecValueData as String] = encodedKey
        let addStatus = SecItemAdd(newItem as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw LinkwardenAPIError.serverStatus(Int(addStatus), "Could not save the API key in Keychain.")
        }
    }
}

struct LinkwardenAPIClient {
    var credentials: LinkwardenCredentials
    var session: URLSession = .shared

    func searchLinks(query: String, cursor: Int? = nil) async throws -> LinkSearchPage {
        var items: [URLQueryItem] = []
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            items.append(URLQueryItem(name: "searchQueryString", value: trimmedQuery))
        }
        if let cursor {
            items.append(URLQueryItem(name: "cursor", value: String(cursor)))
        }

        return try await send(path: "/api/v1/search", queryItems: items, responseType: SearchResponse.self).page
    }

    func allLinks(query: String = "", progress: ((Int, Bool) -> Void)? = nil) async throws -> [LinkwardenLink] {
        var allLinks: [LinkwardenLink] = []
        var cursor: Int?
        var seenCursors: Set<Int> = []

        repeat {
            let page = try await searchLinks(query: query, cursor: cursor)
            allLinks.append(contentsOf: page.links)

            if let nextCursor = page.nextCursor, !seenCursors.contains(nextCursor) {
                seenCursors.insert(nextCursor)
                cursor = nextCursor
                progress?(allLinks.count, true)
            } else {
                cursor = nil
                progress?(allLinks.count, false)
            }
        } while cursor != nil

        return allLinks
    }

    func links(collectionId: Int? = nil, tagId: Int? = nil, query: String = "") async throws -> [LinkwardenLink] {
        var items: [URLQueryItem] = []
        if let collectionId {
            items.append(URLQueryItem(name: "collectionId", value: String(collectionId)))
        }
        if let tagId {
            items.append(URLQueryItem(name: "tagId", value: String(tagId)))
        }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            items.append(URLQueryItem(name: "searchQueryString", value: trimmedQuery))
        }

        let response = try await send(path: "/api/v1/links", queryItems: items, responseType: ResponseEnvelope<[LinkwardenLink]>.self)
        return response.response
    }

    func collections() async throws -> [LinkwardenCollection] {
        let response = try await send(path: "/api/v1/collections", responseType: ResponseEnvelope<[LinkwardenCollection]>.self)
        return response.response
    }

    func tags() async throws -> [LinkwardenTag] {
        var allTags: [LinkwardenTag] = []
        var cursor: Int?
        var seenCursors: Set<Int> = []

        repeat {
            var queryItems: [URLQueryItem] = []
            if let cursor {
                queryItems.append(URLQueryItem(name: "cursor", value: String(cursor)))
            }

            let response = try await send(path: "/api/v1/tags", queryItems: queryItems, responseType: TagsResponse.self)
            allTags.append(contentsOf: response.tags)

            if let nextCursor = response.nextCursor, !seenCursors.contains(nextCursor) {
                seenCursors.insert(nextCursor)
                cursor = nextCursor
            } else {
                cursor = nil
            }
        } while cursor != nil

        return allTags
    }

    func updateTag(id: Int, name: String) async throws -> LinkwardenTag {
        let payload = UpdateTagRequest(name: name)
        let response = try await send(path: "/api/v1/tags/\(id)", method: "PUT", body: payload, responseType: UpdateTagResponse.self)
        return response.tag
    }

    func createLink(_ draft: NewLinkDraft) async throws -> LinkwardenLink {
        let payload = CreateLinkRequest(
            name: draft.name.nilIfBlank,
            url: draft.url.nilIfBlank,
            type: "url",
            description: draft.description.nilIfBlank,
            tags: draft.tags.map { CreateLinkRequest.Tag(id: $0.id, name: $0.name) },
            collection: draft.collection.map { CreateLinkRequest.Collection(id: $0.id, name: $0.name) }
        )
        let response = try await send(path: "/api/v1/links", method: "POST", body: payload, responseType: ResponseEnvelope<LinkwardenLink>.self)
        return response.response
    }

    func link(id: Int) async throws -> LinkwardenLink {
        let response = try await send(path: "/api/v1/links/\(id)", responseType: LinkResponse.self)
        return response.link
    }

    func updateLink(
        _ link: LinkwardenLink,
        tags: [LinkwardenTag]? = nil,
        newTagNames: [String] = []
    ) async throws -> LinkwardenLink {
        let payload = UpdateLinkRequest(
            id: link.id,
            name: link.name,
            url: link.url,
            description: link.description,
            tags: (tags ?? link.tags ?? []).map { CreateLinkRequest.Tag(id: $0.id, name: $0.name) }
                + newTagNames.map { CreateLinkRequest.Tag(id: nil, name: $0) },
            collection: link.collection.map { UpdateLinkRequest.Collection(id: $0.id, ownerId: $0.ownerId) },
            includesCollection: link.collection != nil || link.collectionId == nil
        )
        let response = try await send(path: "/api/v1/links/\(link.id)", method: "PUT", body: payload, responseType: LinkResponse.self)
        return response.link
    }

    func archiveLink(id: Int) async throws {
        preservedFormatLogger.notice("Queueing preservation for link ID \(id, privacy: .private)")

        do {
            _ = try await send(path: "/api/v1/links/\(id)/archive", method: "PUT", responseType: ResponseEnvelope<String>.self)
            preservedFormatLogger.info("Preservation request accepted")
        } catch {
            preservedFormatLogger.error("Preservation request failed: \(safePreservedFormatLogMessage(for: error), privacy: .public)")
            throw error
        }
    }

    func deleteLink(id: Int) async throws {
        let payload = DeleteLinksRequest(linkIds: [id])
        _ = try await send(path: "/api/v1/links", method: "DELETE", body: payload, responseType: DeleteLinksResponse.self)
    }

    func deleteCollection(id: Int) async throws -> DeletedCollection {
        let response = try await send(path: "/api/v1/collections/\(id)", method: "DELETE", responseType: ResponseEnvelope<DeletedCollection>.self)
        return response.response
    }

    func deleteTags(ids: [Int]) async throws -> Int {
        let payload = DeleteTagsRequest(tagIds: ids)
        let response = try await send(path: "/api/v1/tags", method: "DELETE", body: payload, responseType: ResponseEnvelope<Int>.self)
        return response.response
    }

    func preservedFormatData(for linkID: Int, format: Int) async throws -> Data {
        preservedFormatLogger.notice("Downloading preserved format \(format, privacy: .public) for link ID \(linkID, privacy: .private)")

        var request = try request(
            path: "/api/v1/archives/\(linkID)",
            queryItems: [
                URLQueryItem(name: "format", value: String(format))
            ]
        )
        request.setValue("Bearer \(credentials.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LinkwardenAPIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            preservedFormatLogger.error("Preserved-format download failed with HTTP \(httpResponse.statusCode, privacy: .public)")
            throw LinkwardenAPIError.serverStatus(httpResponse.statusCode, message)
        }
        preservedFormatLogger.info("Preserved-format download completed")
        return data
    }

    func preservedFormatURL(for linkID: Int, format: Int) async throws -> URL {
        preservedFormatLogger.notice("Creating browser URL for preserved format \(format, privacy: .public) on link ID \(linkID, privacy: .private)")

        do {
            let response = try await send(
                path: "/api/v1/preserved/token",
                queryItems: [
                    URLQueryItem(name: "linkId", value: String(linkID)),
                    URLQueryItem(name: "format", value: String(format))
                ],
                responseType: ResponseEnvelope<PreservedFormatURL>.self
            )

            guard let url = URL(string: response.response.url) else {
                preservedFormatLogger.error("Preserved-format URL response was invalid")
                throw LinkwardenAPIError.invalidResponse
            }
            preservedFormatLogger.info("Browser URL created for preserved format")
            return url
        } catch let LinkwardenAPIError.serverStatus(statusCode, message)
            where statusCode == 400 && message.contains("User content domain is not configured") {
            preservedFormatLogger.notice("User content domain is unavailable; opening locally instead")
            throw LinkwardenAPIError.userContentDomainNotConfigured
        } catch {
            preservedFormatLogger.error("Browser URL creation failed: \(safePreservedFormatLogMessage(for: error), privacy: .public)")
            throw error
        }
    }

    private func send<Response: Decodable>(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        responseType: Response.Type
    ) async throws -> Response {
        try await send(path: path, method: method, queryItems: queryItems, bodyData: nil, responseType: responseType)
    }

    private func send<Body: Encodable, Response: Decodable>(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: Body,
        responseType: Response.Type
    ) async throws -> Response {
        let bodyData = try JSONEncoder().encode(body)
        return try await send(path: path, method: method, queryItems: queryItems, bodyData: bodyData, responseType: responseType)
    }

    private func send<Response: Decodable>(
        path: String,
        method: String,
        queryItems: [URLQueryItem],
        bodyData: Data?,
        responseType: Response.Type
    ) async throws -> Response {
        var request = try request(path: path, queryItems: queryItems)
        request.httpMethod = method
        request.setValue("Bearer \(credentials.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let bodyData {
            request.httpBody = bodyData
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LinkwardenAPIError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            throw LinkwardenAPIError.serverStatus(httpResponse.statusCode, message)
        }

        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw LinkwardenAPIError.decodingFailed(error.localizedDescription)
        }
    }

    private func request(path: String, queryItems: [URLQueryItem]) throws -> URLRequest {
        guard var components = URLComponents(url: credentials.baseURL, resolvingAgainstBaseURL: false) else {
            throw LinkwardenAPIError.invalidBaseURL
        }

        let basePath = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpointPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + [basePath, endpointPath].filter { !$0.isEmpty }.joined(separator: "/")
        components.queryItems = queryItems.isEmpty ? nil : queryItems

        guard let url = components.url else {
            throw LinkwardenAPIError.invalidBaseURL
        }

        return URLRequest(url: url)
    }
}

struct LinkSearchPage: Equatable {
    var links: [LinkwardenLink]
    var nextCursor: Int?
}

private struct SearchResponse: Decodable {
    var data: DataContainer?
    var response: [LinkwardenLink]?

    var page: LinkSearchPage {
        LinkSearchPage(links: data?.links ?? response ?? [], nextCursor: data?.nextCursor)
    }

    struct DataContainer: Decodable {
        var nextCursor: Int?
        var links: [LinkwardenLink]
    }
}

private struct TagsResponse: Decodable {
    var data: DataContainer?
    var response: [LinkwardenTag]?

    var tags: [LinkwardenTag] {
        data?.tags ?? response ?? []
    }

    var nextCursor: Int? {
        data?.nextCursor
    }

    struct DataContainer: Decodable {
        var nextCursor: Int?
        var tags: [LinkwardenTag]
    }
}

private struct ResponseEnvelope<Response: Decodable>: Decodable {
    var response: Response
}

private struct LinkResponse: Decodable {
    var link: LinkwardenLink

    init(from decoder: Decoder) throws {
        if let envelope = try? ResponseEnvelope<LinkwardenLink>(from: decoder) {
            link = envelope.response
        } else {
            link = try LinkwardenLink(from: decoder)
        }
    }
}

private struct UpdateTagResponse: Decodable {
    var tag: LinkwardenTag

    init(from decoder: Decoder) throws {
        if let envelope = try? ResponseEnvelope<LinkwardenTag>(from: decoder) {
            tag = envelope.response
        } else {
            tag = try LinkwardenTag(from: decoder)
        }
    }
}

private struct CreateLinkRequest: Encodable {
    var name: String?
    var url: String?
    var type: String?
    var description: String?
    var tags: [Tag]
    var collection: Collection?

    struct Tag: Encodable {
        var id: Int?
        var name: String
    }

    struct Collection: Encodable {
        var id: Int
        var name: String
    }
}

private struct UpdateLinkRequest: Encodable {
    var id: Int
    var name: String?
    var url: String?
    var description: String?
    var tags: [CreateLinkRequest.Tag]?
    var collection: Collection?
    var includesCollection: Bool = false

    struct Collection: Encodable {
        var id: Int
        var ownerId: Int?
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case url
        case description
        case tags
        case collection
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(name, forKey: .name)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(tags, forKey: .tags)
        if includesCollection {
            try container.encode(collection, forKey: .collection)
        }
    }
}

private struct DeleteLinksRequest: Encodable {
    var linkIds: [Int]
}

private struct UpdateTagRequest: Encodable {
    var name: String
}

private struct DeleteTagsRequest: Encodable {
    var tagIds: [Int]
}

private struct DeleteLinksResponse: Decodable {
    var response: Response

    struct Response: Decodable {
        var count: Int?
    }
}

struct DeletedCollection: Decodable, Equatable {
    var id: Int
    var name: String
}

private struct PreservedFormatURL: Decodable {
    var url: String
}

private extension String {
    var htmlEntityDecoded: String {
        guard let expression = try? NSRegularExpression(
            pattern: "&(?:#[0-9]+|#[xX][0-9A-Fa-f]+|[A-Za-z][A-Za-z0-9]+);"
        ) else {
            return self
        }

        let matches = expression.matches(in: self, range: NSRange(startIndex..., in: self))
        var decoded = self

        for match in matches.reversed() {
            guard let range = Range(match.range, in: decoded) else { continue }
            let entity = String(decoded[range])
            guard let replacement = try? NSAttributedString(
                data: Data(entity.utf8),
                options: [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue
                ],
                documentAttributes: nil
            ).string else {
                continue
            }
            decoded.replaceSubrange(range, with: replacement)
        }

        return decoded
    }

    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension LinkwardenCredentials {
    static func normalized(baseURLString: String, apiKey: String) throws -> LinkwardenCredentials {
        let trimmedURL = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidate = trimmedURL
        if !candidate.contains("://") {
            candidate = "https://" + candidate
        }

        guard let url = URL(string: candidate), let scheme = url.scheme, let host = url.host, !host.isEmpty else {
            throw LinkwardenAPIError.invalidBaseURL
        }
        guard scheme == "http" || scheme == "https" else {
            throw LinkwardenAPIError.invalidBaseURL
        }

        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.query = nil
        components?.fragment = nil
        guard let normalizedURL = components?.url else {
            throw LinkwardenAPIError.invalidBaseURL
        }

        return LinkwardenCredentials(baseURL: normalizedURL, apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
