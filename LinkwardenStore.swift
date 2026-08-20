import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class LinkwardenStore {
    var serverURLString = "https://linkwarden.app"
    var apiKey = ""
    var links: [LinkwardenLink] = []
    var collections: [LinkwardenCollection] = []
    var tags: [LinkwardenTag] = []
    var selectedScope: LinkScope = .all
    var selectedLink: LinkwardenLink?
    var searchText = ""
    var statusMessage: String?
    var isLoading = false
    var isAddingLink = false
    var isEditingLink = false
    var isUpdatingLink = false
    var isEmptyCollectionsToolPresented = false
    var emptyCollectionsStep: EmptyCollectionsStep = .scan
    var emptyCollectionCandidates: [LinkwardenCollection] = []
    var selectedEmptyCollectionIDs: Set<Int> = []
    var isScanningEmptyCollections = false
    var isDeletingEmptyCollections = false
    var emptyCollectionsDeletedCount = 0
    var emptyCollectionsFailedCount = 0
    var emptyCollectionsDeleteProgress = 0
    var emptyCollectionsDeleteTotal = 0
    var isConnected = false
    var addDraft = NewLinkDraft()

    private let credentialStore = LinkwardenCredentialStore()
    private var credentials: LinkwardenCredentials?

    init() {
        if let credentials = credentialStore.load() {
            self.credentials = credentials
            serverURLString = credentials.baseURL.absoluteString
            apiKey = credentials.apiKey
            isConnected = true
        }
    }

    var filteredLinks: [LinkwardenLink] {
        links
    }

    var selectedCollection: LinkwardenCollection? {
        guard case .collection(let id) = selectedScope else { return nil }
        return collections.first { $0.id == id }
    }

    var selectedTag: LinkwardenTag? {
        guard case .tag(let id) = selectedScope else { return nil }
        return tags.first { $0.id == id }
    }

    var scopeTitle: String {
        switch selectedScope {
        case .all:
            "All Links"
        case .collection:
            selectedCollection?.name ?? "Collection"
        case .tag:
            selectedTag.map { "#\($0.name)" } ?? "Tag"
        }
    }

    func collectionName(for link: LinkwardenLink) -> String? {
        if let collectionName = link.collection?.name.trimmingCharacters(in: .whitespacesAndNewlines), !collectionName.isEmpty {
            return collectionName
        }

        guard let collectionId = link.collectionId else { return nil }
        return collections.first { $0.id == collectionId }?.name
    }

    func connect() async {
        do {
            let credentials = try LinkwardenCredentials.normalized(baseURLString: serverURLString, apiKey: apiKey)
            try credentialStore.save(credentials)
            self.credentials = credentials
            serverURLString = credentials.baseURL.absoluteString
            apiKey = credentials.apiKey
            isConnected = true
            statusMessage = nil
            await refreshAll()
        } catch {
            handle(error)
        }
    }

    func disconnect() {
        credentialStore.clear()
        credentials = nil
        apiKey = ""
        isConnected = false
        links = []
        collections = []
        tags = []
        selectedLink = nil
        statusMessage = nil
    }

    func refreshAll() async {
        guard let client = client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            async let fetchedCollections = client.collections()
            async let fetchedTags = client.tags()
            collections = try await fetchedCollections.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            tags = try await fetchedTags.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            try await loadLinks(using: client)
            statusMessage = "Updated \(links.count) links."
        } catch {
            handle(error)
        }
    }

    func loadLinks() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }
        isLoading = true
        defer { isLoading = false }

        do {
            try await loadLinks(using: client)
            statusMessage = nil
        } catch {
            handle(error)
        }
    }

    func selectScope(_ scope: LinkScope) async {
        selectedScope = scope
        selectedLink = nil
        await loadLinks()
    }

    func createLink() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        do {
            let createdLink = try await client.createLink(addDraft)
            addDraft = NewLinkDraft(collection: selectedCollection)
            isAddingLink = false
            if selectedScope.matches(createdLink) {
                links.insert(createdLink, at: 0)
                selectedLink = createdLink
            } else {
                await loadLinks()
            }
            statusMessage = "Added \(createdLink.displayName)."
        } catch {
            handle(error)
        }
    }

    func archiveSelectedLink() async {
        guard let selectedLink, let client else { return }

        do {
            try await client.archiveLink(id: selectedLink.id)
            statusMessage = "Queued preservation for \(selectedLink.displayName)."
            await loadLinks()
        } catch {
            handle(error)
        }
    }

    func deleteSelectedLink() async {
        guard let selectedLink, let client else { return }

        do {
            try await client.deleteLink(id: selectedLink.id)
            links.removeAll { $0.id == selectedLink.id }
            self.selectedLink = links.first
            statusMessage = "Deleted \(selectedLink.displayName)."
        } catch {
            handle(error)
        }
    }

    func openSelectedLink() {
        guard let urlString = selectedLink?.url, let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    func openSelectedArchive() async {
        guard let selectedLink, let client else { return }

        do {
            if let url = try await client.preservedURL(for: selectedLink.id) {
                NSWorkspace.shared.open(url)
            } else {
                statusMessage = "No preserved archive URL was returned."
            }
        } catch {
            handle(error)
        }
    }

    func prepareAddLink() {
        addDraft = NewLinkDraft(collection: selectedCollection)
        isAddingLink = true
    }

    func prepareEmptyCollectionsTool() {
        emptyCollectionsStep = .scan
        emptyCollectionCandidates = []
        selectedEmptyCollectionIDs = []
        emptyCollectionsDeletedCount = 0
        emptyCollectionsFailedCount = 0
        emptyCollectionsDeleteProgress = 0
        emptyCollectionsDeleteTotal = 0
        isEmptyCollectionsToolPresented = true
    }

    func scanEmptyCollections() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isScanningEmptyCollections = true
        defer { isScanningEmptyCollections = false }

        do {
            let fetchedCollections = try await client.collections()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            collections = fetchedCollections
            emptyCollectionCandidates = fetchedCollections.filter { $0.linkCount == 0 }
            selectedEmptyCollectionIDs = Set(emptyCollectionCandidates.map(\.id))
            emptyCollectionsStep = .review
            statusMessage = "Found \(emptyCollectionCandidates.count) empty collections."
        } catch {
            handle(error)
        }
    }

    func confirmEmptyCollectionsDeletion() {
        guard !selectedEmptyCollectionIDs.isEmpty else { return }
        emptyCollectionsStep = .confirm
    }

    func deleteSelectedEmptyCollections() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        let collectionsToDelete = emptyCollectionCandidates.filter { selectedEmptyCollectionIDs.contains($0.id) }
        guard !collectionsToDelete.isEmpty else { return }

        isDeletingEmptyCollections = true
        emptyCollectionsStep = .deleting
        emptyCollectionsDeletedCount = 0
        emptyCollectionsFailedCount = 0
        emptyCollectionsDeleteProgress = 0
        emptyCollectionsDeleteTotal = collectionsToDelete.count
        defer { isDeletingEmptyCollections = false }

        for collection in collectionsToDelete {
            do {
                _ = try await client.deleteCollection(id: collection.id)
                emptyCollectionsDeletedCount += 1
                collections.removeAll { $0.id == collection.id }
                emptyCollectionCandidates.removeAll { $0.id == collection.id }
                selectedEmptyCollectionIDs.remove(collection.id)
                if selectedScope == .collection(collection.id) {
                    selectedScope = .all
                    selectedLink = nil
                }
            } catch {
                emptyCollectionsFailedCount += 1
                statusMessage = error.localizedDescription
            }
            emptyCollectionsDeleteProgress += 1
        }

        await loadLinks()
        emptyCollectionsStep = .finished
        statusMessage = "Deleted \(emptyCollectionsDeletedCount) empty collections."
    }

    func cancelEmptyCollectionsTool() {
        guard !isScanningEmptyCollections && !isDeletingEmptyCollections else { return }
        isEmptyCollectionsToolPresented = false
    }

    func prepareEditSelectedLink() {
        guard selectedLink != nil else { return }
        isEditingLink = true
    }

    func updateSelectedLink(name: String, collection: LinkwardenCollection?, tags: [LinkwardenTag]) async {
        guard var link = selectedLink, let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        link.name = name.nilIfBlank
        link.collection = collection
        link.collectionId = collection?.id
        link.tags = tags

        isUpdatingLink = true
        defer { isUpdatingLink = false }

        do {
            var updatedLink = try await client.updateLink(link)
            if updatedLink.collection == nil {
                updatedLink.collection = collection
            }
            updatedLink.collectionId = updatedLink.collectionId ?? collection?.id
            applyUpdatedLink(updatedLink)
            isEditingLink = false
            try await refreshMetadata(using: client)
            statusMessage = "Saved \(updatedLink.displayName)."
        } catch {
            handle(error)
        }
    }

    private var client: LinkwardenAPIClient? {
        credentials.map { LinkwardenAPIClient(credentials: $0) }
    }

    private func applyUpdatedLink(_ updatedLink: LinkwardenLink) {
        if selectedScope.matches(updatedLink) {
            if let index = links.firstIndex(where: { $0.id == updatedLink.id }) {
                links[index] = updatedLink
            } else {
                links.insert(updatedLink, at: 0)
            }
            selectedLink = updatedLink
        } else {
            links.removeAll { $0.id == updatedLink.id }
            selectedLink = links.first
        }
    }

    private func refreshMetadata(using client: LinkwardenAPIClient) async throws {
        async let fetchedCollections = client.collections()
        async let fetchedTags = client.tags()
        collections = try await fetchedCollections.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        tags = try await fetchedTags.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func loadLinks(using client: LinkwardenAPIClient) async throws {
        switch selectedScope {
        case .all:
            let page = try await client.searchLinks(query: searchText)
            links = page.links
        case .collection(let id):
            links = try await client.links(collectionId: id, query: searchText)
        case .tag(let id):
            links = try await client.links(tagId: id, query: searchText)
        }

        if let selectedLink, let updatedSelection = links.first(where: { $0.id == selectedLink.id }) {
            self.selectedLink = updatedSelection
        } else {
            selectedLink = links.first
        }
    }

    private func handle(_ error: Error) {
        statusMessage = error.localizedDescription
    }
}

enum EmptyCollectionsStep {
    case scan
    case review
    case confirm
    case deleting
    case finished
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum LinkScope: Hashable, Identifiable {
    case all
    case collection(Int)
    case tag(Int)

    var id: String {
        switch self {
        case .all:
            "all"
        case .collection(let id):
            "collection-\(id)"
        case .tag(let id):
            "tag-\(id)"
        }
    }

    func matches(_ link: LinkwardenLink) -> Bool {
        switch self {
        case .all:
            true
        case .collection(let id):
            link.collectionId == id || link.collection?.id == id
        case .tag(let id):
            link.tags?.contains { $0.id == id } == true
        }
    }
}
