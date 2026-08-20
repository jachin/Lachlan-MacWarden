import SwiftUI

struct ContentView: View {
    @State private var store = LinkwardenStore()

    var body: some View {
        Group {
            if store.isConnected {
                LinkwardenWorkspaceView(store: store)
            } else {
                ConnectionView(store: store)
            }
        }
        .frame(minWidth: 980, minHeight: 620)
    }
}

private struct ConnectionView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "link.circle")
                .font(.system(size: 64))
                .foregroundStyle(.tint)

            VStack(spacing: 8) {
                Text("Link MacWarden")
                    .font(.largeTitle.weight(.semibold))
                Text("Connect to your self-hosted Linkwarden instance with an access token.")
                    .foregroundStyle(.secondary)
            }

            Form {
                TextField("Server URL", text: $store.serverURLString)
                    .textContentType(.URL)
                SecureField("API Key", text: $store.apiKey)
            }
            .formStyle(.grouped)
            .frame(width: 460)

            Button {
                Task { await store.connect() }
            } label: {
                Label("Connect", systemImage: "bolt.horizontal.circle")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let statusMessage = store.statusMessage {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
            }
        }
        .padding(40)
    }
}

private struct LinkwardenWorkspaceView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } content: {
            LinkListView(store: store)
                .navigationSplitViewColumnWidth(min: 320, ideal: 420)
        } detail: {
            LinkDetailView(store: store)
        }
        .searchable(text: $store.searchText, placement: .toolbar, prompt: "Search links")
        .onSubmit(of: .search) {
            Task { await store.loadLinks() }
        }
        .task {
            await store.refreshAll()
        }
        .sheet(isPresented: $store.isAddingLink) {
            AddLinkView(store: store)
        }
        .sheet(isPresented: $store.isEditingLink) {
            EditLinkView(store: store)
        }
        .sheet(isPresented: $store.isEmptyCollectionsToolPresented) {
            EmptyCollectionsToolView(store: store)
        }
        .toolbar {
            ToolbarItemGroup {
                Menu {
                    Button(role: .destructive) {
                        store.prepareEmptyCollectionsTool()
                    } label: {
                        Label("Delete Empty Collections", systemImage: "folder.badge.minus")
                    }
                } label: {
                    Label("Tools", systemImage: "wrench.and.screwdriver")
                }

                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(store.isLoading)

                Button {
                    store.prepareAddLink()
                } label: {
                    Label("Add Link", systemImage: "plus")
                }
            }
        }
    }
}

private struct SidebarView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        List(selection: $store.selectedScope) {
            Label("All Links", systemImage: "tray.full")
                .tag(LinkScope.all)

            Section("Collections") {
                ForEach(store.collections) { collection in
                    Label {
                        HStack {
                            Text(collection.name)
                            Spacer()
                            if let linkCount = collection.linkCount {
                                Text(linkCount, format: .number)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: collection.isPublic == true ? "folder.badge.person.crop" : "folder")
                    }
                    .tag(LinkScope.collection(collection.id))
                }
            }

            Section("Tags") {
                ForEach(store.tags) { tag in
                    Label {
                        HStack {
                            Text(tag.name)
                            Spacer()
                            if let linkCount = tag.linkCount {
                                Text(linkCount, format: .number)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "tag")
                    }
                    .tag(LinkScope.tag(tag.id))
                }
            }
        }
        .navigationTitle("Linkwarden")
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                if let statusMessage = store.statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                Button(role: .destructive) {
                    store.disconnect()
                } label: {
                    Label("Disconnect", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .buttonStyle(.link)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
        .onChange(of: store.selectedScope) { _, scope in
            Task { await store.selectScope(scope) }
        }
    }
}

private struct LinkListView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        List(selection: $store.selectedLink) {
            ForEach(store.filteredLinks) { link in
                LinkRowView(link: link)
                    .tag(link)
            }
        }
        .overlay {
            if store.isLoading {
                ProgressView()
            } else if store.filteredLinks.isEmpty {
                ContentUnavailableView("No Links", systemImage: "link", description: Text("Try another search or add a new Linkwarden link."))
            }
        }
        .navigationTitle(store.scopeTitle)
    }
}

