import AppKit
import Foundation
import Observation
import OSLog

private let linkwardenActionLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.example.LachlanMacWarden",
    category: "Actions"
)

struct ActivityLogEntry: Identifiable, Equatable {
    enum Level: Equatable {
        case info
        case error

        var systemImage: String {
            switch self {
            case .info:
                "info.circle"
            case .error:
                "exclamationmark.triangle"
            }
        }
    }

    let id = UUID()
    let timestamp: Date
    let message: String
    let level: Level
}

enum WorkspaceTool: CaseIterable, Hashable {
    case tagManager, tagMerge, collectionMerge, deduplicate, deadLinks, emptyTags, emptyCollections

    var title: String {
        switch self {
        case .tagManager: "Tag Manager"
        case .tagMerge: "Tag Merge Suggestions"
        case .collectionMerge: "Collection Merge Suggestions"
        case .deduplicate: "Deduplicate Links"
        case .deadLinks: "Find Dead Links"
        case .emptyTags: "Delete Empty Tags"
        case .emptyCollections: "Delete Empty Collections"
        }
    }

    var symbol: String {
        switch self {
        case .tagManager, .tagMerge: "tag"
        case .collectionMerge: "folder"
        case .deduplicate: "link.badge.plus"
        case .deadLinks: "exclamationmark.magnifyingglass"
        case .emptyTags: "tag.slash"
        case .emptyCollections: "folder.badge.minus"
        }
    }

    var accessibilityID: String {
        switch self {
        case .deduplicate: "deduplicateLinksButton"
        case .deadLinks: "findDeadLinksButton"
        default: "tool-\(self)"
        }
    }
}

@MainActor
@Observable
final class LinkwardenStore {
    var serverURLString = "https://linkwarden.app"
    var apiKey = ""
    var links: [LinkwardenLink] = []
    var collections: [LinkwardenCollection] = []
    var tags: [LinkwardenTag] = []
    var selectedScope: LinkScope = .all
    var selectedTool: WorkspaceTool?
    var selectedLink: LinkwardenLink?
    var searchText = ""
    var statusMessage: String? {
        didSet {
            let level = nextStatusMessageLevel
            nextStatusMessageLevel = .info
            guard statusMessage != oldValue, let statusMessage else { return }
            appendActivity(message: statusMessage, level: level)
        }
    }
    private(set) var activityLog: [ActivityLogEntry] = []
    var isLoading = false
    var isAddingLink = false
    var isEditingLink = false
    var isUpdatingLink = false
    var isPreservingSelectedLink = false
    var isOpeningPreservedFormat = false
    var isPreserveConfirmationPresented = false
    private var editingBaseline: LinkwardenLink?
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
    var isEmptyTagsToolPresented = false
    var emptyTagsStep: EmptyTagsStep = .scan
    var emptyTagCandidates: [LinkwardenTag] = []
    var selectedEmptyTagIDs: Set<Int> = []
    var isScanningEmptyTags = false
    var isDeletingEmptyTags = false
    var emptyTagsDeletedCount = 0
    var emptyTagsDeleteProgress = 0
    var emptyTagsDeleteTotal = 0
    var isTagManagerPresented = false
    var tagManagerMode: TagManagerMode = .delete
    var selectedTagManagerTagIDs: Set<Int> = []
    var tagManagerRenameTagID = -1
    var tagManagerRenameName = ""
    var tagManagerMergeTargetID = -1
    var selectedTagManagerMergeSourceIDs: Set<Int> = []
    var tagManagerProgress = 0
    var tagManagerProgressTotal = 0
    var isTagManagerWorking = false
    var tagManagerSummary: String?
    var isTagMergeSuggestionsPresented = false
    var tagMergeSuggestionsStep: MergeSuggestionsStep = .scan
    var tagMergeSuggestions: [TagMergeSuggestion] = []
    var currentTagMergeSuggestionIndex = 0
    var acceptedTagMergeSuggestions = 0
    var rejectedTagMergeSuggestions = 0
    var isScanningTagMergeSuggestions = false
    var isApplyingTagMergeSuggestion = false
    var tagMergeSuggestionProgress = 0
    var tagMergeSuggestionProgressTotal = 0
    var isCollectionMergeSuggestionsPresented = false
    var collectionMergeSuggestionsStep: MergeSuggestionsStep = .scan
    var collectionMergeSuggestions: [CollectionMergeSuggestion] = []
    var currentCollectionMergeSuggestionIndex = 0
    var acceptedCollectionMergeSuggestions = 0
    var rejectedCollectionMergeSuggestions = 0
    var isScanningCollectionMergeSuggestions = false
    var isApplyingCollectionMergeSuggestion = false
    var collectionMergeSuggestionProgress = 0
    var collectionMergeSuggestionProgressTotal = 0
    var isLinkDeduplicationPresented = false
    var linkDeduplicationStep: LinkDeduplicationStep = .scan
    var linkDuplicateGroups: [LinkDuplicateGroup] = []
    var currentLinkDuplicateGroupIndex = 0
        var linkDeduplicationCollectionID = -1
        var linkDeduplicationLoadProgress = 0
        var linkDeduplicationLoadProgressTotal = 0
        var linkDeduplicationAnalysisProgress = 0
        var linkDeduplicationAnalysisProgressTotal = 0
        var linkDeduplicationProgress = 0
        var linkDeduplicationProgressTotal = 0
        var linkDeduplicationProgressLabel = ""
        var linkDeduplicationActionTitle = ""
        var linkDeduplicationRefreshProgress = 0
        var linkDeduplicationRefreshProgressTotal = 0
        var linkDeduplicationRefreshProgressLabel = ""
        var isScanningLinkDuplicates = false
    var isApplyingLinkDuplicateMerge = false
    var acceptedLinkDuplicateGroups = 0
    var rejectedLinkDuplicateGroups = 0
    var deletedLinkDuplicateGroups = 0
    var deletedDuplicateLinksCount = 0
    var isConnected = false
    var addDraft = NewLinkDraft()
    var isDeadLinkToolPresented = false
    var deadLinkScanStep: DeadLinkScanStep = .scan
    var deadLinkGroups: [DeadLinkGroup] = []
    var currentDeadLinkGroupIndex = 0
    var isScanningDeadLinks = false
    var isDeletingDeadLinkCopies = false
    var deadLinkScanProgress = 0
    var deadLinkScanTotal = 0
    var deadLinkScanError: String?
    private var deadLinkToolRunID = UUID()
    private var deadLinkScanTask: Task<Void, Never>?
    private var toolScanTasks: [WorkspaceTool: Task<Void, Never>] = [:]
    var deletedDeadLinkCount = 0

    private let credentialStore = LinkwardenCredentialStore()
    private var credentials: LinkwardenCredentials?
    private let session: URLSession
    private let preferences: UserDefaults
    private let libraryCache: LinkwardenLibraryCache?
    private let badURLCache: LinkwardenBadURLCache?
    private let preservedFormatDestinationProvider: @MainActor (String) -> URL?
    private let preservedFormatOpener: @MainActor (URL) -> Void
    private var nextStatusMessageLevel: ActivityLogEntry.Level = .info

    init(
        credentials: LinkwardenCredentials? = nil,
        session: URLSession = .shared,
        preferences: UserDefaults = .standard,
        libraryCache: LinkwardenLibraryCache? = nil,
        badURLCache: LinkwardenBadURLCache? = nil,
        preservedFormatDestinationProvider: @escaping @MainActor (String) -> URL? = { suggestedName in
            let panel = NSSavePanel()
            panel.nameFieldStringValue = suggestedName
            guard panel.runModal() == .OK else { return nil }
            return panel.url
        },
        preservedFormatOpener: @escaping @MainActor (URL) -> Void = { url in
            NSWorkspace.shared.open(url)
        }
    ) {
        self.session = session
        self.preferences = preferences
        self.libraryCache = libraryCache ?? (try? LinkwardenLibraryCache())
        self.badURLCache = badURLCache ?? (try? LinkwardenBadURLCache())
        self.preservedFormatDestinationProvider = preservedFormatDestinationProvider
        self.preservedFormatOpener = preservedFormatOpener

        if let credentials {
            self.credentials = credentials
            serverURLString = credentials.baseURL.absoluteString
            apiKey = credentials.apiKey
            isConnected = true
        } else if let credentials = credentialStore.load() {
            self.credentials = credentials
            serverURLString = credentials.baseURL.absoluteString
            apiKey = credentials.apiKey
            isConnected = true
        }

        restoreCachedLibrary()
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
        appendActivity(message: "Connecting to Linkwarden.")
        do {
            let credentials = try LinkwardenCredentials.normalized(baseURLString: serverURLString, apiKey: apiKey)
            try credentialStore.save(credentials)
            self.credentials = credentials
            serverURLString = credentials.baseURL.absoluteString
            apiKey = credentials.apiKey
            isConnected = true
            statusMessage = nil
            appendActivity(message: "Connected to Linkwarden.")
            restoreCachedLibrary()
            await refreshAll()
        } catch {
            handle(error)
        }
    }

