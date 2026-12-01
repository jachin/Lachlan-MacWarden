import Foundation
import SwiftUI

@main
struct Lachlan_MacWardenApp: App {
    @State private var store: LinkwardenStore
    @AppStorage("activityLogIsVisible") private var isActivityLogPresented = false
    @AppStorage("activityLogWidth") private var activityLogWidth = 320.0

    init() {
        _store = State(initialValue: UITestLinkwardenAPI.makeStore())
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                store: store,
                isActivityLogPresented: $isActivityLogPresented,
                activityLogWidth: $activityLogWidth
            )
        }
        .windowResizability(.contentMinSize)
        .commands {
            LinkwardenCommands(
                store: store,
                isActivityLogPresented: $isActivityLogPresented
            )
        }

        Settings {
            PreferencesView(store: store)
        }
    }
}

private struct PreferencesView: View {
    let store: LinkwardenStore

    var body: some View {
        Form {
            Section("Tag Merge Suggestions") {
                Text("Rejected tag pairs are remembered for this server. Reset them to include them in future scans.")
                    .foregroundStyle(.secondary)

                Button(role: .destructive) {
                    store.resetRejectedTagMerges()
                } label: {
                    Label("Reset Rejected Tag Merges", systemImage: "arrow.counterclockwise")
                }
                .disabled(!store.isConnected || store.isScanningTagMergeSuggestions)
                .accessibilityIdentifier("resetRejectedTagMergesButton")
            }

            Section("Collection Merge Suggestions") {
                Text("Rejected collection pairs are remembered for this server. Reset them to include them in future scans.")
                    .foregroundStyle(.secondary)

                Button(role: .destructive) {
                    store.resetRejectedCollectionMerges()
                } label: {
                    Label("Reset Rejected Collection Merges", systemImage: "arrow.counterclockwise")
                }
                .disabled(!store.isConnected || store.isScanningCollectionMergeSuggestions)
                .accessibilityIdentifier("resetRejectedCollectionMergesButton")
            }

            Section("Dead Link Checker") {
                Text("Failed URLs are cached for one day so repeated scans do not retest them.")
                    .foregroundStyle(.secondary)

                Button(role: .destructive) {
                    store.clearDeadLinkCache()
                } label: {
                    Label("Clear Dead Link Cache", systemImage: "trash")
                }
                .accessibilityIdentifier("clearDeadLinkCacheButton")
            }
        }
        .formStyle(.grouped)
        .scenePadding()
        .frame(width: 420)
    }
}

@MainActor
private struct LinkwardenCommands: Commands {
    let store: LinkwardenStore
    @Binding var isActivityLogPresented: Bool

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button {
                store.prepareAddLink()
            } label: {
                Label("New Link", systemImage: "plus")
            }
            .keyboardShortcut("n", modifiers: .command)
        }

        CommandGroup(after: .sidebar) {
            Toggle("Activity Log", isOn: $isActivityLogPresented)
                .keyboardShortcut("l", modifiers: [.command, .option])
        }

        CommandMenu("Link") {
            Button {
                Task { await store.prepareEditSelectedLink() }
            } label: {
                Label("Edit", systemImage: "square.and.pencil")
            }
            .disabled(store.selectedLink == nil)

            Button(role: .destructive) {
                Task { await store.deleteSelectedLink() }
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .disabled(store.selectedLink == nil)

            Divider()

            Button {
                store.requestSelectedLinkPreservation()
            } label: {
                Label("Preserve Again…", systemImage: "arrow.clockwise")
            }
            .disabled(store.selectedLink == nil || store.isPreservingSelectedLink)

            Menu("Open Preserved Format") {
                ForEach(store.selectedLink?.preservedFormats ?? []) { format in
                    Button {
                        Task { await store.openSelectedPreservedFormat(format) }
                    } label: {
                        Label(format.title, systemImage: format.systemImage)
                    }
                }
            }
            .disabled(store.selectedLink?.preservedFormats.isEmpty != false || store.isOpeningPreservedFormat)

        }
    }
}

private enum UITestLinkwardenAPI {
    static func makeStore() -> LinkwardenStore {
        guard ProcessInfo.processInfo.arguments.contains("UITestMockAPI") else {
            return LinkwardenStore()
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let credentials = LinkwardenCredentials(
            baseURL: URL(string: "https://mock.linkwarden.test")!,
            apiKey: ""
        )
        return LinkwardenStore(credentials: credentials, session: session)
    }

    private final class MockURLProtocol: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool {
            true
        }

        override class func canonicalRequest(for request: URLRequest) -> URLRequest {
            request
        }

        override func startLoading() {
            guard let url = request.url else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }

            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: responseData(for: request))
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}

        private func responseData(for request: URLRequest) -> Data {
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            let json: String
            switch (method, path) {
            case ("GET", "/api/v1/collections"):
                if ProcessInfo.processInfo.arguments.contains("UITestManyCollections") {
                    let collections = (1...100).map { #"{"id":\#($0),"name":"Collection \#($0)","ownerId":1}"# }
                    json = #"{"response":["# + collections.joined(separator: ",") + "]}"
                } else {
                    json = #"{"response":[{"id":1,"name":"Mock Collection","ownerId":1,"_count":{"links":2}}]}"#
                }
            case ("GET", "/api/v1/tags"):
                json = #"{"data":{"nextCursor":null,"tags":[{"id":10,"name":"swift","ownerId":1,"_count":{"links":2}},{"id":11,"name":"testing","ownerId":1,"_count":{"links":1}}]}}"#
            case ("GET", "/api/v1/search"):
                json = #"{"data":{"nextCursor":null,"links":[{"id":101,"name":"Mock Duplicate","type":"url","url":"https://example.com/article?utm_source=ui-test","collectionId":1,"collection":{"id":1,"name":"Mock Collection","ownerId":1},"tags":[{"id":10,"name":"swift","ownerId":1}]},{"id":102,"name":"Mock Duplicate","type":"url","url":"https://www.example.com/article","collectionId":1,"collection":{"id":1,"name":"Mock Collection","ownerId":1},"tags":[{"id":11,"name":"testing","ownerId":1}]}]}}"#
            case ("PUT", "/api/v1/links/101"):
                json = #"{"response":{"id":101,"name":"Mock Duplicate","type":"url","url":"https://example.com/article","collectionId":1,"collection":{"id":1,"name":"Mock Collection","ownerId":1},"tags":[{"id":10,"name":"swift","ownerId":1},{"id":11,"name":"testing","ownerId":1}]}}"#
            case ("DELETE", "/api/v1/links"):
                json = #"{"response":{"count":1}}"#
            default:
                json = #"{"response":[]}"#
            }

            return Data(json.utf8)
        }
    }
}
