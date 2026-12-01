import Foundation
import Testing
@testable import Lachlan_MacWarden

@Suite(.serialized)
@MainActor
struct Lachlan_MacWardenTests {
    @Test func stoppingToolScansCancelsRequestsAndReturnsToScan() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HangingScanURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))

        for tool: WorkspaceTool in [.deduplicate, .tagMerge, .collectionMerge, .emptyTags, .emptyCollections] {
            store.startToolScan(tool)
            for _ in 0..<100 {
                if scanIsRunning(tool, store: store) { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(scanIsRunning(tool, store: store))
            store.stopToolScan(tool)
            for _ in 0..<100 {
                if !scanIsRunning(tool, store: store) { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(!scanIsRunning(tool, store: store))
            #expect(store.statusMessage == nil)
        }

        #expect(store.linkDeduplicationStep == .scan)
        #expect(store.tagMergeSuggestionsStep == .scan)
        #expect(store.collectionMergeSuggestionsStep == .scan)
        #expect(store.emptyTagsStep == .scan)
        #expect(store.emptyCollectionsStep == .scan)
    }

    private func scanIsRunning(_ tool: WorkspaceTool, store: LinkwardenStore) -> Bool {
        switch tool {
        case .deduplicate: store.isScanningLinkDuplicates
        case .tagMerge: store.isScanningTagMergeSuggestions
        case .collectionMerge: store.isScanningCollectionMergeSuggestions
        case .emptyTags: store.isScanningEmptyTags
        case .emptyCollections: store.isScanningEmptyCollections
        case .deadLinks: store.isScanningDeadLinks
        case .tagManager: false
        }
    }

    @Test func reselectingCurrentScopeKeepsLoadedLinksAndSelection() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { _ in throw URLError(.timedOut) }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))
        let link = testLink(id: 42, url: "https://example.com/current", collection: nil, tags: [])
        store.links = [link]
        store.selectedLink = link

        await store.selectScope(.all)

        #expect(store.links == [link])
        #expect(store.selectedLink == link)
        #expect(store.statusMessage == nil)
        #expect(store.activityLog.isEmpty)
    }

    @Test func deadLinkScanReportsFailuresBeforeHTTPResponses() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            switch request.url?.host {
            case "www.apple.com":
                return try response("Success", for: request)
            case "linkwarden.example.com":
                return try response(#"{"data":{"nextCursor":null,"links":[{"id":1,"url":"https://denied.example/"},{"id":2,"url":"https://missing.example/"},{"id":3,"url":"http://old.example/"}]}}"#, for: request)
            case "denied.example":
                return try response("", for: request, statusCode: 403)
            case "missing.example":
                throw URLError(.cannotFindHost)
            default:
                throw TestAPIError.unexpectedRequest("unexpected host")
            }
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true), badURLCache: try LinkwardenBadURLCache(isStoredInMemory: true))
        await store.scanDeadLinks()
        #expect(store.deadLinkGroups.map(\.result) == [.insecureHTTP, .serverNotFound, .http(403)])
        #expect(store.deadLinkScanError == nil)
    }

    @Test func deadLinkScanStopsWhenConnectivityCheckFails() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { _ in throw URLError(.notConnectedToInternet) }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true), badURLCache: try LinkwardenBadURLCache(isStoredInMemory: true))
        await store.scanDeadLinks()
        #expect(store.deadLinkScanError != nil)
        #expect(store.deadLinkGroups.isEmpty)
        #expect(store.deadLinkScanStep == .scan)
    }

    @Test func deadLinkScanShowsLinkwardenTimeout() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            if request.url?.host == "www.apple.com" { return try response("Success", for: request) }
            throw URLError(.timedOut)
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true), badURLCache: try LinkwardenBadURLCache(isStoredInMemory: true))
        await store.scanDeadLinks()
        #expect(store.deadLinkScanError?.contains("Could not load links from Linkwarden") == true)
        #expect(!store.isScanningDeadLinks)
        #expect(store.deadLinkScanStep == .scan)
    }

    @Test func deadLinkDeletionRetainsRemainingCopiesOnFailure() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            let payload = try request.jsonBody()
            if payload["linkIds"] as? [Int] == [1] { return try response(#"{"response":{"count":1}}"#, for: request) }
            throw URLError(.timedOut)
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true), badURLCache: try LinkwardenBadURLCache(isStoredInMemory: true))
        let links = try JSONDecoder().decode([LinkwardenLink].self, from: Data(#"[{"id":1,"url":"https://example.com"},{"id":2,"url":"https://example.com"}]"#.utf8))
        store.deadLinkGroups = [DeadLinkGroup(url: "https://example.com", result: .http(404), links: links, lastTestedAt: .now, wasCached: false)]
        store.deadLinkScanStep = .review
        await store.deleteCurrentDeadLinkCopies()
        #expect(store.currentDeadLinkGroup?.links.map(\.id) == [2])
        #expect(store.deadLinkScanError?.contains("Could not delete all copies") == true)
        #expect(!store.isDeletingDeadLinkCopies)
    }

    @Test func deadLinkDeletionShowsRefreshFailure() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            if request.httpMethod == "DELETE" { return try response(#"{"response":{"count":1}}"#, for: request) }
            throw URLError(.timedOut)
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true), badURLCache: try LinkwardenBadURLCache(isStoredInMemory: true))
        let links = try JSONDecoder().decode([LinkwardenLink].self, from: Data(#"[{"id":1,"url":"https://example.com"}]"#.utf8))
        store.prepareDeadLinkTool()
        store.deadLinkGroups = [DeadLinkGroup(url: "https://example.com", result: .http(404), links: links, lastTestedAt: .now, wasCached: false)]
        store.deadLinkScanStep = .review
        await store.deleteCurrentDeadLinkCopies()
        #expect(store.deadLinkScanStep == .finished)
        #expect(store.deadLinkScanError?.contains("could not be refreshed") == true)
        #expect(store.activityLog.last?.level == .error)
        #expect(!store.isDeletingDeadLinkCopies)
    }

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

    @Test func linkDecodingResolvesHTMLInTitlesAndDescriptions() throws {
        let data = Data(#"""
        {
          "id": 42,
          "name": "Research &amp; Development &mdash; Q4",
          "description": "A &#169; report on &#x1F642; &lt;literal markup&gt;"
        }
        """#.utf8)

        let link = try JSONDecoder().decode(LinkwardenLink.self, from: data)

        #expect(link.name == "Research & Development — Q4")
        #expect(link.description == "A © report on 🙂 <literal markup>")
    }

    @Test func linkListsAvailablePreservedFormats() throws {
        let data = Data(#"""
        {
          "id": 42,
          "monolith": "archives/42.html",
          "image": "archives/42.jpg",
          "pdf": "archives/42.pdf",
          "readable": "archives/42.json"
        }
        """#.utf8)

        let link = try JSONDecoder().decode(LinkwardenLink.self, from: data)

        #expect(link.preservedFormats == [.webpage, .screenshotJPEG, .pdf, .readable])
    }

    @Test func clientFetchesPreservedFormatData() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.url?.path == "/api/v1/archives/42")
            let components = URLComponents(url: try requireURL(in: request), resolvingAgainstBaseURL: false)
            let format = try requireValue(components?.queryItems?.first { $0.name == "format" }?.value)
            return try response("format-\(format)", for: request)
        }

        for format in [
            PreservedFormat.screenshotPNG,
            .screenshotJPEG,
            .pdf,
            .readable,
            .webpage
        ] {
            let data = try await client.preservedFormatData(for: 42, format: format.rawValue)

            #expect(String(decoding: data, as: UTF8.self) == "format-\(format.rawValue)")
        }
    }

    @Test func storeQueuesPreservationThroughMockAPI() async throws {
        let recorder = PreservedFormatActionRecorder()
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            try requireBearerAuthorization(in: request)

            switch (request.httpMethod, request.url?.path) {
            case ("PUT", "/api/v1/links/42/archive"):
                recorder.recordArchiveRequest()
                return try response(#"{"response":"queued"}"#, for: request)
            default:
                throw TestAPIError.unexpectedRequest(request.url?.absoluteString ?? "missing URL")
            }
        }
        let store = LinkwardenStore(credentials: credentials, session: session)
        store.selectedLink = preservedTestLink()

        await store.refreshSelectedLinkPreservedFormats()

        #expect(recorder.archiveRequestCount == 1)
        #expect(store.statusMessage == "Queued preservation for Preserved Link.")
    }

    @Test func storeRequestsConfirmationBeforeReplacingExistingPreservedFormats() throws {
        let store = LinkwardenStore(
            credentials: LinkwardenCredentials(
                baseURL: try #require(URL(string: "https://linkwarden.example.com")),
                apiKey: "test-token"
            )
        )
        store.selectedLink = preservedTestLink()

        store.requestSelectedLinkPreservation()

        #expect(store.isPreserveConfirmationPresented)
    }

    @Test func storeFallsBackToAUserSelectedCopyWithoutAUserContentDomain() async throws {
        let recorder = PreservedFormatActionRecorder()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LinkwardenPreservedFormatFallbackTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let credentials = LinkwardenCredentials(
            baseURL: try #require(URL(string: "https://linkwarden.example.com")),
            apiKey: "test-token"
        )
        let session = makeSession { request in
            try requireBearerAuthorization(in: request)

            switch request.url?.path {
            case "/api/v1/preserved/token":
                return try response(
                    #"{ "response": "User content domain is not configured." }"#,
                    for: request,
                    statusCode: 400
                )
            case "/api/v1/archives/42":
                recorder.recordPreservedFormatRequest(PreservedFormat.webpage.rawValue)
                return try response("webpage archive", for: request)
            default:
                throw TestAPIError.unexpectedRequest(request.url?.absoluteString ?? "missing URL")
            }
        }
        let store = LinkwardenStore(
            credentials: credentials,
            session: session,
            preservedFormatDestinationProvider: { suggestedName in
                let destination = directory.appendingPathComponent(suggestedName)
                recorder.recordDownloadDestination(destination)
                return destination
            },
            preservedFormatOpener: { url in
                recorder.recordOpenedURL(url)
                try? FileManager.default.removeItem(at: url)
            }
        )
        store.selectedLink = preservedTestLink()

        await store.openSelectedPreservedFormat(.webpage)

        #expect(recorder.requestedFormats == [PreservedFormat.webpage.rawValue])
        #expect(recorder.openedURLs.last?.pathExtension == "html")
        #expect(store.statusMessage == "Opened Webpage from Preserved Link-42.html.")
    }

    @Test func storeOpensAllAvailablePreservedFormatsWithSignedURLs() async throws {
        let recorder = PreservedFormatActionRecorder()
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            try requireBearerAuthorization(in: request)
            let components = URLComponents(url: try requireURL(in: request), resolvingAgainstBaseURL: false)
            let rawFormat = try requireValue(components?.queryItems?.first { $0.name == "format" }?.value)
            let format = try requireValue(Int(rawFormat))

            guard request.url?.path == "/api/v1/preserved/token" else {
                throw TestAPIError.unexpectedRequest(request.url?.absoluteString ?? "missing URL")
            }
            try requireMockCondition(
                components?.queryItems?.first { $0.name == "linkId" }?.value == "42"
            )
            return try response(
                #"{ "response": { "url": "https://usercontent.example.com/api/v1/preserved/view?format=\#(format)" } }"#,
                for: request
            )
        }
        let store = LinkwardenStore(
            credentials: credentials,
            session: session,
            preservedFormatOpener: { url in
                recorder.recordOpenedURL(url)
            }
        )
        let formats = preservedTestLink().preservedFormats
        store.selectedLink = preservedTestLink()

        for format in formats {
            await store.openSelectedPreservedFormat(format)
        }

        #expect(recorder.openedURLs == formats.map {
            URL(string: "https://usercontent.example.com/api/v1/preserved/view?format=\($0.rawValue)")!
        })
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
                let components = URLComponents(url: try requireURL(in: request), resolvingAgainstBaseURL: false)
                let cursor = components?.queryItems?.first { $0.name == "cursor" }?.value
                if cursor == "42" {
                    return try response("""
                    {
                      "data": {
                        "nextCursor": null,
                        "tags": [
                          {
                            "id": 9,
                            "name": "macos",
                            "ownerId": 1,
                            "_count": { "links": 2 }
                          }
                        ]
                      }
                    }
                    """, for: request)
                }

                try requireMockCondition(cursor == nil)
                return try response("""
                {
                  "data": {
                    "nextCursor": 42,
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
            LinkwardenTag(id: 5, name: "swift", ownerId: 1, count: .init(links: 4)),
            LinkwardenTag(id: 9, name: "macos", ownerId: 1, count: .init(links: 2))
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

    @Test func clientFetchesCurrentLinkByID() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.httpMethod == "GET")
            try requireMockCondition(request.url?.path == "/api/v1/links/42")

            return try response("""
            {
              "response": {
                "id": 42,
                "name": "Current Server Link",
                "url": "https://example.com/current"
              }
            }
            """, for: request)
        }

        let link = try await client.link(id: 42)

        #expect(link.id == 42)
        #expect(link.name == "Current Server Link")
    }

    @Test func allLinksFollowsSearchPagination() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.url?.path == "/api/v1/search")

            let components = URLComponents(url: try requireURL(in: request), resolvingAgainstBaseURL: false)
            let cursor = components?.queryItems?.first { $0.name == "cursor" }?.value
            let searchQuery = components?.queryItems?.first { $0.name == "searchQueryString" }?.value
            try requireMockCondition(searchQuery == "swift")
            if cursor == "2" {
                return try response("""
                {
                  "data": {
                    "nextCursor": null,
                    "links": [
                      { "id": 9, "name": "Second", "url": "https://example.com/two" }
                    ]
                  }
                }
                """, for: request)
            }

            try requireMockCondition(cursor == nil)
            return try response("""
            {
              "data": {
                "nextCursor": 2,
                "links": [
                  { "id": 8, "name": "First", "url": "https://example.com/one" }
                ]
              }
            }
            """, for: request)
        }

        var progressUpdates: [(loadedLinks: Int, hasMore: Bool)] = []
        let links = try await client.allLinks(query: "swift") { loadedLinks, hasMore in
            progressUpdates.append((loadedLinks, hasMore))
        }

        #expect(links.map(\.id) == [8, 9])
        #expect(progressUpdates.map { $0.loadedLinks } == [1, 2])
        #expect(progressUpdates.map { $0.hasMore } == [true, false])
    }

    @Test func libraryCacheStoresSnapshotsByServerURL() throws {
        let cache = try LinkwardenLibraryCache(isStoredInMemory: true)
        let firstServerURL = try #require(URL(string: "https://first.example.com"))
        let secondServerURL = try #require(URL(string: "https://second.example.com"))
        let collection = LinkwardenCollection(id: 7, name: "Research", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 1, count: nil)
        let tag = LinkwardenTag(id: 5, name: "swift", ownerId: 1, count: nil)
        let link = testLink(id: 42, url: "https://swift.org", collection: collection, tags: [tag])

        try cache.replace(serverURL: firstServerURL, links: [link], collections: [collection], tags: [tag])

        let snapshot = try #require(cache.load(serverURL: firstServerURL))
        #expect(snapshot.links == [link])
        #expect(snapshot.collections == [collection])
        #expect(snapshot.tags == [tag])
        #expect(cache.load(serverURL: secondServerURL) == nil)

        try cache.remove(serverURL: firstServerURL)
        #expect(cache.load(serverURL: firstServerURL) == nil)
    }

    @Test func storeRestoresCachedLibraryAtStartup() throws {
        let cache = try LinkwardenLibraryCache(isStoredInMemory: true)
        let serverURL = try #require(URL(string: "https://linkwarden.example.com"))
        let credentials = LinkwardenCredentials(baseURL: serverURL, apiKey: "test-token")
        let collection = LinkwardenCollection(id: 7, name: "Research", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 1, count: nil)
        let tag = LinkwardenTag(id: 5, name: "swift", ownerId: 1, count: nil)
        let link = testLink(id: 42, url: "https://swift.org", collection: collection, tags: [tag])
        try cache.replace(serverURL: serverURL, links: [link], collections: [collection], tags: [tag])

        let store = LinkwardenStore(credentials: credentials, libraryCache: cache)

        #expect(store.links == [link])
        #expect(store.collections == [collection])
        #expect(store.tags == [tag])
    }

    @Test func preparingToEditUsesTheCurrentServerLink() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            try requireMockCondition(request.httpMethod == "GET")
            try requireMockCondition(request.url?.path == "/api/v1/links/42")
            return try response("""
            {
              "response": {
                "id": 42,
                "name": "Server Title",
                "url": "https://example.com/current"
              }
            }
            """, for: request)
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))
        let cachedLink = testLink(id: 42, url: "https://example.com/cached", collection: nil, tags: [])
        store.links = [cachedLink]
        store.selectedLink = cachedLink

        await store.prepareEditSelectedLink()

        #expect(store.isEditingLink)
        #expect(store.selectedLink?.name == "Server Title")
        #expect(store.selectedLink?.url == "https://example.com/current")
    }

    @Test func savingAnEditRejectsServerChangesWithoutUpdating() async throws {
        let recorder = LinkEditRequestRecorder()
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/api/v1/links/42"):
                let name = recorder.nextServerName()
                return try response("""
                {
                  "response": {
                    "id": 42,
                    "name": "\(name)",
                    "url": "https://example.com/current"
                  }
                }
                """, for: request)
            case ("PUT", "/api/v1/links/42"):
                recorder.recordUpdate()
                throw TestAPIError.unexpectedRequest("A stale edit must not be sent to the server.")
            default:
                throw TestAPIError.unexpectedRequest(request.url?.absoluteString ?? "missing URL")
            }
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))
        let link = testLink(id: 42, url: "https://example.com/current", collection: nil, tags: [])
        store.links = [link]
        store.selectedLink = link

        await store.prepareEditSelectedLink()
        await store.updateSelectedLink(name: "My Edit", url: "https://example.com/current", description: "", collection: nil, tags: [])

        #expect(recorder.updateCount == 0)
        #expect(!store.isEditingLink)
        #expect(store.selectedLink?.name == "Changed by someone else")
        #expect(store.statusMessage?.contains("changed on the server") == true)
    }

    @Test func savingAnUnchangedEditChecksTheServerThenUpdates() async throws {
        let recorder = LinkEditRequestRecorder()
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/api/v1/links/42"):
                recorder.recordLinkFetch()
                return try response("""
                {
                  "response": {
                    "id": 42,
                    "name": "Original",
                    "url": "https://example.com/current",
                    "tags": []
                  }
                }
                """, for: request)
            case ("PUT", "/api/v1/links/42"):
                let body = try request.jsonBody()
                try requireMockCondition(body["name"] as? String == "My Edit")
                try requireMockCondition(body["url"] as? String == "https://example.com/edited")
                try requireMockCondition(body["description"] as? String == "Updated description")
                recorder.recordUpdate()
                return try response("""
                {
                  "response": {
                    "id": 42,
                    "name": "My Edit",
                    "url": "https://example.com/current",
                    "tags": []
                  }
                }
                """, for: request)
            case ("GET", "/api/v1/collections"):
                return try response(#"{"response":[]}"#, for: request)
            case ("GET", "/api/v1/tags"):
                return try response(#"{"data":{"nextCursor":null,"tags":[]}}"#, for: request)
            case ("GET", "/api/v1/search"):
                return try response(#"{"data":{"nextCursor":null,"links":[]}}"#, for: request)
            default:
                throw TestAPIError.unexpectedRequest(request.url?.absoluteString ?? "missing URL")
            }
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))
        let link = testLink(id: 42, url: "https://example.com/current", collection: nil, tags: [])
        store.links = [link]
        store.selectedLink = link

        await store.prepareEditSelectedLink()
        await store.updateSelectedLink(name: "My Edit", url: "https://example.com/edited", description: "Updated description", collection: nil, tags: [])

        #expect(recorder.linkFetchCount == 2)
        #expect(recorder.updateCount == 1)
        #expect(!store.isEditingLink)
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
            try requireMockCondition(tags.count == 3)
            try requireMockCondition(tags.first?["id"] as? Int == 5)
            try requireMockCondition(tags.first?["name"] as? String == "swift")
            try requireMockCondition(tags[1]["id"] as? Int == 11)
            try requireMockCondition(tags[1]["name"] as? String == "api")
            try requireMockCondition(tags.last?["id"] == nil)
            try requireMockCondition(tags.last?["name"] as? String == "new tag")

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

        let updatedLink = try await client.updateLink(link, tags: link.tags, newTagNames: ["new tag"])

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

    @Test func updateTagSendsRenameRequest() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.url?.path == "/api/v1/tags/5")
            try requireMockCondition(request.httpMethod == "PUT")
            try requireMockCondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

            let body = try request.jsonBody()
            try requireMockCondition(body["name"] as? String == "renamed")

            return try response("""
            {
              "response": {
                "id": 5,
                "name": "renamed",
                "ownerId": 1,
                "_count": { "links": 4 }
              }
            }
            """, for: request)
        }

        let updatedTag = try await client.updateTag(id: 5, name: "renamed")

        #expect(updatedTag == LinkwardenTag(id: 5, name: "renamed", ownerId: 1, count: .init(links: 4)))
    }

    @Test func deleteTagsSendsBulkDeleteRequest() async throws {
        let client = makeClient { request in
            try requireBearerAuthorization(in: request)
            try requireMockCondition(request.url?.path == "/api/v1/tags")
            try requireMockCondition(request.httpMethod == "DELETE")
            try requireMockCondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

            let body = try request.jsonBody()
            let tagIDs = try requireValue(body["tagIds"] as? [Any]).compactMap { $0 as? Int }
            try requireMockCondition(tagIDs == [5, 9])

            return try response("""
            {
              "response": 2
            }
            """, for: request)
        }

        let deletedCount = try await client.deleteTags(ids: [5, 9])

        #expect(deletedCount == 2)
    }

    @Test func rejectedTagMergesPersistPerServerAndCanBeReset() async throws {
        let suite = "TagMergeRejections-\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let server = try #require(URL(string: "https://linkwarden.example.com"))
        let credentials = LinkwardenCredentials(baseURL: server, apiKey: "test-token")
        let session = makeSession { request in
            try response(#"{"response":[{"id":10,"name":"Swift","ownerId":1},{"id":20,"name":"swift","ownerId":1}]}"#, for: request)
        }
        let cache = try LinkwardenLibraryCache(isStoredInMemory: true)
        let firstStore = LinkwardenStore(credentials: credentials, session: session, preferences: preferences, libraryCache: cache)
        await firstStore.scanTagMergeSuggestions()
        #expect(firstStore.tagMergeSuggestions.count == 1)
        firstStore.reverseCurrentTagMergeSuggestion()
        firstStore.rejectCurrentTagMergeSuggestion()

        let reopenedStore = LinkwardenStore(credentials: credentials, session: session, preferences: preferences, libraryCache: cache)
        await reopenedStore.scanTagMergeSuggestions()
        #expect(reopenedStore.tagMergeSuggestions.isEmpty)

        let otherCredentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://other.example.com")), apiKey: "test-token")
        let otherStore = LinkwardenStore(credentials: otherCredentials, session: session, preferences: preferences, libraryCache: cache)
        await otherStore.scanTagMergeSuggestions()
        #expect(otherStore.tagMergeSuggestions.count == 1)
        otherStore.rejectCurrentTagMergeSuggestion()

        reopenedStore.resetRejectedTagMerges()
        await reopenedStore.scanTagMergeSuggestions()
        #expect(reopenedStore.tagMergeSuggestions.count == 1)
        await otherStore.scanTagMergeSuggestions()
        #expect(otherStore.tagMergeSuggestions.isEmpty)
    }

    @Test func rejectingOneTagPairAllowsOtherMatches() {
        let candidates = [
            MergeCandidate(id: 1, name: "swift", count: 10),
            MergeCandidate(id: 2, name: "swift", count: 5),
            MergeCandidate(id: 3, name: "swift", count: 1)
        ]
        let suggestions = MergeSuggestionFinder.suggestions(for: candidates, excluding: [MergePair(1, 2)])
        #expect(suggestions.count == 1)
        #expect(suggestions.first.map { MergePair($0.sourceID, $0.targetID) } != MergePair(1, 2))
    }

    @Test func collectionMergeDirectionCanBeReversed() throws {
        let store = LinkwardenStore(libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))
        let source = LinkwardenCollection(id: 10, name: "Source", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 1, count: .init(links: 2))
        let target = LinkwardenCollection(id: 20, name: "Target", description: nil, color: nil, parentId: nil, isPublic: true, ownerId: 1, count: .init(links: 5))
        store.collectionMergeSuggestions = [CollectionMergeSuggestion(source: source, target: target, score: 0.9)]

        store.reverseCurrentCollectionMergeSuggestion()
        #expect(store.currentCollectionMergeSuggestion?.source == target)
        #expect(store.currentCollectionMergeSuggestion?.target == source)
        #expect(store.currentCollectionMergeSuggestion?.score == 0.9)
        store.isApplyingCollectionMergeSuggestion = true
        store.reverseCurrentCollectionMergeSuggestion()
        #expect(store.currentCollectionMergeSuggestion?.source == target)
        store.isApplyingCollectionMergeSuggestion = false
        store.reverseCurrentCollectionMergeSuggestion()
        #expect(store.currentCollectionMergeSuggestion?.source == source)
        #expect(store.currentCollectionMergeSuggestion?.target == target)
        store.currentCollectionMergeSuggestionIndex = 1
        store.reverseCurrentCollectionMergeSuggestion()
        #expect(store.collectionMergeSuggestions.count == 1)
    }

    @Test func reversedCollectionMergeMovesLinksToNewTarget() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let recorder = TagMergeRequestRecorder()
        let session = makeSession { request in
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/api/v1/links"):
                let items = URLComponents(url: try requireValue(request.url), resolvingAgainstBaseURL: false)?.queryItems
                try requireMockCondition(items?.first(where: { $0.name == "collectionId" })?.value == "20")
                recorder.recordFetch()
                return try response(#"{"response":[{"id":42,"name":"Example","url":"https://example.com","collectionId":20}]}"#, for: request)
            case ("PUT", "/api/v1/links/42"):
                let body = try request.jsonBody()
                let collection = try requireValue(body["collection"] as? [String: Any])
                try requireMockCondition(collection["id"] as? Int == 10)
                recorder.recordUpdate()
                return try response(#"{"response":{"id":42,"name":"Example","url":"https://example.com","collectionId":10}}"#, for: request)
            case ("DELETE", "/api/v1/collections/20"):
                recorder.recordDelete()
                return try response(#"{"response":{"id":20,"name":"Target"}}"#, for: request)
            case ("GET", "/api/v1/collections"):
                return try response(#"{"response":[{"id":10,"name":"Source","ownerId":1}]}"#, for: request)
            case ("GET", "/api/v1/tags"):
                return try response(#"{"response":[]}"#, for: request)
            case ("GET", "/api/v1/search"):
                return try response(#"{"data":{"nextCursor":null,"links":[]}}"#, for: request)
            default:
                throw TestAPIError.unexpectedRequest("unexpected endpoint")
            }
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))
        let source = LinkwardenCollection(id: 10, name: "Source", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 1, count: nil)
        let target = LinkwardenCollection(id: 20, name: "Target", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 1, count: nil)
        store.collectionMergeSuggestions = [CollectionMergeSuggestion(source: source, target: target, score: 0.9)]

        store.reverseCurrentCollectionMergeSuggestion()
        await store.acceptCurrentCollectionMergeSuggestion()
        #expect(recorder.counts == [1, 1, 1])
        #expect(store.acceptedCollectionMergeSuggestions == 1)
        #expect(store.collectionMergeSuggestionsStep == .finished)
    }

    @Test func rejectedCollectionMergesPersistSeparatelyAndCanBeReset() async throws {
        let suite = "CollectionMergeRejections-\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let session = makeSession { request in
            try response(#"{"response":[{"id":10,"name":"Swift","ownerId":1},{"id":20,"name":"swift","ownerId":1}]}"#, for: request)
        }
        let cache = try LinkwardenLibraryCache(isStoredInMemory: true)
        let firstStore = LinkwardenStore(credentials: credentials, session: session, preferences: preferences, libraryCache: cache)
        await firstStore.scanCollectionMergeSuggestions()
        #expect(firstStore.collectionMergeSuggestions.count == 1)
        firstStore.reverseCurrentCollectionMergeSuggestion()
        firstStore.rejectCurrentCollectionMergeSuggestion()

        let reopenedStore = LinkwardenStore(credentials: credentials, session: session, preferences: preferences, libraryCache: cache)
        await reopenedStore.scanCollectionMergeSuggestions()
        #expect(reopenedStore.collectionMergeSuggestions.isEmpty)
        await reopenedStore.scanTagMergeSuggestions()
        #expect(reopenedStore.tagMergeSuggestions.count == 1)

        let otherCredentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://other.example.com")), apiKey: "test-token")
        let otherStore = LinkwardenStore(credentials: otherCredentials, session: session, preferences: preferences, libraryCache: cache)
        await otherStore.scanCollectionMergeSuggestions()
        #expect(otherStore.collectionMergeSuggestions.count == 1)
        otherStore.rejectCurrentCollectionMergeSuggestion()

        reopenedStore.resetRejectedCollectionMerges()
        await reopenedStore.scanCollectionMergeSuggestions()
        #expect(reopenedStore.collectionMergeSuggestions.count == 1)
        await otherStore.scanCollectionMergeSuggestions()
        #expect(otherStore.collectionMergeSuggestions.isEmpty)
    }

    @Test func reversingTagSuggestionSwapsAndRestoresDirection() throws {
        let store = LinkwardenStore(libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))
        let source = LinkwardenTag(id: 10, name: "source", ownerId: 1, count: .init(links: 2))
        let target = LinkwardenTag(id: 20, name: "target", ownerId: 1, count: .init(links: 5))
        store.tagMergeSuggestions = [TagMergeSuggestion(source: source, target: target, score: 0.9)]

        store.reverseCurrentTagMergeSuggestion()
        #expect(store.currentTagMergeSuggestion?.source == target)
        #expect(store.currentTagMergeSuggestion?.target == source)
        #expect(store.currentTagMergeSuggestion?.score == 0.9)

        store.isApplyingTagMergeSuggestion = true
        store.reverseCurrentTagMergeSuggestion()
        #expect(store.currentTagMergeSuggestion?.source == target)

        store.isApplyingTagMergeSuggestion = false
        store.reverseCurrentTagMergeSuggestion()
        #expect(store.currentTagMergeSuggestion?.source == source)
        #expect(store.currentTagMergeSuggestion?.target == target)

        store.currentTagMergeSuggestionIndex = 1
        store.reverseCurrentTagMergeSuggestion()
        #expect(store.tagMergeSuggestions.count == 1)
    }

    @Test func acceptingReversedTagSuggestionMovesLinksAndDeletesNewSource() async throws {
        let credentials = LinkwardenCredentials(baseURL: try #require(URL(string: "https://linkwarden.example.com")), apiKey: "test-token")
        let recorder = TagMergeRequestRecorder()
        let session = makeSession { request in
            let path = request.url?.path
            switch (request.httpMethod, path) {
            case ("GET", "/api/v1/links"):
                let items = URLComponents(url: try requireValue(request.url), resolvingAgainstBaseURL: false)?.queryItems
                try requireMockCondition(items?.first(where: { $0.name == "tagId" })?.value == "20")
                recorder.recordFetch()
                return try response(#"{"response":[{"id":42,"name":"Example","url":"https://example.com","tags":[{"id":20,"name":"target","ownerId":1}]}]}"#, for: request)
            case ("PUT", "/api/v1/links/42"):
                let body = try request.jsonBody()
                let tags = try requireValue(body["tags"] as? [[String: Any]])
                try requireMockCondition(tags.compactMap { $0["id"] as? Int } == [10])
                recorder.recordUpdate()
                return try response(#"{"response":{"id":42,"name":"Example","url":"https://example.com","tags":[{"id":10,"name":"source","ownerId":1}]}}"#, for: request)
            case ("DELETE", "/api/v1/tags"):
                let body = try request.jsonBody()
                try requireMockCondition(body["tagIds"] as? [Int] == [20])
                recorder.recordDelete()
                return try response(#"{"response":1}"#, for: request)
            case ("GET", "/api/v1/collections"):
                return try response(#"{"response":[]}"#, for: request)
            case ("GET", "/api/v1/tags"):
                return try response(#"{"response":[{"id":10,"name":"source","ownerId":1}]}"#, for: request)
            case ("GET", "/api/v1/search"):
                return try response(#"{"data":{"nextCursor":null,"links":[]}}"#, for: request)
            default:
                throw TestAPIError.unexpectedRequest("unexpected endpoint")
            }
        }
        let store = LinkwardenStore(credentials: credentials, session: session, libraryCache: try LinkwardenLibraryCache(isStoredInMemory: true))
        let source = LinkwardenTag(id: 10, name: "source", ownerId: 1, count: nil)
        let target = LinkwardenTag(id: 20, name: "target", ownerId: 1, count: nil)
        store.tagMergeSuggestions = [TagMergeSuggestion(source: source, target: target, score: 0.9)]

        store.reverseCurrentTagMergeSuggestion()
        await store.acceptCurrentTagMergeSuggestion()

        #expect(recorder.counts == [1, 1, 1])
        #expect(store.acceptedTagMergeSuggestions == 1)
        #expect(store.tagMergeSuggestionsStep == .finished)
    }

    @Test func mergeSuggestionsMatchCasePunctuationAndDiacritics() throws {
        let suggestions = MergeSuggestionFinder.suggestions(for: [
            MergeCandidate(id: 1, name: "Cafe Links", count: 12),
            MergeCandidate(id: 2, name: "café-links", count: 3),
            MergeCandidate(id: 3, name: "Hardware", count: 8)
        ])

        let suggestion = try requireValue(suggestions.first)
        #expect(suggestions.count == 1)
        #expect(suggestion.sourceID == 2)
        #expect(suggestion.targetID == 1)
        #expect(suggestion.score == 1)
    }

    @Test func mergeSuggestionsMatchSmallTypos() throws {
        let suggestions = MergeSuggestionFinder.suggestions(for: [
            MergeCandidate(id: 10, name: "development", count: 2),
            MergeCandidate(id: 11, name: "developement", count: 9)
        ])

        let suggestion = try requireValue(suggestions.first)
        #expect(suggestions.count == 1)
        #expect(suggestion.sourceID == 10)
        #expect(suggestion.targetID == 11)
        #expect(suggestion.score >= 0.76)
    }

    @Test func mergeSuggestionsUseContainmentForNameVariants() throws {
        let suggestions = MergeSuggestionFinder.suggestions(for: [
            MergeCandidate(id: 20, name: "swift", count: 1),
            MergeCandidate(id: 21, name: "swift programming", count: 6)
        ])

        let suggestion = try requireValue(suggestions.first)
        #expect(suggestions.count == 1)
        #expect(suggestion.sourceID == 20)
        #expect(suggestion.targetID == 21)
        #expect(suggestion.score >= 0.84)
    }

    @Test func mergeSuggestionsIgnoreDissimilarNames() {
        let suggestions = MergeSuggestionFinder.suggestions(for: [
            MergeCandidate(id: 30, name: "swift", count: 4),
            MergeCandidate(id: 31, name: "recipes", count: 4),
            MergeCandidate(id: 32, name: "finance", count: 4)
        ])

        #expect(suggestions.isEmpty)
    }

    @Test func mergeSuggestionsTargetHigherCountAndSortByScore() throws {
        let suggestions = MergeSuggestionFinder.suggestions(for: [
            MergeCandidate(id: 40, name: "macos", count: 1),
            MergeCandidate(id: 41, name: "mac os", count: 10),
            MergeCandidate(id: 42, name: "macosx", count: 2)
        ])

        let firstSuggestion = try requireValue(suggestions.first)
        #expect(suggestions.count == 1)
        #expect(firstSuggestion.sourceID == 40)
        #expect(firstSuggestion.targetID == 41)
        #expect(firstSuggestion.score == 1)
        #expect(suggestions.map(\.score) == suggestions.map(\.score).sorted(by: >))
    }

    @Test func mergeSuggestionsDoNotReuseCandidates() {
        let suggestions = MergeSuggestionFinder.suggestions(for: [
            MergeCandidate(id: 50, name: "research", count: 2),
            MergeCandidate(id: 51, name: "re-search", count: 10),
            MergeCandidate(id: 52, name: "research links", count: 1),
            MergeCandidate(id: 53, name: "recipes", count: 5)
        ])

        let usedIDs = suggestions.flatMap { [$0.sourceID, $0.targetID] }
        #expect(usedIDs.count == Set(usedIDs).count)
    }

    @Test func linkDuplicateFinderNormalizesURLsAndMergesTags() throws {
        let researchCollection = LinkwardenCollection(id: 7, name: "Research", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 1, count: .init(links: 10))
        let articlesCollection = LinkwardenCollection(id: 8, name: "Articles", description: nil, color: nil, parentId: nil, isPublic: false, ownerId: 1, count: .init(links: 2))
        let swiftTag = LinkwardenTag(id: 5, name: "swift", ownerId: 1, count: nil)
        let researchTag = LinkwardenTag(id: 6, name: "research", ownerId: 1, count: nil)
        let macTag = LinkwardenTag(id: 9, name: "mac", ownerId: 1, count: nil)

        let groups = LinkDuplicateFinder.groups(
            in: [
                testLink(id: 1, url: "https://www.example.com/path?utm_source=newsletter", collection: researchCollection, tags: [swiftTag]),
                testLink(id: 2, url: "https://example.com/path", collection: articlesCollection, tags: [macTag]),
                testLink(id: 3, url: "https://example.com/other", collection: nil, tags: [])
            ],
            collections: [researchCollection, articlesCollection],
            tags: [swiftTag, researchTag, macTag]
        )

        let group = try requireValue(groups.first)
        #expect(groups.count == 1)
        #expect(group.links.map(\.id) == [1, 2])
        #expect(group.linksToDeleteCount == 1)
        #expect(group.defaultCollection?.id == 7)
        #expect(group.collectionOptions.map(\.id) == [8, 7])
        #expect(group.tags.map(\.id).sorted() == [5, 9])
    }

    @Test func linkDuplicateFinderIgnoresDistinctURLs() {
        let groups = LinkDuplicateFinder.groups(
            in: [
                testLink(id: 1, url: "https://example.com/one", collection: nil, tags: []),
                testLink(id: 2, url: "https://example.com/two", collection: nil, tags: [])
            ],
            collections: [],
            tags: []
        )

        #expect(groups.isEmpty)
    }

    @Test func linkDuplicateFinderReportsAnalysisProgress() async {
        var progressUpdates: [(analyzedLinks: Int, totalLinks: Int)] = []
        _ = await LinkDuplicateFinder.groups(
            in: [
                testLink(id: 1, url: "https://example.com/one", collection: nil, tags: []),
                testLink(id: 2, url: "https://example.com/two", collection: nil, tags: []),
                testLink(id: 3, url: "https://example.com/two?utm_source=newsletter", collection: nil, tags: [])
            ],
            collections: [],
            tags: []
        ) { analyzedLinks, totalLinks in
            progressUpdates.append((analyzedLinks, totalLinks))
        }

        #expect(progressUpdates.last?.analyzedLinks == 6)
        #expect(progressUpdates.last?.totalLinks == 6)
    }
}

private enum TestAPIError: Error {
    case missingHandler
    case invalidBody
    case unexpectedRequest(String)
    case missingAuthorization
}

private final class TagMergeRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values = [0, 0, 0]

    var counts: [Int] { lock.withLock { values } }
    func recordFetch() { lock.withLock { values[0] += 1 } }
    func recordUpdate() { lock.withLock { values[1] += 1 } }
    func recordDelete() { lock.withLock { values[2] += 1 } }
}

private final class LinkEditRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var fetchCount = 0
    private var updates = 0

    var linkFetchCount: Int {
        lock.withLock { fetchCount }
    }

    var updateCount: Int {
        lock.withLock { updates }
    }

    func nextServerName() -> String {
        lock.withLock {
            defer { fetchCount += 1 }
            return fetchCount == 0 ? "Original" : "Changed by someone else"
        }
    }

    func recordLinkFetch() {
        lock.withLock {
            fetchCount += 1
        }
    }

    func recordUpdate() {
        lock.withLock {
            updates += 1
        }
    }
}

private final class PreservedFormatActionRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var archiveRequests = 0
    private var formats: [Int] = []
    private var openedPreservedURLs: [URL] = []
    private var downloadDestinations: [URL] = []

    var archiveRequestCount: Int {
        lock.withLock { archiveRequests }
    }

    var requestedFormats: [Int] {
        lock.withLock { formats }
    }

    var openedURLs: [URL] {
        lock.withLock { openedPreservedURLs }
    }

    var downloadedFiles: [String: Data] {
        lock.withLock {
            Dictionary(uniqueKeysWithValues: downloadDestinations.compactMap { destination in
                guard let data = try? Data(contentsOf: destination) else { return nil }
                return (destination.pathExtension, data)
            })
        }
    }

    func recordArchiveRequest() {
        lock.withLock {
            archiveRequests += 1
        }
    }

    func recordPreservedFormatRequest(_ format: Int) {
        lock.withLock {
            formats.append(format)
        }
    }

    func recordOpenedURL(_ url: URL) {
        lock.withLock {
            openedPreservedURLs.append(url)
        }
    }

    func recordDownloadDestination(_ url: URL) {
        lock.withLock {
            downloadDestinations.append(url)
        }
    }
}

private func makeClient(handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)) -> LinkwardenAPIClient {
    let session = makeSession(handler: handler)
    let credentials = LinkwardenCredentials(baseURL: URL(string: "https://linkwarden.example.com")!, apiKey: "test-token")
    return LinkwardenAPIClient(credentials: credentials, session: session)
}

private func makeSession(handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)) -> URLSession {
    MockURLProtocol.handler = handler
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: configuration)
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

private func testLink(
    id: Int,
    url: String,
    collection: LinkwardenCollection?,
    tags: [LinkwardenTag]
) -> LinkwardenLink {
    LinkwardenLink(
        id: id,
        name: "Link \(id)",
        type: "url",
        description: nil,
        collectionId: collection?.id,
        url: url,
        textContent: nil,
        preview: nil,
        image: nil,
        pdf: nil,
        readable: nil,
        monolith: nil,
        lastPreserved: nil,
        createdAt: nil,
        updatedAt: nil,
        tags: tags,
        collection: collection
    )
}

private func preservedTestLink() -> LinkwardenLink {
    LinkwardenLink(
        id: 42,
        name: "Preserved Link",
        type: "url",
        description: nil,
        collectionId: nil,
        url: "https://example.com",
        textContent: nil,
        preview: nil,
        image: "archives/42.jpg",
        pdf: "archives/42.pdf",
        readable: "archives/42.json",
        monolith: "archives/42.html",
        lastPreserved: nil,
        createdAt: nil,
        updatedAt: nil,
        tags: nil,
        collection: nil
    )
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

private final class HangingScanURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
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