    var isToolWorking: Bool {
        isScanningDeadLinks || isDeletingDeadLinkCopies
            || isScanningLinkDuplicates || isApplyingLinkDuplicateMerge
            || isScanningEmptyCollections || isDeletingEmptyCollections
            || isScanningEmptyTags || isDeletingEmptyTags || isTagManagerWorking
            || isScanningTagMergeSuggestions || isApplyingTagMergeSuggestion
            || isScanningCollectionMergeSuggestions || isApplyingCollectionMergeSuggestion
    }

    func disconnect() {
        guard !isToolWorking && !isLoading else { return }
        appendActivity(message: "Disconnected from Linkwarden.")
        credentialStore.clear()
        credentials = nil
        apiKey = ""
        isConnected = false
        links = []
        collections = []
        tags = []
        selectedLink = nil
        selectedTool = nil
        isDeadLinkToolPresented = false
        isLinkDeduplicationPresented = false
        isTagManagerPresented = false
        isTagMergeSuggestionsPresented = false
        isCollectionMergeSuggestionsPresented = false
        isEmptyTagsToolPresented = false
        isEmptyCollectionsToolPresented = false
        deadLinkGroups = []
        linkDuplicateGroups = []
        tagMergeSuggestions = []
        collectionMergeSuggestions = []
        emptyTagCandidates = []
        emptyCollectionCandidates = []
        editingBaseline = nil
        statusMessage = nil
    }

    @discardableResult
    func refreshAll() async -> Bool {
        guard let client = client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return false
        }

        appendActivity(message: "Refreshing links, collections, and tags.")
        isLoading = true
        defer { isLoading = false }