private struct LinkRowView: View {
    var link: LinkwardenLink

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(link.displayName)
                    .font(.headline)
                    .lineLimit(1)
                if link.isPreserved {
                    Image(systemName: "archivebox")
                        .foregroundStyle(.secondary)
                        .help("Preserved archive available")
                }
            }

            if let url = link.url {
                Text(url)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let tags = link.tags, !tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(tags.prefix(4)) { tag in
                        Text("#\(tag.name)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct EmptyCollectionsToolView: View {
    @Bindable var store: LinkwardenStore

    private var selectedCount: Int {
        store.selectedEmptyCollectionIDs.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            switch store.emptyCollectionsStep {
            case .scan:
                scanStep
            case .review:
                reviewStep
            case .confirm:
                confirmStep
            case .deleting:
                deletingStep
            case .finished:
                finishedStep
            }
        }
        .padding(24)
        .frame(width: 560)
        .frame(minHeight: 360)
        .interactiveDismissDisabled(store.isDeletingEmptyCollections || store.isScanningEmptyCollections)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.badge.minus")
                .font(.title2)
                .foregroundStyle(.tint)
            Text("Delete Empty Collections")
                .font(.title2.weight(.semibold))
        }
    }

    private var scanStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContentUnavailableView(
                "Scan Collections",
                systemImage: "magnifyingglass",
                description: Text("Find collections with zero links before choosing what to delete.")
            )
            Spacer()
            HStack {
                Button("Cancel") {
                    store.cancelEmptyCollectionsTool()
                }
                .disabled(store.isScanningEmptyCollections)
                Spacer()
                Button {
                    Task { await store.scanEmptyCollections() }
                } label: {
                    if store.isScanningEmptyCollections {
                        ProgressView()
                    } else {
                        Label("Scan", systemImage: "magnifyingglass")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isScanningEmptyCollections)
            }
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.emptyCollectionCandidates.isEmpty {
                ContentUnavailableView("No Empty Collections", systemImage: "checkmark.circle")
            } else {
                Text("\(store.emptyCollectionCandidates.count) empty collections found.")
                    .foregroundStyle(.secondary)

                List(store.emptyCollectionCandidates) { collection in
                    Toggle(isOn: binding(for: collection)) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(collection.name)
                                if let parentId = collection.parentId {
                                    Text("Parent ID \(parentId)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: collection.isPublic == true ? "folder.badge.person.crop" : "folder")
                        }
                    }
                }
                .frame(minHeight: 180)
            }

            Spacer()
            HStack {
                Button("Cancel") {
                    store.cancelEmptyCollectionsTool()
                }
                Spacer()
                Button("Rescan") {
                    Task { await store.scanEmptyCollections() }
                }
                .disabled(store.isScanningEmptyCollections)
                Button {
                    store.confirmEmptyCollectionsDeletion()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedCount == 0)
            }
        }
    }

    private var confirmStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContentUnavailableView(
                "Really Delete \(selectedCount) Collections?",
                systemImage: "exclamationmark.triangle",
                description: Text("This removes the selected empty collections from Linkwarden.")
            )
            Spacer()
            HStack {
                Button("Back") {
                    store.emptyCollectionsStep = .review
                }
                Spacer()
                Button(role: .destructive) {
                    Task { await store.deleteSelectedEmptyCollections() }
                } label: {
                    Label("Delete \(selectedCount)", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var deletingStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Deleting collections...")
                .font(.headline)
            ProgressView(
                value: Double(store.emptyCollectionsDeleteProgress),
                total: Double(max(store.emptyCollectionsDeleteTotal, 1))
            )
            Text("\(store.emptyCollectionsDeleteProgress) of \(store.emptyCollectionsDeleteTotal) processed.")
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var finishedStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContentUnavailableView(
                "Finished",
                systemImage: store.emptyCollectionsFailedCount == 0 ? "checkmark.circle" : "exclamationmark.triangle",
                description: Text(summaryText)
            )
            Spacer()
            HStack {
                Spacer()
                Button("Done") {
                    store.cancelEmptyCollectionsTool()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var summaryText: String {
        if store.emptyCollectionsFailedCount == 0 {
            return "\(store.emptyCollectionsDeletedCount) collections were deleted."
        }
        return "\(store.emptyCollectionsDeletedCount) collections were deleted. \(store.emptyCollectionsFailedCount) could not be deleted."
    }

    private func binding(for collection: LinkwardenCollection) -> Binding<Bool> {
        Binding {
            store.selectedEmptyCollectionIDs.contains(collection.id)
        } set: { isSelected in
            if isSelected {
                store.selectedEmptyCollectionIDs.insert(collection.id)
            } else {
                store.selectedEmptyCollectionIDs.remove(collection.id)
            }
        }
    }
}

private struct LinkDetailView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        Group {
            if let link = store.selectedLink {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(link.displayName)
                                .font(.title.weight(.semibold))
                                .textSelection(.enabled)

                            if let url = link.url {
                                Text(url)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }

                        HStack {
                            Button {
                                store.prepareEditSelectedLink()
                            } label: {
                                Label("Edit", systemImage: "square.and.pencil")
                            }

                            Button {
                                store.openSelectedLink()
                            } label: {
                                Label("Open", systemImage: "safari")
                            }
                            .disabled(link.url == nil)

                            Button {
                                Task { await store.openSelectedArchive() }
                            } label: {
                                Label("Archive", systemImage: "archivebox")
                            }

                            Button {
                                Task { await store.archiveSelectedLink() }
                            } label: {
                                Label("Preserve", systemImage: "arrow.down.doc")
                            }

                            Button(role: .destructive) {
                                Task { await store.deleteSelectedLink() }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .buttonStyle(.bordered)

                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                            if let collectionName = store.collectionName(for: link) {
                                GridRow {
                                    Text("Collection")
                                        .foregroundStyle(.secondary)
                                    Text(collectionName)
                                }
                            }

                            if let createdAt = link.createdAt {
                                GridRow {
                                    Text("Created")
                                        .foregroundStyle(.secondary)
                                    Text(createdAt)
                                }
                            }

                            if let updatedAt = link.updatedAt {
                                GridRow {
                                    Text("Updated")
                                        .foregroundStyle(.secondary)
                                    Text(updatedAt)
                                }
                            }
                        }
                        .font(.callout)

                        if let tags = link.tags, !tags.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Tags")
                                    .font(.headline)
                                FlowLayout(spacing: 8) {
                                    ForEach(tags) { tag in
                                        Label(tag.name, systemImage: "tag")
                                            .font(.caption)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(.quaternary, in: Capsule())
                                    }
                                }
                            }
                        }

                        if let description = link.description, !description.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Description")
                                    .font(.headline)
                                Text(description)
                                    .textSelection(.enabled)
                            }
                        }

                        if let textContent = link.textContent, !textContent.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Readable Text")
                                    .font(.headline)
                                Text(textContent)
                                    .lineLimit(12)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ContentUnavailableView("Select a Link", systemImage: "link")
            }
        }
        .navigationTitle("Details")
    }
}

