import Foundation
import Testing
@testable import Link_MacWarden

@Suite(.serialized)
@MainActor
struct Link_MacWardenTests {
    @Test func credentialsNormalizeHostWithoutScheme() throws {
        let credentials = try LinkwardenCredentials.normalized(baseURLString: "linkwarden.example.com", apiKey: " token ")

        #expect(credentials.baseURL.absoluteString == "https://linkwarden.example.com")
        #expect(credentials.apiKey == "token")
    }

    @Test func credentialsRejectUnsupportedScheme() {
        #expect(throws: LinkwardenAPIError.self) {
            _ = try LinkwardenCredentials.normalized(baseURLString: "ftp://linkwarden.example.com", apiKey: "token")
        }
    }

    @Test func clientFetchesCollectionsAndTags() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)

            switch request.url?.path {
            case "/api/v1/collections":
                return try response("""
                {
                  "response": [
                    {
                      "id": 7,
                      "name": "Research",
                      "description": "Reading list",
                      "color": "#0ea5e9",
                      "parentId": null,
                      "isPublic": false,
                      "ownerId": 1,
                      "_count": { "links": 12 }
                    }
                  ]
                }
                """, for: request)
            case "/api/v1/tags":
                return try response("""
                {
                  "data": {
                    "nextCursor": null,
                    "tags": [
                      {
                        "id": 5,
                        "name": "swift",
                        "ownerId": 1,
                        "_count": { "links": 4 }
                      }
                    ]
                  }
                }
                """, for: request)
            default:
                throw TestAPIError.unexpectedRequest(request.url?.absoluteString ?? "missing URL")
            }
        }

        let collections = try await client.collections()
        let tags = try await client.tags()

        #expect(collections == [
            LinkwardenCollection(id: 7, name: "Research", description: "Reading list", color: "#0ea5e9", parentId: nil, isPublic: false, ownerId: 1, count: .init(links: 12))
        ])
        #expect(tags == [
            LinkwardenTag(id: 5, name: "swift", ownerId: 1, count: .init(links: 4))
        ])
    }

    @Test func clientSendsCollectionAndTagFiltersWhenListingLinks() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            guard request.url?.path == "/api/v1/links" else {
                throw TestAPIError.unexpectedRequest(request.url?.absoluteString ?? "missing URL")
            }

            let components = URLComponents(url: try requireURL(in: request), resolvingAgainstBaseURL: false)
            let queryItems = components?.queryItems ?? []
            try requireMockCondition(queryItems.contains(URLQueryItem(name: "collectionId", value: "7")))
            try requireMockCondition(queryItems.contains(URLQueryItem(name: "tagId", value: "5")))
            try requireMockCondition(queryItems.contains(URLQueryItem(name: "searchQueryString", value: "swift")))

            return try response("""
            {
              "response": [
                {
                  "id": 42,
                  "name": "Swift",
                  "url": "https://swift.org",
                  "collectionId": 7,
                  "tags": [{ "id": 5, "name": "swift", "ownerId": 1 }]
                }
              ]
            }
            """, for: request)
        }

        let links = try await client.links(collectionId: 7, tagId: 5, query: " swift ")
        let firstLink = try requireValue(links.first)
        let firstTag = try requireValue(firstLink.tags?.first)

        #expect(links.count == 1)
        #expect(firstLink.collectionId == 7)
        #expect(firstTag.id == 5)
    }

    @Test func createLinkSendsSelectedCollectionAndTags() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.url?.path == "/api/v1/links")
            try requireMockCondition(request.httpMethod == "POST")
            try requireMockCondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

            let body = try request.jsonBody()
            let collection = try requireValue(body["collection"] as? [String: Any])
            let tags = try requireValue(body["tags"] as? [[String: Any]])

            try requireMockCondition(collection["id"] as? Int == 7)
            try requireMockCondition(collection["name"] as? String == "Research")
            try requireMockCondition(tags.count == 2)
            try requireMockCondition(tags.first?["id"] as? Int == 5)
            try requireMockCondition(tags.first?["name"] as? String == "swift")
            try requireMockCondition(tags.last?["id"] as? Int == 9)
            try requireMockCondition(tags.last?["name"] as? String == "macos")

            return try response("""
            {
              "response": {
                "id": 42,
                "name": "Swift",
                "url": "https://swift.org",
                "collectionId": 7,
                "collection": { "id": 7, "name": "Research", "ownerId": 1 },
                "tags": [
                  { "id": 5, "name": "swift", "ownerId": 1 },
                  { "id": 9, "name": "macos", "ownerId": 1 }
                ]
              }
            }
            """, for: request)
        }

        let draft = NewLinkDraft(
            name: "Swift",
            url: "https://swift.org",
            description: "",
            collection: LinkwardenCollection(id: 7, name: "Research", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 1, count: nil),
            tags: [
                LinkwardenTag(id: 5, name: "swift", ownerId: 1, count: nil),
                LinkwardenTag(id: 9, name: "macos", ownerId: 1, count: nil)
            ]
        )

        let createdLink = try await client.createLink(draft)
        let createdCollection = try requireValue(createdLink.collection)

        #expect(createdCollection.id == 7)
        #expect(createdLink.tags?.map(\.id) == [5, 9])
    }

    @Test func updateLinkSendsNameCollectionAndTagChanges() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.url?.path == "/api/v1/links/42")
            try requireMockCondition(request.httpMethod == "PUT")
            try requireMockCondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

            let body = try request.jsonBody()
            let collection = try requireValue(body["collection"] as? [String: Any])
            let tags = try requireValue(body["tags"] as? [[String: Any]])

            try requireMockCondition(body["id"] as? Int == 42)
            try requireMockCondition(body["name"] as? String == "Renamed Link")
            try requireMockCondition(collection["id"] as? Int == 8)
            try requireMockCondition(collection["ownerId"] as? Int == 3)
            try requireMockCondition(tags.count == 2)
            try requireMockCondition(tags.first?["id"] as? Int == 5)
            try requireMockCondition(tags.first?["name"] as? String == "swift")
            try requireMockCondition(tags.last?["id"] as? Int == 11)
            try requireMockCondition(tags.last?["name"] as? String == "api")

            return try response("""
            {
              "id": 42,
              "name": "Renamed Link",
              "url": "https://swift.org",
              "collectionId": 8,
              "collection": { "id": 8, "name": "Engineering", "ownerId": 3 },
              "tags": [
                { "id": 5, "name": "swift", "ownerId": 1 },
                { "id": 11, "name": "api", "ownerId": 1 }
              ]
            }
            """, for: request)
        }

        let link = LinkwardenLink(
            id: 42,
            name: "Renamed Link",
            type: "url",
            description: nil,
            collectionId: 8,
            url: "https://swift.org",
            textContent: nil,
            preview: nil,
            image: nil,
            pdf: nil,
            readable: nil,
            monolith: nil,
            lastPreserved: nil,
            createdAt: nil,
            updatedAt: nil,
            tags: [
                LinkwardenTag(id: 5, name: "swift", ownerId: 1, count: nil),
                LinkwardenTag(id: 11, name: "api", ownerId: 1, count: nil)
            ],
            collection: LinkwardenCollection(id: 8, name: "Engineering", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 3, count: nil)
        )

        let updatedLink = try await client.updateLink(link)

        #expect(updatedLink.name == "Renamed Link")
        #expect(updatedLink.collectionId == 8)
        #expect(updatedLink.tags?.map(\.id) == [5, 11])
    }

    @Test func updateLinkSendsEmptyTagsAndNullCollectionWhenRemovingMetadata() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.url?.path == "/api/v1/links/42")
            try requireMockCondition(request.httpMethod == "PUT")

            let body = try request.jsonBody()
            let tags = try requireValue(body["tags"] as? [[String: Any]])

            try requireMockCondition(body["id"] as? Int == 42)
            try requireMockCondition(body["name"] as? String == "Renamed Link")
            try requireMockCondition(tags.isEmpty)
            try requireMockCondition(body["collection"] is NSNull)

            return try response("""
            {
              "response": {
                "id": 42,
                "name": "Renamed Link",
                "url": "https://swift.org",
                "collectionId": null,
                "tags": []
              }
            }
            """, for: request)
        }

        let link = LinkwardenLink(
            id: 42,
            name: "Renamed Link",
            type: "url",
            description: nil,
            collectionId: nil,
            url: "https://swift.org",
            textContent: nil,
            preview: nil,
            image: nil,
            pdf: nil,
            readable: nil,
            monolith: nil,
            lastPreserved: nil,
            createdAt: nil,
            updatedAt: nil,
            tags: [],
            collection: nil
        )

        let updatedLink = try await client.updateLink(link)

        #expect(updatedLink.collectionId == nil)
        #expect(updatedLink.tags == [])
    }

    @Test func deleteCollectionSendsDeleteRequest() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.url?.path == "/api/v1/collections/7")
            try requireMockCondition(request.httpMethod == "DELETE")

            return try response("""
            {
              "response": {
                "id": 7,
                "name": "Empty Collection"
              }
            }
            """, for: request)
        }

        let deletedCollection = try await client.deleteCollection(id: 7)

        #expect(deletedCollection == DeletedCollection(id: 7, name: "Empty Collection"))
    }
}