        do {
            async let fetchedCollections = client.collections()
            async let fetchedTags = client.tags()
            async let fetchedLinks = client.allLinks()
            collections = try await fetchedCollections.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            tags = try await fetchedTags.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            let allLinks = try await fetchedLinks
            let didSaveCache: Bool
            do {
                try persistCachedLibrary(links: allLinks)
                didSaveCache = true
            } catch {
                didSaveCache = false
            }
            try await loadLinks(using: client)
            statusMessage = didSaveCache
                ? "Updated \(links.count) links."
                : "Updated \(links.count) links, but couldn't save the local cache."
            return true
        } catch {
            handle(error)
            return false
        }
    }

    func loadLinks() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }
        appendActivity(message: "Loading links for \(scopeTitle).")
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
        guard scope != selectedScope else { return }
        selectedScope = scope
        selectedLink = nil
        appendActivity(message: "Selected \(scopeTitle).")
        await loadLinks()
    }

    func createLink() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        appendActivity(message: "Adding a link.")
        do {
            let createdLink = try await client.createLink(addDraft)
            addDraft = NewLinkDraft(collection: selectedCollection)
            isAddingLink = false
            await refreshAll()
            selectedLink = links.first { $0.id == createdLink.id } ?? selectedLink
            statusMessage = "Added \(createdLink.displayName)."
        } catch {
            handle(error)
        }
    }

    func requestSelectedLinkPreservation() {
        guard let selectedLink, !isPreservingSelectedLink else { return }

        if selectedLink.isPreserved {
            isPreserveConfirmationPresented = true
        } else {
            Task { await refreshSelectedLinkPreservedFormats() }
        }
    }

    func refreshSelectedLinkPreservedFormats() async {
        guard let selectedLink, let client, !isPreservingSelectedLink else { return }

        isPreservingSelectedLink = true
        defer { isPreservingSelectedLink = false }

        do {
            try await client.archiveLink(id: selectedLink.id)
            statusMessage = "Queued preservation for \(selectedLink.displayName)."
        } catch {
            handle(error)
        }
    }

    func deleteSelectedLink() async {
        guard let selectedLink, let client else { return }

        do {
            try await client.deleteLink(id: selectedLink.id)
            await refreshAll()
            statusMessage = "Deleted \(selectedLink.displayName)."
        } catch {
            handle(error)
        }
    }

    func openSelectedLink() {
        guard let urlString = selectedLink?.url, let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    func openSelectedPreservedFormat(_ format: PreservedFormat) async {
        guard let selectedLink, let client, !isOpeningPreservedFormat else { return }

        isOpeningPreservedFormat = true
        defer { isOpeningPreservedFormat = false }

        do {
            let url = try await client.preservedFormatURL(for: selectedLink.id, format: format.rawValue)
            preservedFormatOpener(url)
        } catch LinkwardenAPIError.userContentDomainNotConfigured {
            let suggestedName = selectedLink.preservedFormatFilename(for: format)
            guard let destination = preservedFormatDestinationProvider(suggestedName) else { return }

            do {
                let data = try await client.preservedFormatData(for: selectedLink.id, format: format.rawValue)
                try data.write(to: destination, options: .atomic)
                preservedFormatOpener(destination)
                statusMessage = "Opened \(format.displayTitle) from \(destination.lastPathComponent)."
            } catch {
                handle(error)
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

    func startToolScan(_ tool: WorkspaceTool) {
        guard toolScanTasks[tool] == nil else { return }
        switch tool {
        case .deduplicate: linkDeduplicationStep = .scan
        case .tagMerge: tagMergeSuggestionsStep = .scan
        case .collectionMerge: collectionMergeSuggestionsStep = .scan
        case .emptyTags: emptyTagsStep = .scan
        case .emptyCollections: emptyCollectionsStep = .scan
        case .deadLinks:
            startDeadLinkScan()
            return
        case .tagManager:
            return
        }
        toolScanTasks[tool] = Task {
            switch tool {
            case .deduplicate: await scanLinkDuplicates()
            case .tagMerge: await scanTagMergeSuggestions()
            case .collectionMerge: await scanCollectionMergeSuggestions()
            case .emptyTags: await scanEmptyTags()
            case .emptyCollections: await scanEmptyCollections()
            case .deadLinks, .tagManager: break
            }
            toolScanTasks[tool] = nil
        }
    }

    func stopToolScan(_ tool: WorkspaceTool) {
        toolScanTasks[tool]?.cancel()
    }

    func scanEmptyCollections() async {
        guard !Task.isCancelled else { return }
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isScanningEmptyCollections = true
        defer { isScanningEmptyCollections = false }

        do {
            let fetchedCollections = try await client.collections()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            try Task.checkCancellation()
            collections = fetchedCollections
            emptyCollectionCandidates = fetchedCollections.filter { $0.linkCount == 0 }
            selectedEmptyCollectionIDs = Set(emptyCollectionCandidates.map(\.id))
            emptyCollectionsStep = .review
            statusMessage = "Found \(emptyCollectionCandidates.count) empty collections."
        } catch {
            if !Task.isCancelled { handle(error) }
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

        await refreshAll()
        emptyCollectionsStep = .finished
        statusMessage = "Deleted \(emptyCollectionsDeletedCount) empty collections."
    }

    func cancelEmptyCollectionsTool() {
        guard !isScanningEmptyCollections && !isDeletingEmptyCollections else { return }
        isEmptyCollectionsToolPresented = false
        if selectedTool == .emptyCollections { selectedTool = nil }
    }

    func prepareEmptyTagsTool() {
        emptyTagsStep = .scan
        emptyTagCandidates = []
        selectedEmptyTagIDs = []
        emptyTagsDeletedCount = 0
        emptyTagsDeleteProgress = 0
        emptyTagsDeleteTotal = 0
        isEmptyTagsToolPresented = true
    }

    func scanEmptyTags() async {
        guard !Task.isCancelled else { return }
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isScanningEmptyTags = true
        defer { isScanningEmptyTags = false }

        do {
            let fetchedTags = try await client.tags()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            try Task.checkCancellation()
            tags = fetchedTags
            emptyTagCandidates = fetchedTags.filter { $0.linkCount == 0 }
            selectedEmptyTagIDs = Set(emptyTagCandidates.map(\.id))
            emptyTagsStep = .review
            statusMessage = "Found \(emptyTagCandidates.count) empty tags."
        } catch {
            if !Task.isCancelled { handle(error) }
        }
    }

    func confirmEmptyTagsDeletion() {
        guard !selectedEmptyTagIDs.isEmpty else { return }
        emptyTagsStep = .confirm
    }

    func deleteSelectedEmptyTags() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        let tagIDs = emptyTagCandidates
            .map(\.id)
            .filter { selectedEmptyTagIDs.contains($0) }
            .sorted()
        guard !tagIDs.isEmpty else { return }

        isDeletingEmptyTags = true
        emptyTagsStep = .deleting
        emptyTagsDeletedCount = 0
        emptyTagsDeleteProgress = 0
        emptyTagsDeleteTotal = tagIDs.count
        defer { isDeletingEmptyTags = false }

        do {
            emptyTagsDeletedCount = try await client.deleteTags(ids: tagIDs)
            emptyTagsDeleteProgress = tagIDs.count
            tags.removeAll { tagIDs.contains($0.id) }
            emptyTagCandidates.removeAll { tagIDs.contains($0.id) }
            selectedEmptyTagIDs = []
            if case .tag(let selectedTagID) = selectedScope, tagIDs.contains(selectedTagID) {
                selectedScope = .all
                selectedLink = nil
            }
            await refreshAll()
            emptyTagsStep = .finished
            statusMessage = "Deleted \(emptyTagsDeletedCount) empty tags."
        } catch {
            handle(error)
            emptyTagsStep = .review
        }
    }

    func cancelEmptyTagsTool() {
        guard !isScanningEmptyTags && !isDeletingEmptyTags else { return }
        isEmptyTagsToolPresented = false
        if selectedTool == .emptyTags { selectedTool = nil }
    }

    func prepareTagManager() {
        selectedTagManagerTagIDs = []
        selectedTagManagerMergeSourceIDs = []
        tagManagerRenameTagID = tags.first?.id ?? -1
        tagManagerRenameName = tags.first?.name ?? ""
        tagManagerMergeTargetID = tags.first?.id ?? -1
        tagManagerProgress = 0
        tagManagerProgressTotal = 0
        tagManagerSummary = nil
        isTagManagerPresented = true
    }

    func cancelTagManager() {
        guard !isTagManagerWorking else { return }
        isTagManagerPresented = false
        if selectedTool == .tagManager { selectedTool = nil }
    }

    func tagManagerRenameSelectionChanged() {
        tagManagerRenameName = tags.first { $0.id == tagManagerRenameTagID }?.name ?? ""
        tagManagerSummary = nil
    }

    func deleteSelectedTags() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        let tagIDs = selectedTagManagerTagIDs.sorted()
        guard !tagIDs.isEmpty else { return }

        isTagManagerWorking = true
        tagManagerProgress = 0
        tagManagerProgressTotal = tagIDs.count
        tagManagerSummary = nil
        defer { isTagManagerWorking = false }

        do {
            let deletedCount = try await client.deleteTags(ids: tagIDs)
            tags.removeAll { tagIDs.contains($0.id) }
            links = links.map { link in
                var updatedLink = link
                updatedLink.tags = link.tags?.filter { !tagIDs.contains($0.id) }
                return updatedLink
            }
            selectedTagManagerTagIDs = []
            if case .tag(let selectedTagID) = selectedScope, tagIDs.contains(selectedTagID) {
                selectedScope = .all
                selectedLink = nil
            }
            tagManagerProgress = tagIDs.count
            tagManagerSummary = "Deleted \(deletedCount) tags."
            statusMessage = tagManagerSummary
            await refreshAll()
        } catch {
            handle(error)
        }
    }

    func renameTag() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        let trimmedName = tagManagerRenameName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard tagManagerRenameTagID != -1, !trimmedName.isEmpty else { return }

        isTagManagerWorking = true
        tagManagerProgress = 0
        tagManagerProgressTotal = 1
        tagManagerSummary = nil
        defer { isTagManagerWorking = false }

        do {
            let updatedTag = try await client.updateTag(id: tagManagerRenameTagID, name: trimmedName)
            replaceTag(updatedTag)
            tagManagerRenameName = updatedTag.name
            tagManagerProgress = 1
            tagManagerSummary = "Renamed tag to #\(updatedTag.name)."
            statusMessage = tagManagerSummary
            await refreshAll()
        } catch {
            handle(error)
        }
    }

    func mergeSelectedTags() async {
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        let sourceIDs = selectedTagManagerMergeSourceIDs.subtracting([tagManagerMergeTargetID])
        guard tagManagerMergeTargetID != -1, !sourceIDs.isEmpty else { return }
        guard let targetTag = tags.first(where: { $0.id == tagManagerMergeTargetID }) else { return }

        isTagManagerWorking = true
        tagManagerProgress = 0
        tagManagerProgressTotal = 0
        tagManagerSummary = nil
        defer { isTagManagerWorking = false }

        do {
            try await mergeTags(sourceIDs: sourceIDs, targetTag: targetTag, using: client) { progress, total in
                self.tagManagerProgress = progress
                self.tagManagerProgressTotal = total
            }
            selectedScope = .tag(targetTag.id)
            selectedLink = nil
            tagManagerSummary = "Merged \(sourceIDs.count) tags into #\(targetTag.name)."
            statusMessage = tagManagerSummary
        } catch {
            handle(error)
        }
    }

    func prepareTagMergeSuggestionsTool() {
        tagMergeSuggestionsStep = .scan
        tagMergeSuggestions = []
        currentTagMergeSuggestionIndex = 0
        acceptedTagMergeSuggestions = 0
        rejectedTagMergeSuggestions = 0
        tagMergeSuggestionProgress = 0
        tagMergeSuggestionProgressTotal = 0
        isTagMergeSuggestionsPresented = true
    }

    func scanTagMergeSuggestions() async {
        guard !Task.isCancelled else { return }
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isScanningTagMergeSuggestions = true
        defer { isScanningTagMergeSuggestions = false }

        do {
            let fetchedTags = try await client.tags()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            try Task.checkCancellation()
            tags = fetchedTags
            let candidates = fetchedTags.map { MergeCandidate(id: $0.id, name: $0.name, count: $0.linkCount ?? 0) }
            let suggestions = await MergeSuggestionFinder.cancellableSuggestions(for: candidates, excluding: rejectedTagMergePairs)
            try Task.checkCancellation()
            tagMergeSuggestions = suggestions
                .compactMap { suggestion in
                    guard
                        let source = fetchedTags.first(where: { $0.id == suggestion.sourceID }),
                        let target = fetchedTags.first(where: { $0.id == suggestion.targetID })
                    else {
                        return nil
                    }
                    return TagMergeSuggestion(source: source, target: target, score: suggestion.score)
                }
            currentTagMergeSuggestionIndex = 0
            tagMergeSuggestionsStep = tagMergeSuggestions.isEmpty ? .finished : .review
            statusMessage = "Found \(tagMergeSuggestions.count) tag merge suggestions."
        } catch {
            if !Task.isCancelled { handle(error) }
        }
    }

    func reverseCurrentTagMergeSuggestion() {
        guard !isApplyingTagMergeSuggestion,
              tagMergeSuggestions.indices.contains(currentTagMergeSuggestionIndex) else { return }
        let index = currentTagMergeSuggestionIndex
        let source = tagMergeSuggestions[index].source
        tagMergeSuggestions[index].source = tagMergeSuggestions[index].target
        tagMergeSuggestions[index].target = source
    }

    func acceptCurrentTagMergeSuggestion() async {
        guard let suggestion = currentTagMergeSuggestion, let client else {
            return
        }

        isApplyingTagMergeSuggestion = true
        tagMergeSuggestionProgress = 0
        tagMergeSuggestionProgressTotal = 0
        defer { isApplyingTagMergeSuggestion = false }

        do {
            try await mergeTags(sourceIDs: [suggestion.source.id], targetTag: suggestion.target, using: client) { progress, total in
                self.tagMergeSuggestionProgress = progress
                self.tagMergeSuggestionProgressTotal = total
            }
            acceptedTagMergeSuggestions += 1
            advanceTagMergeSuggestion()
        } catch {
            handle(error)
        }
    }

    private var rejectedTagMergePairs: Set<MergePair> {
        guard let credentials,
              let data = preferences.data(forKey: "rejectedTagMergePairs"),
              let saved = try? JSONDecoder().decode([String: Set<MergePair>].self, from: data) else { return [] }
        return saved[credentials.baseURL.absoluteString] ?? []
    }

    func rejectCurrentTagMergeSuggestion() {
        guard let suggestion = currentTagMergeSuggestion, let credentials, !isApplyingTagMergeSuggestion else { return }
        let key = "rejectedTagMergePairs"
        let saved = preferences.data(forKey: key).flatMap {
            try? JSONDecoder().decode([String: Set<MergePair>].self, from: $0)
        } ?? [:]
        var updated = saved
        updated[credentials.baseURL.absoluteString, default: []].insert(
            MergePair(suggestion.source.id, suggestion.target.id)
        )
        guard let data = try? JSONEncoder().encode(updated) else {
            statusMessage = "Could not save the rejected tag merge."
            return
        }
        preferences.set(data, forKey: key)
        rejectedTagMergeSuggestions += 1
        advanceTagMergeSuggestion()
    }

    func resetRejectedTagMerges() {
        guard let credentials, !isScanningTagMergeSuggestions else { return }
        let key = "rejectedTagMergePairs"
        var saved = preferences.data(forKey: key).flatMap {
            try? JSONDecoder().decode([String: Set<MergePair>].self, from: $0)
        } ?? [:]
        saved.removeValue(forKey: credentials.baseURL.absoluteString)
        guard let data = try? JSONEncoder().encode(saved) else {
            statusMessage = "Could not reset rejected tag merges."
            return
        }
        preferences.set(data, forKey: key)
        statusMessage = "Reset rejected tag merges. Scan again to see suggestions."
    }

    func cancelTagMergeSuggestionsTool() {
        guard !isScanningTagMergeSuggestions && !isApplyingTagMergeSuggestion else { return }
        isTagMergeSuggestionsPresented = false
        if selectedTool == .tagMerge { selectedTool = nil }
    }

    var currentTagMergeSuggestion: TagMergeSuggestion? {
        guard tagMergeSuggestions.indices.contains(currentTagMergeSuggestionIndex) else { return nil }
        return tagMergeSuggestions[currentTagMergeSuggestionIndex]
    }

    func prepareCollectionMergeSuggestionsTool() {
        collectionMergeSuggestionsStep = .scan
        collectionMergeSuggestions = []
        currentCollectionMergeSuggestionIndex = 0
        acceptedCollectionMergeSuggestions = 0
        rejectedCollectionMergeSuggestions = 0
        collectionMergeSuggestionProgress = 0
        collectionMergeSuggestionProgressTotal = 0
        isCollectionMergeSuggestionsPresented = true
    }

    func scanCollectionMergeSuggestions() async {
        guard !Task.isCancelled else { return }
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isScanningCollectionMergeSuggestions = true
        defer { isScanningCollectionMergeSuggestions = false }

        do {
            let fetchedCollections = try await client.collections()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            try Task.checkCancellation()
            collections = fetchedCollections
            let candidates = fetchedCollections.map { MergeCandidate(id: $0.id, name: $0.name, count: $0.linkCount ?? 0) }
            let suggestions = await MergeSuggestionFinder.cancellableSuggestions(for: candidates, excluding: rejectedCollectionMergePairs)
            try Task.checkCancellation()
            collectionMergeSuggestions = suggestions
                .compactMap { suggestion in
                    guard
                        let source = fetchedCollections.first(where: { $0.id == suggestion.sourceID }),
                        let target = fetchedCollections.first(where: { $0.id == suggestion.targetID })
                    else {
                        return nil
                    }
                    return CollectionMergeSuggestion(source: source, target: target, score: suggestion.score)
                }
            currentCollectionMergeSuggestionIndex = 0
            collectionMergeSuggestionsStep = collectionMergeSuggestions.isEmpty ? .finished : .review
            statusMessage = "Found \(collectionMergeSuggestions.count) collection merge suggestions."
        } catch {
            if !Task.isCancelled { handle(error) }
        }
    }

    func reverseCurrentCollectionMergeSuggestion() {
        guard !isApplyingCollectionMergeSuggestion,
              collectionMergeSuggestions.indices.contains(currentCollectionMergeSuggestionIndex) else { return }
        let index = currentCollectionMergeSuggestionIndex
        let source = collectionMergeSuggestions[index].source
        collectionMergeSuggestions[index].source = collectionMergeSuggestions[index].target
        collectionMergeSuggestions[index].target = source
    }

    func acceptCurrentCollectionMergeSuggestion() async {
        guard let suggestion = currentCollectionMergeSuggestion, let client else {
            return
        }

        isApplyingCollectionMergeSuggestion = true
        collectionMergeSuggestionProgress = 0
        collectionMergeSuggestionProgressTotal = 0
        defer { isApplyingCollectionMergeSuggestion = false }

        do {
            try await mergeCollection(source: suggestion.source, target: suggestion.target, using: client) { progress, total in
                self.collectionMergeSuggestionProgress = progress
                self.collectionMergeSuggestionProgressTotal = total
            }
            acceptedCollectionMergeSuggestions += 1
            advanceCollectionMergeSuggestion()
        } catch {
            handle(error)
        }
    }

    private var rejectedCollectionMergePairs: Set<MergePair> {
        guard let credentials,
              let data = preferences.data(forKey: "rejectedCollectionMergePairs"),
              let saved = try? JSONDecoder().decode([String: Set<MergePair>].self, from: data) else { return [] }
        return saved[credentials.baseURL.absoluteString] ?? []
    }

    func rejectCurrentCollectionMergeSuggestion() {
        guard let suggestion = currentCollectionMergeSuggestion, let credentials, !isApplyingCollectionMergeSuggestion else { return }
        let key = "rejectedCollectionMergePairs"
        var saved = preferences.data(forKey: key).flatMap {
            try? JSONDecoder().decode([String: Set<MergePair>].self, from: $0)
        } ?? [:]
        saved[credentials.baseURL.absoluteString, default: []].insert(
            MergePair(suggestion.source.id, suggestion.target.id)
        )
        guard let data = try? JSONEncoder().encode(saved) else {
            statusMessage = "Could not save the rejected collection merge."
            return
        }
        preferences.set(data, forKey: key)
        rejectedCollectionMergeSuggestions += 1
        advanceCollectionMergeSuggestion()
    }

    func resetRejectedCollectionMerges() {
        guard let credentials, !isScanningCollectionMergeSuggestions else { return }
        let key = "rejectedCollectionMergePairs"
        var saved = preferences.data(forKey: key).flatMap {
            try? JSONDecoder().decode([String: Set<MergePair>].self, from: $0)
        } ?? [:]
        saved.removeValue(forKey: credentials.baseURL.absoluteString)
        guard let data = try? JSONEncoder().encode(saved) else {
            statusMessage = "Could not reset rejected collection merges."
            return
        }
        preferences.set(data, forKey: key)
        statusMessage = "Reset rejected collection merges. Scan again to see suggestions."
    }

    func cancelCollectionMergeSuggestionsTool() {
        guard !isScanningCollectionMergeSuggestions && !isApplyingCollectionMergeSuggestion else { return }
        isCollectionMergeSuggestionsPresented = false
        if selectedTool == .collectionMerge { selectedTool = nil }
    }

    var currentCollectionMergeSuggestion: CollectionMergeSuggestion? {
        guard collectionMergeSuggestions.indices.contains(currentCollectionMergeSuggestionIndex) else { return nil }
        return collectionMergeSuggestions[currentCollectionMergeSuggestionIndex]
    }

    func openTool(_ tool: WorkspaceTool) {
        guard selectedTool != tool else { return }
        switch tool {
        case .tagManager: if !isTagManagerPresented { prepareTagManager() }
        case .tagMerge: if !isTagMergeSuggestionsPresented { prepareTagMergeSuggestionsTool() }
        case .collectionMerge: if !isCollectionMergeSuggestionsPresented { prepareCollectionMergeSuggestionsTool() }
        case .deduplicate: if !isLinkDeduplicationPresented { prepareLinkDeduplicationTool() }
        case .deadLinks: if !isDeadLinkToolPresented { prepareDeadLinkTool() }
        case .emptyTags: if !isEmptyTagsToolPresented { prepareEmptyTagsTool() }
        case .emptyCollections: if !isEmptyCollectionsToolPresented { prepareEmptyCollectionsTool() }
        }
        selectedTool = tool
    }

    func prepareDeadLinkTool() {
        deadLinkToolRunID = UUID()
        deadLinkScanStep = .scan
        deadLinkGroups = []
        currentDeadLinkGroupIndex = 0
        deadLinkScanProgress = 0
        deadLinkScanTotal = 0
        deadLinkScanError = nil
        deletedDeadLinkCount = 0
        isDeadLinkToolPresented = true
    }

    func startDeadLinkScan() {
        guard !isScanningDeadLinks else { return }
        deadLinkScanTask = Task {
            await scanDeadLinks()
            deadLinkScanTask = nil
        }
    }

    func stopDeadLinkScan() {
        deadLinkScanTask?.cancel()
    }

    func scanDeadLinks() async {
        guard let client, let credentials else {
            deadLinkScanError = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isScanningDeadLinks = true
        deadLinkScanProgress = 0
        deadLinkGroups = []
        deadLinkScanError = nil
        defer { isScanningDeadLinks = false }

        guard await deadLinkConnectivityCheck() else {
            if !Task.isCancelled {
                deadLinkScanError = "Could not verify internet and DNS access. Check your connection and try again."
            }
            return
        }

        do {
            try Task.checkCancellation()
            let allLinks = try await client.allLinks()
            try Task.checkCancellation()
            let linksByURL = Dictionary(grouping: allLinks.compactMap { link -> (String, LinkwardenLink)? in
                guard let url = link.url?.trimmingCharacters(in: .whitespacesAndNewlines), URL(string: url) != nil else {
                    return nil
                }
                return (url, link)
            }, by: \.0)
            let recentBadURLs = badURLCache?.recentResults(
                serverURL: credentials.baseURL,
                since: .now.addingTimeInterval(-86_400)
            ) ?? [:]

            deadLinkScanTotal = linksByURL.count
            var groups: [DeadLinkGroup] = []
            for url in linksByURL.keys.sorted() {
                try Task.checkCancellation()
                guard let links = linksByURL[url] else { continue }
                let linkCopies = links.map(\.1)

                if let cachedResult = recentBadURLs[url] {
                    groups.append(DeadLinkGroup(
                        url: url,
                        result: .http(cachedResult.statusCode),
                        links: linkCopies,
                        lastTestedAt: cachedResult.lastTestedAt,
                        wasCached: true
                    ))
                } else if let result = await deadLinkResult(for: url) {
                    if case .http(let statusCode) = result {
                        try? badURLCache?.save(
                            serverURL: credentials.baseURL,
                            url: url,
                            statusCode: statusCode
                        )
                    }
                    groups.append(DeadLinkGroup(
                        url: url,
                        result: result,
                        links: linkCopies,
                        lastTestedAt: .now,
                        wasCached: false
                    ))
                }

                deadLinkScanProgress += 1
                await Task.yield()
            }

            try Task.checkCancellation()
            deadLinkGroups = groups.sorted {
                if $0.result.isHTTPResponse != $1.result.isHTTPResponse {
                    return !$0.result.isHTTPResponse
                }
                return $0.url.localizedCaseInsensitiveCompare($1.url) == .orderedAscending
            }
            currentDeadLinkGroupIndex = 0
            deadLinkScanStep = deadLinkGroups.isEmpty ? .finished : .review
            statusMessage = "Found \(deadLinkGroups.count) URLs to review."
        } catch {
            guard !Task.isCancelled else { return }
            handle(error)
            deadLinkScanError = "Could not load links from Linkwarden: \(error.localizedDescription)"
        }
    }

    func deleteCurrentDeadLinkCopies() async {
        guard let group = currentDeadLinkGroup, let client else { return }

        isDeletingDeadLinkCopies = true
        deadLinkScanError = nil

        do {
            for link in group.links {
                try await client.deleteLink(id: link.id)
                links.removeAll { $0.id == link.id }
                if selectedLink?.id == link.id {
                    selectedLink = links.first
                }
                deletedDeadLinkCount += 1
                deadLinkGroups[currentDeadLinkGroupIndex].links.removeAll { $0.id == link.id }
            }

            currentDeadLinkGroupIndex += 1
            isDeletingDeadLinkCopies = false
            if currentDeadLinkGroupIndex >= deadLinkGroups.count {
                deadLinkScanStep = .finished
                let runID = deadLinkToolRunID
                if await refreshAll() {
                    statusMessage = "Deleted \(deletedDeadLinkCount) links for dead URLs."
                } else if isDeadLinkToolPresented && deadLinkToolRunID == runID {
                    deadLinkScanError = "Links were deleted, but the library could not be refreshed: \(statusMessage ?? "Unknown error.")"
                }
            }
        } catch {
            handle(error)
            isDeletingDeadLinkCopies = false
            deadLinkScanError = "Could not delete all copies: \(error.localizedDescription) Some copies may already have been deleted. Check Linkwarden before retrying."
        }
    }

    func skipCurrentDeadLinkGroup() {
        guard currentDeadLinkGroup != nil else { return }
        deadLinkScanError = nil
        currentDeadLinkGroupIndex += 1
        if currentDeadLinkGroupIndex >= deadLinkGroups.count {
            deadLinkScanStep = .finished
        }
    }

    func cancelDeadLinkTool() {
        guard !isScanningDeadLinks && !isDeletingDeadLinkCopies else { return }
        isDeadLinkToolPresented = false
        if selectedTool == .deadLinks { selectedTool = nil }
    }

    func clearDeadLinkCache() {
        do {
            try badURLCache?.removeAll()
            statusMessage = "Cleared the dead-link cache."
        } catch {
            handle(error)
        }
    }

    var currentDeadLinkGroup: DeadLinkGroup? {
        guard deadLinkGroups.indices.contains(currentDeadLinkGroupIndex) else { return nil }
        return deadLinkGroups[currentDeadLinkGroupIndex]
    }

    private func deadLinkConnectivityCheck() async -> Bool {
        guard let url = URL(string: "https://www.apple.com/library/test/success.html") else { return false }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "GET"
        do {
            let (data, response) = try await session.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
                && String(data: data, encoding: .utf8)?.contains("Success") == true
        } catch {
            return false
        }
    }

    private func deadLinkResult(for urlString: String) async -> DeadLinkResult? {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else { return .unsupportedURL }

        // ATS rejects HTTP before contacting the site; avoid generating a system error for each URL.
        guard scheme == "https" else { return .insecureHTTP }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Link MacWarden dead-link checker", forHTTPHeaderField: "User-Agent")

        do {
            let (_, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { return .connectionFailed }
            return (400..<600).contains(response.statusCode) ? .http(response.statusCode) : nil
        } catch {
            return DeadLinkResult.networkError(error)
        }
    }

    func prepareLinkDeduplicationTool() {
        linkDeduplicationStep = .scan
        linkDuplicateGroups = []
        currentLinkDuplicateGroupIndex = 0
        linkDeduplicationCollectionID = -1
        linkDeduplicationLoadProgress = 0
        linkDeduplicationLoadProgressTotal = 0
        linkDeduplicationAnalysisProgress = 0
        linkDeduplicationAnalysisProgressTotal = 0
        linkDeduplicationProgress = 0
        linkDeduplicationProgressTotal = 0
        linkDeduplicationProgressLabel = ""
        linkDeduplicationActionTitle = ""
        linkDeduplicationRefreshProgress = 0
        linkDeduplicationRefreshProgressTotal = 0
        linkDeduplicationRefreshProgressLabel = ""
        acceptedLinkDuplicateGroups = 0
        rejectedLinkDuplicateGroups = 0
        deletedLinkDuplicateGroups = 0
        deletedDuplicateLinksCount = 0
        isLinkDeduplicationPresented = true
    }

    func scanLinkDuplicates() async {
        guard !Task.isCancelled else { return }
        guard let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isScanningLinkDuplicates = true
        linkDeduplicationLoadProgress = 0
        linkDeduplicationLoadProgressTotal = max(estimatedLinkTotal(in: collections), 1)
        linkDeduplicationAnalysisProgress = 0
        linkDeduplicationAnalysisProgressTotal = 0
        linkDeduplicationProgress = 0
        linkDeduplicationProgressTotal = 0
        linkDeduplicationProgressLabel = "Loading link counts..."
        defer { isScanningLinkDuplicates = false }

        do {
            collections = try await client.collections()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            try Task.checkCancellation()
            let estimatedTotal = max(estimatedLinkTotal(in: collections), 1)
            linkDeduplicationLoadProgress = 0
            linkDeduplicationLoadProgressTotal = estimatedTotal
            linkDeduplicationProgressLabel = "Loading tags..."

            tags = try await client.tags()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            try Task.checkCancellation()
            linkDeduplicationProgressLabel = "Loading links..."

            let allLinks = try await client.allLinks { loadedLinks, hasMore in
                let adjustedTotal = max(estimatedTotal, loadedLinks + (hasMore ? 1 : 0), 1)
                self.linkDeduplicationLoadProgress = loadedLinks
                self.linkDeduplicationLoadProgressTotal = adjustedTotal
                self.linkDeduplicationProgressLabel = "Loaded \(loadedLinks) links."
            }

            try Task.checkCancellation()
            linkDeduplicationLoadProgress = allLinks.count
            linkDeduplicationLoadProgressTotal = max(linkDeduplicationLoadProgressTotal, allLinks.count, 1)
            linkDeduplicationAnalysisProgress = 0
            linkDeduplicationAnalysisProgressTotal = max(allLinks.count * 2, 1)
            linkDeduplicationProgressLabel = "Analyzing links..."
            let duplicateGroups = await LinkDuplicateFinder.groups(in: allLinks, collections: collections, tags: tags) { analyzedWork, totalWork in
                self.linkDeduplicationAnalysisProgress = analyzedWork
                self.linkDeduplicationAnalysisProgressTotal = max(totalWork, 1)
                self.linkDeduplicationProgressLabel = "Analyzing links..."
            }
            try Task.checkCancellation()
            linkDuplicateGroups = duplicateGroups
            linkDeduplicationAnalysisProgress = linkDeduplicationAnalysisProgressTotal
            linkDeduplicationProgressLabel = "Found \(linkDuplicateGroups.count) duplicate groups."
            currentLinkDuplicateGroupIndex = 0
            applyCurrentLinkDuplicateDefaultCollection()
            linkDeduplicationStep = linkDuplicateGroups.isEmpty ? .finished : .review
            statusMessage = "Found \(linkDuplicateGroups.count) duplicate link groups."
        } catch {
            if !Task.isCancelled { handle(error) }
        }
    }

    func acceptCurrentLinkDuplicateGroup() async {
        guard let group = currentLinkDuplicateGroup, let client else { return }
        guard let keeper = group.keeper else { return }

        let collection = collections.first { $0.id == linkDeduplicationCollectionID }
        let linksToDelete = group.links.filter { $0.id != keeper.id }
        var updatedKeeper = keeper
        updatedKeeper.collection = collection
        updatedKeeper.collectionId = collection?.id
        updatedKeeper.tags = group.tags

        isApplyingLinkDuplicateMerge = true
        linkDeduplicationProgress = 0
        linkDeduplicationProgressTotal = linksToDelete.count + 1
        linkDeduplicationProgressLabel = "Updating keeper link..."
        linkDeduplicationActionTitle = "Merge"
        linkDeduplicationRefreshProgress = 0
        linkDeduplicationRefreshProgressTotal = 3
        linkDeduplicationRefreshProgressLabel = "Waiting for merge to finish..."
        defer { isApplyingLinkDuplicateMerge = false }

        do {
            let savedLink = try await client.updateLink(updatedKeeper)
            applyUpdatedLink(savedLink)
            linkDeduplicationProgress = 1

            for link in linksToDelete {
                linkDeduplicationProgressLabel = "Deleting duplicate link \(linkDeduplicationProgress) of \(linksToDelete.count)..."
                try await client.deleteLink(id: link.id)
                deletedDuplicateLinksCount += 1
                links.removeAll { $0.id == link.id }
                if selectedLink?.id == link.id {
                    selectedLink = savedLink
                }
                linkDeduplicationProgress += 1
            }

            linkDeduplicationProgress = linkDeduplicationProgressTotal
            linkDeduplicationProgressLabel = "Merge complete."
            try await refreshAfterLinkDuplicateChange(using: client)
            acceptedLinkDuplicateGroups += 1
            advanceLinkDuplicateGroup()
        } catch {
            handle(error)
        }
    }

    func rejectCurrentLinkDuplicateGroup() {
        rejectedLinkDuplicateGroups += 1
        advanceLinkDuplicateGroup()
    }

    func deleteCurrentLinkDuplicateGroup() async {
        guard let group = currentLinkDuplicateGroup, let client else { return }

        isApplyingLinkDuplicateMerge = true
        linkDeduplicationProgress = 0
        linkDeduplicationProgressTotal = group.links.count
        linkDeduplicationProgressLabel = "Deleting every link in this duplicate group..."
        linkDeduplicationActionTitle = "Deleting..."
        linkDeduplicationRefreshProgress = 0
        linkDeduplicationRefreshProgressTotal = 3
        linkDeduplicationRefreshProgressLabel = "Waiting for deletion to finish..."
        defer { isApplyingLinkDuplicateMerge = false }

        do {
            for (index, link) in group.links.enumerated() {
                linkDeduplicationProgressLabel = "Deleting link \(index + 1) of \(group.links.count)..."
                try await client.deleteLink(id: link.id)
                deletedDuplicateLinksCount += 1
                links.removeAll { $0.id == link.id }
                if selectedLink?.id == link.id {
                    selectedLink = links.first
                }
                linkDeduplicationProgress += 1
            }

            linkDeduplicationProgress = linkDeduplicationProgressTotal
            linkDeduplicationProgressLabel = "Deletion complete."
            try await refreshAfterLinkDuplicateChange(using: client)
            deletedLinkDuplicateGroups += 1
            advanceLinkDuplicateGroup()
        } catch {
            handle(error)
        }
    }

    func cancelLinkDeduplicationTool() {
        guard !isScanningLinkDuplicates && !isApplyingLinkDuplicateMerge else { return }
        isLinkDeduplicationPresented = false
        if selectedTool == .deduplicate { selectedTool = nil }
    }

    var currentLinkDuplicateGroup: LinkDuplicateGroup? {
        guard linkDuplicateGroups.indices.contains(currentLinkDuplicateGroupIndex) else { return nil }
        return linkDuplicateGroups[currentLinkDuplicateGroupIndex]
    }

    func prepareEditSelectedLink() async {
        guard let selectedLink, let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        do {
            let currentLink = try await client.link(id: selectedLink.id)
            applyUpdatedLink(currentLink)
            editingBaseline = currentLink
            isEditingLink = true
        } catch {
            handle(error)
        }
    }

    func cancelLinkEditing() {
        editingBaseline = nil
        isEditingLink = false
    }

    func updateSelectedLink(
        name: String,
        url: String,
        description: String,
        collection: LinkwardenCollection?,
        tags: [LinkwardenTag],
        newTagNames: [String] = []
    ) async {
        guard let editingBaseline, let client else {
            statusMessage = LinkwardenAPIError.missingCredentials.localizedDescription
            return
        }

        isUpdatingLink = true
        defer { isUpdatingLink = false }

        do {
            let currentLink = try await client.link(id: editingBaseline.id)
            guard currentLink == editingBaseline else {
                applyUpdatedLink(currentLink)
                self.editingBaseline = nil
                isEditingLink = false
                statusMessage = "This link changed on the server. Your edit was not saved; the latest version is now shown."
                return
            }

            var link = currentLink
            link.name = name.nilIfBlank
            link.url = url.nilIfBlank
            link.description = description.nilIfBlank
            link.collection = collection
            link.collectionId = collection?.id
            link.tags = tags
            var updatedLink = try await client.updateLink(
                link,
                tags: tags,
                newTagNames: newTagNames
            )
            if updatedLink.collection == nil {
                updatedLink.collection = collection
            }
            updatedLink.collectionId = updatedLink.collectionId ?? collection?.id
            applyUpdatedLink(updatedLink)
            self.editingBaseline = nil
            isEditingLink = false
            await refreshAll()
            statusMessage = "Saved \(updatedLink.displayName)."
        } catch {
            handle(error)
        }
    }

    private var client: LinkwardenAPIClient? {
        credentials.map { LinkwardenAPIClient(credentials: $0, session: session) }
    }

    private func restoreCachedLibrary() {
        guard
            let credentials,
            let snapshot = libraryCache?.load(serverURL: credentials.baseURL)
        else {
            return
        }

        links = snapshot.links
        collections = snapshot.collections.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        tags = snapshot.tags.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        if let selectedLink,
           let cachedSelection = links.first(where: { $0.id == selectedLink.id }) {
            self.selectedLink = cachedSelection
        } else {
            selectedLink = links.first
        }
    }

    private func persistCachedLibrary(links: [LinkwardenLink]) throws {
        guard let credentials else { return }

        try libraryCache?.replace(
            serverURL: credentials.baseURL,
            links: links,
            collections: collections,
            tags: tags
        )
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
            links = try await client.allLinks(query: searchText)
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

    private func refreshAfterLinkDuplicateChange(using client: LinkwardenAPIClient) async throws {
        linkDeduplicationRefreshProgressLabel = "Refreshing collections..."
        async let fetchedCollections = client.collections()
        async let fetchedTags = client.tags()
        async let fetchedLinks = client.allLinks()
        collections = try await fetchedCollections
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        linkDeduplicationRefreshProgress = 1

        linkDeduplicationRefreshProgressLabel = "Refreshing tags..."
        tags = try await fetchedTags
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        linkDeduplicationRefreshProgress = 2

        linkDeduplicationRefreshProgressLabel = "Refreshing links..."
        try? persistCachedLibrary(links: try await fetchedLinks)
        try await loadLinks(using: client)
        linkDeduplicationRefreshProgress = linkDeduplicationRefreshProgressTotal
        linkDeduplicationRefreshProgressLabel = "Refresh complete."
        statusMessage = "Updated \(links.count) links."
    }

    private func handle(_ error: Error) {
        linkwardenActionLogger.error("Linkwarden action failed")
        nextStatusMessageLevel = .error
        statusMessage = error.localizedDescription
    }

    func clearActivityLog() {
        activityLog = []
    }

    private func appendActivity(message: String, level: ActivityLogEntry.Level = .info) {
        activityLog.append(ActivityLogEntry(timestamp: .now, message: message, level: level))
        if activityLog.count > 500 {
            activityLog.removeFirst(activityLog.count - 500)
        }
    }

    private func advanceTagMergeSuggestion() {
        currentTagMergeSuggestionIndex += 1
        tagMergeSuggestionProgress = 0
        tagMergeSuggestionProgressTotal = 0
        if currentTagMergeSuggestionIndex >= tagMergeSuggestions.count {
            tagMergeSuggestionsStep = .finished
            statusMessage = "Accepted \(acceptedTagMergeSuggestions) tag merge suggestions."
        }
    }

    private func advanceCollectionMergeSuggestion() {
        currentCollectionMergeSuggestionIndex += 1
        collectionMergeSuggestionProgress = 0
        collectionMergeSuggestionProgressTotal = 0
        if currentCollectionMergeSuggestionIndex >= collectionMergeSuggestions.count {
            collectionMergeSuggestionsStep = .finished
            statusMessage = "Accepted \(acceptedCollectionMergeSuggestions) collection merge suggestions."
        }
    }

    private func advanceLinkDuplicateGroup() {
        currentLinkDuplicateGroupIndex += 1
        linkDeduplicationProgress = 0
        linkDeduplicationProgressTotal = 0
        linkDeduplicationProgressLabel = ""
        linkDeduplicationActionTitle = ""
        if currentLinkDuplicateGroupIndex >= linkDuplicateGroups.count {
            linkDeduplicationStep = .finished
            statusMessage = "Merged \(acceptedLinkDuplicateGroups) duplicate groups, deleted \(deletedDuplicateLinksCount) links, and removed \(deletedLinkDuplicateGroups) groups entirely."
        } else {
            applyCurrentLinkDuplicateDefaultCollection()
        }
    }

    private func applyCurrentLinkDuplicateDefaultCollection() {
        linkDeduplicationCollectionID = currentLinkDuplicateGroup?.defaultCollection?.id ?? -1
    }

    private func estimatedLinkTotal(in collections: [LinkwardenCollection]) -> Int {
        collections.reduce(0) { total, collection in
            total + (collection.linkCount ?? 0)
        }
    }

    private func mergeTags(
        sourceIDs: Set<Int>,
        targetTag: LinkwardenTag,
        using client: LinkwardenAPIClient,
        progress: ((Int, Int) -> Void)? = nil
    ) async throws {
        var linksByID: [Int: LinkwardenLink] = [:]
        for sourceID in sourceIDs {
            let sourceLinks = try await client.links(tagId: sourceID)
            sourceLinks.forEach { linksByID[$0.id] = $0 }
        }

        let affectedLinks = linksByID.values.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        progress?(0, affectedLinks.count + 1)

        for (index, link) in affectedLinks.enumerated() {
            let updatedLink = link.replacingTags(sourceIDs: sourceIDs, targetTag: targetTag)
            let savedLink = try await client.updateLink(updatedLink)
            applyUpdatedLink(savedLink)
            progress?(index + 1, affectedLinks.count + 1)
        }

        _ = try await client.deleteTags(ids: sourceIDs.sorted())
        selectedTagManagerMergeSourceIDs = []
        if case .tag(let selectedTagID) = selectedScope, sourceIDs.contains(selectedTagID) {
            selectedScope = .tag(targetTag.id)
            selectedLink = nil
        }
        progress?(affectedLinks.count + 1, affectedLinks.count + 1)
        await refreshAll()
    }

    private func mergeCollection(
        source: LinkwardenCollection,
        target: LinkwardenCollection,
        using client: LinkwardenAPIClient,
        progress: ((Int, Int) -> Void)? = nil
    ) async throws {
        let sourceLinks = try await client.links(collectionId: source.id)
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        progress?(0, sourceLinks.count + 1)

        for (index, link) in sourceLinks.enumerated() {
            var updatedLink = link
            updatedLink.collection = target
            updatedLink.collectionId = target.id
            let savedLink = try await client.updateLink(updatedLink)
            applyUpdatedLink(savedLink)
            progress?(index + 1, sourceLinks.count + 1)
        }

        _ = try await client.deleteCollection(id: source.id)
        if selectedScope == .collection(source.id) {
            selectedScope = .collection(target.id)
            selectedLink = nil
        }
        progress?(sourceLinks.count + 1, sourceLinks.count + 1)
        await refreshAll()
    }

    private func replaceTag(_ updatedTag: LinkwardenTag) {
        if let index = tags.firstIndex(where: { $0.id == updatedTag.id }) {
            tags[index] = updatedTag
        }
        tags.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        links = links.map { link in
            var updatedLink = link
            updatedLink.tags = link.tags?.map { $0.id == updatedTag.id ? updatedTag : $0 }
            return updatedLink
        }

        if selectedLink?.tags?.contains(where: { $0.id == updatedTag.id }) == true {
            selectedLink = links.first { $0.id == selectedLink?.id }
        }
    }
}

enum EmptyCollectionsStep {
    case scan
    case review
    case confirm
    case deleting
    case finished
}

enum EmptyTagsStep {
    case scan
    case review
    case confirm
    case deleting
    case finished
}

enum MergeSuggestionsStep {
    case scan
    case review
    case finished
}

enum LinkDeduplicationStep {
    case scan
    case review
    case finished
}

enum DeadLinkScanStep {
    case scan
    case review
    case finished
}

enum DeadLinkResult: Equatable {
    case http(Int)
    case serverNotFound
    case timeout
    case connectionFailed
    case secureConnectionFailed
    case insecureHTTP
    case unsupportedURL

    var isHTTPResponse: Bool {
        if case .http = self { return true }
        return false
    }

    static func networkError(_ error: Error) -> DeadLinkResult {
        let error = error as NSError
        guard error.domain == NSURLErrorDomain else { return .connectionFailed }
        switch error.code {
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return .serverNotFound
        case NSURLErrorTimedOut: return .timeout
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid: return .secureConnectionFailed
        case NSURLErrorAppTransportSecurityRequiresSecureConnection: return .insecureHTTP
        default: return .connectionFailed
        }
    }
}

struct DeadLinkGroup: Identifiable, Equatable {
    var url: String
    var result: DeadLinkResult
    var links: [LinkwardenLink]
    var lastTestedAt: Date
    var wasCached: Bool

    var id: String {
        url
    }
}

struct LinkDuplicateGroup: Identifiable, Hashable, Sendable {
    var normalizedURL: String
    var links: [LinkwardenLink]
    var collectionOptions: [LinkwardenCollection]
    var defaultCollection: LinkwardenCollection?
    var tags: [LinkwardenTag]

    var id: String {
        normalizedURL
    }

    var keeper: LinkwardenLink? {
        links.sorted { first, second in
            let firstScore = keeperScore(first)
            let secondScore = keeperScore(second)
            if firstScore == secondScore {
                return first.id < second.id
            }
            return firstScore > secondScore
        }.first
    }

    var linksToDeleteCount: Int {
        max(links.count - 1, 0)
    }

    private func keeperScore(_ link: LinkwardenLink) -> Int {
        var score = 0
        if link.isPreserved { score += 8 }
        if link.collectionId != nil || link.collection != nil { score += 4 }
        score += min(link.tags?.count ?? 0, 4)
        if link.name?.nilIfBlank != nil { score += 2 }
        if link.description?.nilIfBlank != nil { score += 1 }
        return score
    }
}

enum LinkDuplicateFinder {
    nonisolated static func groups(
        in links: [LinkwardenLink],
        collections: [LinkwardenCollection],
        tags: [LinkwardenTag]
    ) -> [LinkDuplicateGroup] {
        let groupedLinks = Dictionary(grouping: links.compactMap { link -> (String, LinkwardenLink)? in
            guard let normalizedURL = normalizedURL(link.url) else { return nil }
            return (normalizedURL, link)
        }, by: \.0)

        return groups(from: groupedLinks, collections: collections, tags: tags)
    }

    nonisolated static func groups(
        in links: [LinkwardenLink],
        collections: [LinkwardenCollection],
        tags: [LinkwardenTag],
        progress: @MainActor (Int, Int) -> Void
    ) async -> [LinkDuplicateGroup] {
        var normalizedLinks: [(String, LinkwardenLink)] = []
        let analysisWorkTotal = max(links.count * 2, 1)
        let progressInterval = max(links.count / 100, 1)

        for (index, link) in links.enumerated() {
            if Task.isCancelled { return [] }
            if let normalizedURL = normalizedURL(link.url) {
                normalizedLinks.append((normalizedURL, link))
            }

            let analyzedLinks = index + 1
            if analyzedLinks == links.count || analyzedLinks.isMultiple(of: progressInterval) {
                await progress(analyzedLinks, analysisWorkTotal)
                await Task.yield()
            }
        }

        let groupedLinks = Dictionary(grouping: normalizedLinks, by: \.0)
        let collectionByID = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0) })
        let groupProgressInterval = max(groupedLinks.count / 100, 1)
        var duplicateGroups: [LinkDuplicateGroup] = []

        for (index, entries) in groupedLinks.values.enumerated() {
            if Task.isCancelled { return [] }
            if let group = group(from: entries, collectionByID: collectionByID, collections: collections, tags: tags) {
                duplicateGroups.append(group)
            }

            let analyzedGroups = index + 1
            if analyzedGroups == groupedLinks.count || analyzedGroups.isMultiple(of: groupProgressInterval) {
                await progress(min(links.count + analyzedGroups, analysisWorkTotal), analysisWorkTotal)
                await Task.yield()
            }
        }

        await progress(analysisWorkTotal, analysisWorkTotal)
        return sorted(duplicateGroups)
    }

    nonisolated private static func groups(
        from groupedLinks: [String: [(String, LinkwardenLink)]],
        collections: [LinkwardenCollection],
        tags: [LinkwardenTag]
    ) -> [LinkDuplicateGroup] {
        let collectionByID = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0) })
        return sorted(groupedLinks.values.compactMap { entries in
            group(from: entries, collectionByID: collectionByID, collections: collections, tags: tags)
        })
    }

    nonisolated private static func group(
        from entries: [(String, LinkwardenLink)],
        collectionByID: [Int: LinkwardenCollection],
        collections: [LinkwardenCollection],
        tags: [LinkwardenTag]
    ) -> LinkDuplicateGroup? {
        let duplicateLinks = entries.map(\.1).sorted { $0.id < $1.id }
        guard duplicateLinks.count > 1, let normalizedURL = entries.first?.0 else { return nil }

        let collectionOptions = duplicateLinks
            .compactMap { link -> LinkwardenCollection? in
                if let collection = link.collection {
                    return collection
                }
                guard let collectionId = link.collectionId else { return nil }
                return collectionByID[collectionId]
            }
            .uniqueByID()
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let mergedTags = mergedTags(for: duplicateLinks)

        return LinkDuplicateGroup(
            normalizedURL: normalizedURL,
            links: duplicateLinks,
            collectionOptions: collectionOptions,
            defaultCollection: defaultCollection(for: duplicateLinks, collectionOptions: collectionOptions),
            tags: mergedTags
        )
    }

    nonisolated private static func sorted(_ groups: [LinkDuplicateGroup]) -> [LinkDuplicateGroup] {
        groups.sorted {
            if $0.links.count == $1.links.count {
                return $0.normalizedURL < $1.normalizedURL
            }
            return $0.links.count > $1.links.count
        }
    }

    nonisolated static func normalizedURL(_ value: String?) -> String? {
        guard let value = value?.nilIfBlank else { return nil }
        let candidate = value.contains("://") ? value : "https://\(value)"
        guard var components = URLComponents(string: candidate), let host = components.host?.lowercased() else {
            return value.lowercased()
        }

        components.scheme = components.scheme?.lowercased()
        components.host = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        if components.path == "/" {
            components.path = ""
        }
        components.fragment = nil

        let filteredQueryItems = (components.queryItems ?? [])
            .filter { !trackingQueryNames.contains($0.name.lowercased()) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        components.queryItems = filteredQueryItems.isEmpty ? nil : filteredQueryItems

        return components.string
    }

    nonisolated private static let trackingQueryNames: Set<String> = [
        "fbclid",
        "gclid",
        "mc_cid",
        "mc_eid",
        "ref",
        "utm_campaign",
        "utm_content",
        "utm_medium",
        "utm_source",
        "utm_term"
    ]

    nonisolated private static func defaultCollection(
        for links: [LinkwardenLink],
        collectionOptions: [LinkwardenCollection]
    ) -> LinkwardenCollection? {
        guard !collectionOptions.isEmpty else { return nil }

        let collectionCounts = Dictionary(grouping: links.compactMap { $0.collection?.id ?? $0.collectionId }) { $0 }
            .mapValues(\.count)
        return collectionOptions.max { first, second in
            let firstCount = collectionCounts[first.id] ?? 0
            let secondCount = collectionCounts[second.id] ?? 0
            if firstCount == secondCount {
                return first.id > second.id
            }
            return firstCount < secondCount
        }
    }

    nonisolated private static func mergedTags(for links: [LinkwardenLink]) -> [LinkwardenTag] {
        var tagsByID: [Int: LinkwardenTag] = [:]
        links.flatMap { $0.tags ?? [] }.forEach { tagsByID[$0.id] = $0 }
        return tagsByID.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

struct TagMergeSuggestion: Identifiable, Hashable, Sendable {
    var source: LinkwardenTag
    var target: LinkwardenTag
    var score: Double

    var id: String {
        "\(source.id)-\(target.id)"
    }
}

struct CollectionMergeSuggestion: Identifiable, Hashable, Sendable {
    var source: LinkwardenCollection
    var target: LinkwardenCollection
    var score: Double

    var id: String {
        "\(source.id)-\(target.id)"
    }
}

struct MergeCandidate: Sendable {
    var id: Int
    var name: String
    var count: Int
}

struct MergeSuggestionCandidate: Sendable {
    var sourceID: Int
    var targetID: Int
    var score: Double
}

nonisolated struct MergePair: Hashable, Codable, Sendable {
    let first: Int
    let second: Int

    nonisolated init(_ first: Int, _ second: Int) {
        self.first = min(first, second)
        self.second = max(first, second)
    }
}

enum MergeSuggestionFinder {
    nonisolated static func cancellableSuggestions(for candidates: [MergeCandidate], excluding: Set<MergePair> = []) async -> [MergeSuggestionCandidate] {
        let task = Task.detached {
            suggestions(for: candidates, excluding: excluding)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    nonisolated private static let minimumScore = 0.76
    nonisolated private static let maximumSuggestions = 100

    nonisolated static func suggestions(for candidates: [MergeCandidate], excluding: Set<MergePair> = []) -> [MergeSuggestionCandidate] {
        let preparedCandidates = candidates
            .map { PreparedMergeCandidate(candidate: $0, normalizedName: MergeNameSimilarity.normalized($0.name)) }
            .filter { !$0.normalizedName.isEmpty }
        var scoredSuggestions: [MergeSuggestionCandidate] = []

        for firstIndex in preparedCandidates.indices {
            if Task.isCancelled { return [] }
            for secondIndex in preparedCandidates.indices.dropFirst(firstIndex + 1) {
                if Task.isCancelled { return [] }
                let first = preparedCandidates[firstIndex]
                let second = preparedCandidates[secondIndex]
                guard !excluding.contains(MergePair(first.candidate.id, second.candidate.id)) else { continue }
                guard shouldCompare(first.normalizedName, second.normalizedName) else { continue }

                let score = MergeNameSimilarity.score(normalizedFirst: first.normalizedName, normalizedSecond: second.normalizedName)
                guard score >= minimumScore else { continue }

                let source: MergeCandidate
                let target: MergeCandidate
                if first.candidate.count == second.candidate.count {
                    source = first.candidate.id > second.candidate.id ? first.candidate : second.candidate
                    target = first.candidate.id > second.candidate.id ? second.candidate : first.candidate
                } else {
                    source = first.candidate.count < second.candidate.count ? first.candidate : second.candidate
                    target = first.candidate.count < second.candidate.count ? second.candidate : first.candidate
                }

                scoredSuggestions.append(MergeSuggestionCandidate(sourceID: source.id, targetID: target.id, score: score))
            }
        }

        let sortedSuggestions = scoredSuggestions.sorted {
            if $0.score == $1.score {
                return $0.sourceID < $1.sourceID
            }
            return $0.score > $1.score
        }

        var usedIDs: Set<Int> = []
        var suggestions: [MergeSuggestionCandidate] = []
        for suggestion in sortedSuggestions {
            guard !usedIDs.contains(suggestion.sourceID), !usedIDs.contains(suggestion.targetID) else {
                continue
            }

            suggestions.append(suggestion)
            usedIDs.insert(suggestion.sourceID)
            usedIDs.insert(suggestion.targetID)
            if suggestions.count == maximumSuggestions {
                break
            }
        }

        return suggestions
    }

    nonisolated private static func shouldCompare(_ first: String, _ second: String) -> Bool {
        guard first.first == second.first else { return false }
        if first.contains(second) || second.contains(first) {
            return true
        }

        let shorter = min(first.count, second.count)
        let longer = max(first.count, second.count)
        return shorter >= 2 && Double(shorter) / Double(longer) >= 0.45
    }

    private struct PreparedMergeCandidate {
        var candidate: MergeCandidate
        var normalizedName: String
    }
}

enum MergeNameSimilarity {
    nonisolated static func score(_ firstName: String, _ secondName: String) -> Double {
        score(normalizedFirst: normalized(firstName), normalizedSecond: normalized(secondName))
    }

    nonisolated static func score(normalizedFirst first: String, normalizedSecond second: String) -> Double {
        guard !first.isEmpty, !second.isEmpty else { return 0 }
        if first == second { return 1 }
        if first.contains(second) || second.contains(first) {
            let shorter = Double(min(first.count, second.count))
            let longer = Double(max(first.count, second.count))
            return max(0.84, shorter / longer)
        }

        let distance = levenshteinDistance(first, second)
        return 1 - Double(distance) / Double(max(first.count, second.count))
    }

    nonisolated static func normalized(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return folded
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !["a", "an", "and", "of", "the"].contains($0) }
            .joined()
    }

    nonisolated private static func levenshteinDistance(_ first: String, _ second: String) -> Int {
        let firstCharacters = Array(first)
        let secondCharacters = Array(second)
        guard !firstCharacters.isEmpty else { return secondCharacters.count }
        guard !secondCharacters.isEmpty else { return firstCharacters.count }

        var previousRow = Array(0...secondCharacters.count)
        var currentRow = Array(repeating: 0, count: secondCharacters.count + 1)

        for firstIndex in 1...firstCharacters.count {
            currentRow[0] = firstIndex
            for secondIndex in 1...secondCharacters.count {
                let substitutionCost = firstCharacters[firstIndex - 1] == secondCharacters[secondIndex - 1] ? 0 : 1
                currentRow[secondIndex] = min(
                    previousRow[secondIndex] + 1,
                    currentRow[secondIndex - 1] + 1,
                    previousRow[secondIndex - 1] + substitutionCost
                )
            }
            previousRow = currentRow
        }

        return previousRow[secondCharacters.count]
    }
}

private extension Array where Element == LinkwardenCollection {
    nonisolated func uniqueByID() -> [LinkwardenCollection] {
        var seenIDs: Set<Int> = []
        return filter { collection in
            if seenIDs.contains(collection.id) {
                return false
            }
            seenIDs.insert(collection.id)
            return true
        }
    }
}

enum TagManagerMode: String, CaseIterable, Identifiable {
    case delete
    case merge
    case rename

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .delete:
            "Delete"
        case .merge:
            "Merge"
        case .rename:
            "Rename"
        }
    }

    var systemImage: String {
        switch self {
        case .delete:
            "tag.slash"
        case .merge:
            "arrow.triangle.merge"
        case .rename:
            "pencil"
        }
    }
}

private extension LinkwardenLink {
    func replacingTags(sourceIDs: Set<Int>, targetTag: LinkwardenTag) -> LinkwardenLink {
        var updatedLink = self
        var updatedTags = (tags ?? []).filter { !sourceIDs.contains($0.id) }
        if !updatedTags.contains(where: { $0.id == targetTag.id }) {
            updatedTags.append(targetTag)
        }
        updatedTags.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        updatedLink.tags = updatedTags
        return updatedLink
    }
}

private extension String {
    nonisolated var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension LinkwardenLink {
    func preservedFormatFilename(for format: PreservedFormat) -> String {
        let invalidCharacters = CharacterSet(charactersIn: "/:\\")
        let sanitizedName = displayName
            .components(separatedBy: invalidCharacters)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let name = sanitizedName.isEmpty ? "Linkwarden-\(id)" : "\(sanitizedName)-\(id)"
        return "\(name).\(format.fileExtension)"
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