private struct EditLinkView: View {
    @Bindable var store: LinkwardenStore
    @State private var name = ""
    @State private var selectedCollectionID = -1
    @State private var selectedTagIDs: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Edit Link")
                .font(.title2.weight(.semibold))

            Form {
                TextField("Name", text: $name)

                Picker("Collection", selection: $selectedCollectionID) {
                    Text("Unorganized").tag(-1)
                    ForEach(store.collections) { collection in
                        Text(collection.name).tag(collection.id)
                    }
                }

                Section("Tags") {
                    if store.tags.isEmpty {
                        Text("No tags")
                            .foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            FlowLayout(spacing: 8) {
                                ForEach(store.tags) { tag in
                                    Toggle(tag.name, isOn: binding(for: tag))
                                        .toggleStyle(.button)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .frame(maxHeight: 150)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") {
                    store.isEditingLink = false
                }
                .disabled(store.isUpdatingLink)

                Button {
                    let collection = store.collections.first { $0.id == selectedCollectionID }
                    let tags = store.tags.filter { selectedTagIDs.contains($0.id) }
                    Task { await store.updateSelectedLink(name: name, collection: collection, tags: tags) }
                } label: {
                    Label("Save", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isUpdatingLink)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear {
            if let link = store.selectedLink {
                name = link.name ?? ""
                selectedCollectionID = link.collection?.id ?? link.collectionId ?? -1
                selectedTagIDs = Set((link.tags ?? []).map(\.id))
            }
        }
    }

    private func binding(for tag: LinkwardenTag) -> Binding<Bool> {
        Binding {
            selectedTagIDs.contains(tag.id)
        } set: { isSelected in
            if isSelected {
                selectedTagIDs.insert(tag.id)
            } else {
                selectedTagIDs.remove(tag.id)
            }
        }
    }
}

private struct AddLinkView: View {
    @Bindable var store: LinkwardenStore
    @State private var selectedCollectionID = -1
    @State private var selectedTagIDs: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Add Link")
                .font(.title2.weight(.semibold))

            Form {
                TextField("URL", text: $store.addDraft.url)
                    .textContentType(.URL)
                TextField("Name", text: $store.addDraft.name)
                TextField("Description", text: $store.addDraft.description, axis: .vertical)
                    .lineLimit(3...5)

                Picker("Collection", selection: $selectedCollectionID) {
                    Text("Unorganized").tag(-1)
                    ForEach(store.collections) { collection in
                        Text(collection.name).tag(collection.id)
                    }
                }

                if !store.tags.isEmpty {
                    Section("Tags") {
                        ScrollView {
                            FlowLayout(spacing: 8) {
                                ForEach(store.tags) { tag in
                                    Toggle(tag.name, isOn: binding(for: tag))
                                        .toggleStyle(.button)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .frame(maxHeight: 150)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") {
                    store.isAddingLink = false
                }
                Button {
                    store.addDraft.collection = store.collections.first { $0.id == selectedCollectionID }
                    store.addDraft.tags = store.tags.filter { selectedTagIDs.contains($0.id) }
                    Task { await store.createLink() }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.addDraft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear {
            selectedCollectionID = store.addDraft.collection?.id ?? -1
            selectedTagIDs = Set(store.addDraft.tags.map(\.id))
        }
    }

    private func binding(for tag: LinkwardenTag) -> Binding<Bool> {
        Binding {
            selectedTagIDs.contains(tag.id)
        } set: { isSelected in
            if isSelected {
                selectedTagIDs.insert(tag.id)
            } else {
                selectedTagIDs.remove(tag.id)
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(proposal: proposal, subviews: subviews)
        return CGSize(
            width: proposal.width ?? rows.map(\.width).max() ?? 0,
            height: rows.map(\.height).reduce(0, +) + CGFloat(max(rows.count - 1, 0)) * spacing
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = rows(proposal: proposal, subviews: subviews)
        var y = bounds.minY

        for row in rows {
            var x = bounds.minX
            for element in row.elements {
                element.subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(element.size))
                x += element.size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(proposal: ProposedViewSize, subviews: Subviews) -> [Row] {
        let maxWidth = proposal.width ?? .infinity
        var rows: [Row] = []
        var currentRow = Row()

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if !currentRow.elements.isEmpty && currentRow.width + spacing + size.width > maxWidth {
                rows.append(currentRow)
                currentRow = Row()
            }
            currentRow.append(subview: subview, size: size, spacing: spacing)
        }

        if !currentRow.elements.isEmpty {
            rows.append(currentRow)
        }

        return rows
    }

    private struct Row {
        var elements: [(subview: LayoutSubview, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0

        mutating func append(subview: LayoutSubview, size: CGSize, spacing: CGFloat) {
            if !elements.isEmpty {
                width += spacing
            }
            elements.append((subview, size))
            width += size.width
            height = max(height, size.height)
        }
    }
}

#Preview {
    ContentView()
}