private enum TestAPIError: Error {
    case missingHandler
    case invalidBody
    case unexpectedRequest(String)
    case missingAuthorization
}

private func makeClient(handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)) -> LinkwardenAPIClient {
    MockURLProtocol.handler = handler
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    let session = URLSession(configuration: configuration)
    let credentials = LinkwardenCredentials(baseURL: URL(string: "https://linkwarden.example.com")!, apiKey: "test-token")
    return LinkwardenAPIClient(credentials: credentials, session: session)
}

private func requireBearerAuthorization(in request: URLRequest) throws {
    guard request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token" else {
        throw TestAPIError.missingAuthorization
    }
}

private func requireMockCondition(_ condition: Bool) throws {
    guard condition else {
        throw TestAPIError.unexpectedRequest("Mock request assertion failed.")
    }
}

private func requireURL(in request: URLRequest) throws -> URL {
    try requireValue(request.url)
}

private func requireValue<Value>(_ value: Value?) throws -> Value {
    guard let value else {
        throw TestAPIError.unexpectedRequest("Required test value was missing.")
    }
    return value
}

private func response(_ json: String, for request: URLRequest, statusCode: Int = 200) throws -> (HTTPURLResponse, Data) {
    let response = try requireValue(HTTPURLResponse(
        url: try requireURL(in: request),
        statusCode: statusCode,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    ))
    return (response, Data(json.utf8))
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: TestAPIError.missingHandler)
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private extension URLRequest {
    func jsonBody() throws -> [String: Any] {
        let data: Data
        if let httpBody {
            data = httpBody
        } else if let httpBodyStream {
            httpBodyStream.open()
            defer { httpBodyStream.close() }

            var buffer = [UInt8](repeating: 0, count: 1024)
            var chunks = Data()
            while httpBodyStream.hasBytesAvailable {
                let count = httpBodyStream.read(&buffer, maxLength: buffer.count)
                guard count >= 0 else { throw TestAPIError.invalidBody }
                if count == 0 { break }
                chunks.append(buffer, count: count)
            }
            data = chunks
        } else {
            throw TestAPIError.invalidBody
        }

        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TestAPIError.invalidBody
        }
        return object
    }
}
