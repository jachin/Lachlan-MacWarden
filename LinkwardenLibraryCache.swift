import Foundation
import SwiftData

enum LinkwardenCacheSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version {
        Schema.Version(1, 0, 0)
    }

    static var models: [any PersistentModel.Type] {
        [CachedLibrary.self]
    }

    @Model
    final class CachedLibrary {
        @Attribute(.unique) var serverURL: String
        var linksData: Data
        var collectionsData: Data
        var tagsData: Data
        var lastSyncedAt: Date

        init(
            serverURL: String,
            linksData: Data,
            collectionsData: Data,
            tagsData: Data,
            lastSyncedAt: Date
        ) {
            self.serverURL = serverURL
            self.linksData = linksData
            self.collectionsData = collectionsData
            self.tagsData = tagsData
            self.lastSyncedAt = lastSyncedAt
        }
    }
}

enum LinkwardenCacheMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [LinkwardenCacheSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}

struct LinkwardenLibrarySnapshot: Equatable {
    var links: [LinkwardenLink]
    var collections: [LinkwardenCollection]
    var tags: [LinkwardenTag]
    var lastSyncedAt: Date
}

@MainActor
final class LinkwardenLibraryCache {
    private let modelContext: ModelContext

    init(isStoredInMemory: Bool = false) throws {
        let configuration = ModelConfiguration("LibraryCache", isStoredInMemoryOnly: isStoredInMemory)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LinkwardenCacheSchemaV1.self),
            migrationPlan: LinkwardenCacheMigrationPlan.self,
            configurations: configuration
        )
        modelContext = ModelContext(container)
    }

    func load(serverURL: URL) -> LinkwardenLibrarySnapshot? {
        let normalizedServerURL = serverURL.absoluteString
        let descriptor = FetchDescriptor<LinkwardenCacheSchemaV1.CachedLibrary>()

        guard
            let cachedLibrary = try? modelContext.fetch(descriptor)
                .first(where: { $0.serverURL == normalizedServerURL }),
            let links = try? JSONDecoder().decode([LinkwardenLink].self, from: cachedLibrary.linksData),
            let collections = try? JSONDecoder().decode([LinkwardenCollection].self, from: cachedLibrary.collectionsData),
            let tags = try? JSONDecoder().decode([LinkwardenTag].self, from: cachedLibrary.tagsData)
        else {
            return nil
        }

        return LinkwardenLibrarySnapshot(
            links: links,
            collections: collections,
            tags: tags,
            lastSyncedAt: cachedLibrary.lastSyncedAt
        )
    }

    func replace(
        serverURL: URL,
        links: [LinkwardenLink],
        collections: [LinkwardenCollection],
        tags: [LinkwardenTag]
    ) throws {
        let normalizedServerURL = serverURL.absoluteString
        let descriptor = FetchDescriptor<LinkwardenCacheSchemaV1.CachedLibrary>()
        let cachedLibrary = try modelContext.fetch(descriptor)
            .first(where: { $0.serverURL == normalizedServerURL })

        let linksData = try JSONEncoder().encode(links)
        let collectionsData = try JSONEncoder().encode(collections)
        let tagsData = try JSONEncoder().encode(tags)
        let lastSyncedAt = Date()

        if let cachedLibrary {
            cachedLibrary.linksData = linksData
            cachedLibrary.collectionsData = collectionsData
            cachedLibrary.tagsData = tagsData
            cachedLibrary.lastSyncedAt = lastSyncedAt
        } else {
            modelContext.insert(
                LinkwardenCacheSchemaV1.CachedLibrary(
                    serverURL: normalizedServerURL,
                    linksData: linksData,
                    collectionsData: collectionsData,
                    tagsData: tagsData,
                    lastSyncedAt: lastSyncedAt
                )
            )
        }

        try modelContext.save()
    }

    func remove(serverURL: URL) throws {
        let normalizedServerURL = serverURL.absoluteString
        let descriptor = FetchDescriptor<LinkwardenCacheSchemaV1.CachedLibrary>()
        let cachedLibraries = try modelContext.fetch(descriptor)

        for cachedLibrary in cachedLibraries where cachedLibrary.serverURL == normalizedServerURL {
            modelContext.delete(cachedLibrary)
        }

        try modelContext.save()
    }
}

// A separate store lets this cache evolve independently from the library snapshot schema.
enum LinkwardenBadURLCacheSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version {
        Schema.Version(1, 0, 0)
    }

    static var models: [any PersistentModel.Type] {
        [CachedBadURL.self]
    }

    @Model
    final class CachedBadURL {
        @Attribute(.unique) var cacheKey: String
        var serverURL: String
        var url: String
        var statusCode: Int
        var lastTestedAt: Date

        init(serverURL: String, url: String, statusCode: Int, lastTestedAt: Date) {
            cacheKey = "\(serverURL)|\(url)"
            self.serverURL = serverURL
            self.url = url
            self.statusCode = statusCode
            self.lastTestedAt = lastTestedAt
        }
    }
}

struct CachedBadURLResult: Equatable, Sendable {
    var url: String
    var statusCode: Int
    var lastTestedAt: Date
}

@MainActor
final class LinkwardenBadURLCache {
    private let modelContext: ModelContext

    init(isStoredInMemory: Bool = false) throws {
        let configuration = ModelConfiguration("BadURLCache", isStoredInMemoryOnly: isStoredInMemory)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LinkwardenBadURLCacheSchemaV1.self),
            configurations: configuration
        )
        modelContext = ModelContext(container)
    }

    func recentResults(serverURL: URL, since date: Date) -> [String: CachedBadURLResult] {
        let normalizedServerURL = serverURL.absoluteString
        let descriptor = FetchDescriptor<LinkwardenBadURLCacheSchemaV1.CachedBadURL>()
        let cachedURLs = (try? modelContext.fetch(descriptor)) ?? []

        return Dictionary(
            uniqueKeysWithValues: cachedURLs.compactMap { cachedURL in
                guard cachedURL.serverURL == normalizedServerURL, cachedURL.lastTestedAt >= date else {
                    return nil
                }
                return (cachedURL.url, CachedBadURLResult(
                    url: cachedURL.url,
                    statusCode: cachedURL.statusCode,
                    lastTestedAt: cachedURL.lastTestedAt
                ))
            }
        )
    }

    func save(serverURL: URL, url: String, statusCode: Int, testedAt: Date = .now) throws {
        let normalizedServerURL = serverURL.absoluteString
        let cacheKey = "\(normalizedServerURL)|\(url)"
        let descriptor = FetchDescriptor<LinkwardenBadURLCacheSchemaV1.CachedBadURL>()
        let cachedURL = try modelContext.fetch(descriptor).first { $0.cacheKey == cacheKey }

        if let cachedURL {
            cachedURL.statusCode = statusCode
            cachedURL.lastTestedAt = testedAt
        } else {
            modelContext.insert(LinkwardenBadURLCacheSchemaV1.CachedBadURL(
                serverURL: normalizedServerURL,
                url: url,
                statusCode: statusCode,
                lastTestedAt: testedAt
            ))
        }

        try modelContext.save()
    }

    func removeAll() throws {
        let descriptor = FetchDescriptor<LinkwardenBadURLCacheSchemaV1.CachedBadURL>()
        for cachedURL in try modelContext.fetch(descriptor) {
            modelContext.delete(cachedURL)
        }
        try modelContext.save()
    }
}
