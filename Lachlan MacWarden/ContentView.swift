import SwiftUI

struct ContentView: View {
    @State private var store: LinkwardenStore
    @Binding private var isActivityLogPresented: Bool
    @Binding private var activityLogWidth: Double

    init(
        store: LinkwardenStore,
        isActivityLogPresented: Binding<Bool>,
        activityLogWidth: Binding<Double>
    ) {
        _store = State(initialValue: store)
        _isActivityLogPresented = isActivityLogPresented
        _activityLogWidth = activityLogWidth
    }

    var body: some View {
        Group {
            if store.isConnected {
                LinkwardenWorkspaceView(
                    store: store,
                    isActivityLogPresented: $isActivityLogPresented,
                    activityLogWidth: $activityLogWidth
                )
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
                Text("Lachlan MacWarden")
                    .font(.largeTitle.weight(.semibold))
                Text("Connect to your self-hosted Linkwarden instance with an access token.")
                    .foregroundStyle(.secondary)
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Server URL")
                        .gridColumnAlignment(.trailing)
                    TextField("Server URL", text: $store.serverURLString)
                        .labelsHidden()
                        .textContentType(.URL)
                }
                GridRow {
                    Text("API Key")
                    SecureField("API Key", text: $store.apiKey)
                        .labelsHidden()
                }
            }
            .textFieldStyle(.roundedBorder)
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
    @Binding var isActivityLogPresented: Bool
    @Binding var activityLogWidth: Double

    var body: some View {
        HSplitView {
            NavigationSplitView {
                SidebarView(store: store)
                    .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            } detail: {
                ZStack {
                    HSplitView {
                        GeometryReader { geometry in
                            LinkListView(store: store)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                        .frame(minWidth: 280, idealWidth: 400, maxWidth: .infinity, maxHeight: .infinity)

                        GeometryReader { geometry in
                            LinkDetailView(store: store)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                        .frame(minWidth: 280, idealWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .opacity(store.selectedTool == nil ? 1 : 0)
                    .allowsHitTesting(store.selectedTool == nil)
                    .accessibilityHidden(store.selectedTool != nil)

                    if let tool = store.selectedTool {
                        ToolCanvasView(store: store, tool: tool)
                    }
                }
                .navigationTitle(store.selectedTool?.title ?? store.scopeTitle)
                .toolbar(removing: store.selectedTool == nil ? nil : .title)
                .toolbar {
                    if let tool = store.selectedTool {
                        ToolbarItem(placement: .navigation) {
                            HStack(spacing: 8) {
                                Image(systemName: tool.symbol)
                                    .accessibilityHidden(true)
                                Text(tool.title)
                                    .font(.headline)
                            }
                        }
                        .sharedBackgroundVisibility(.hidden)
                    }
                }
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
        .confirmationDialog(
            "Regenerate preserved formats?",
            isPresented: $store.isPreserveConfirmationPresented
        ) {
            Button("Preserve Again", role: .destructive) {
                Task { await store.refreshSelectedLinkPreservedFormats() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the existing preserved copies and rebuilds them from the live page. The new copies are queued and may take time to appear.")
        }
            .toolbar {
            ToolbarItemGroup {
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

            if isActivityLogPresented {
                ActivityLogView(
                    entries: store.activityLog,
                    preferredWidth: $activityLogWidth,
                    clearAction: store.clearActivityLog
                )
                .frame(minWidth: 240, idealWidth: activityLogWidth, maxWidth: 520)
            }
        }
    }
}

private struct ToolCanvasView: View {
    @Bindable var store: LinkwardenStore
    let tool: WorkspaceTool

    var body: some View {
        Group {
            switch tool {
            case .tagManager: TagManagerView(store: store)
            case .tagMerge: TagMergeSuggestionsToolView(store: store)
            case .collectionMerge: CollectionMergeSuggestionsToolView(store: store)
            case .deduplicate: LinkDeduplicationToolView(store: store)
            case .deadLinks: DeadLinkToolView(store: store)
            case .emptyTags: EmptyTagsToolView(store: store)
            case .emptyCollections: EmptyCollectionsToolView(store: store)
            }
        }
        .frame(maxWidth: tool == .tagManager ? .infinity : 680, maxHeight: tool == .tagManager ? .infinity : 650)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ActivityLogView: View {
    let entries: [ActivityLogEntry]
    @Binding var preferredWidth: Double
    let clearAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Activity Log", systemImage: "text.alignleft")
                    .font(.headline)
                Spacer()
                Button("Clear", action: clearAction)
                    .disabled(entries.isEmpty)
            }
            .padding()

            Divider()

            if entries.isEmpty {
                ContentUnavailableView(
                    "No Activity Yet",
                    systemImage: "clock",
                    description: Text("Messages about app activity and server communication appear here.")
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(entries.reversed()) { entry in
                            ActivityLogRow(entry: entry)
                        }
                    }
                    .padding()
                }
            }
        }
        .accessibilityIdentifier("activityLogPane")
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        saveWidth(proxy.size.width)
                    }
                    .onChange(of: proxy.size.width) { _, width in
                        saveWidth(width)
                    }
            }
        }
    }

    private func saveWidth(_ width: CGFloat) {
        guard (240...520).contains(width) else { return }
        preferredWidth = Double(width)
    }
}

private struct ActivityLogRow: View {
    let entry: ActivityLogEntry

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry.level.systemImage)
                .foregroundStyle(entry.level == .error ? .red : .secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.message)
                    .fixedSize(horizontal: false, vertical: true)
                Text(entry.timestamp, format: .dateTime.hour().minute().second())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SidebarView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tools")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)

                ForEach(WorkspaceTool.allCases, id: \.self) { tool in
                    Button {
                        store.openTool(tool)
                    } label: {
                        Label(tool.title, systemImage: tool.symbol)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 5)
                            .padding(.horizontal, 10)
                            .background(store.selectedTool == tool ? Color.accentColor.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(tool.accessibilityID)
                    .accessibilityAddTraits(store.selectedTool == tool ? .isSelected : [])
                }

                Divider().padding(.vertical, 6)
                Text("Link Management")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                Button {
                    store.selectedTool = nil
                    Task { await store.selectScope(.all) }
                } label: {
                    Label("All Links", systemImage: "tray.full")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 10)
                        .background(store.selectedTool == nil && store.selectedScope == .all ? Color.accentColor.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("allLinksSidebarButton")
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)

            List(selection: Binding<LinkScope?>(
                get: { store.selectedTool == nil ? store.selectedScope : nil },
                set: { scope in
                    guard let scope else { return }
                    store.selectedTool = nil
                    Task { await store.selectScope(scope) }
                }
            )) {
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
            .listStyle(.sidebar)
            .accessibilityIdentifier("libraryScopeList")
        }
        .navigationTitle("Lachlan MacWarden")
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
                .disabled(store.isToolWorking || store.isLoading)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
    }
}

private struct LinkListView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        List(selection: Binding(
            get: { store.selectedLink?.id },
            set: { selectedLinkID in
                store.selectedLink = store.filteredLinks.first { $0.id == selectedLinkID }
            }
        )) {
            ForEach(store.filteredLinks) { link in
                LinkRowView(link: link)
                    .tag(link.id)
            }
        }
        .overlay {
            if !store.isLoading && store.filteredLinks.isEmpty {
                ContentUnavailableView("No Links", systemImage: "link", description: Text("Try another search or add a new Linkwarden link."))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if store.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .padding(8)
                    .accessibilityLabel("Loading links")
                    .allowsHitTesting(false)
            }
        }
        .accessibilityIdentifier("linkList")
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

private struct LinearLoadingView: View {
    var title: String

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.headline)
            ProgressView()
                .progressViewStyle(.linear)
            Text("This may take a moment.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 320)
    }
}

private struct LinkDeduplicationToolView: View {
    @Bindable var store: LinkwardenStore
    @State private var tagContentHeight: CGFloat = 32

    private let maximumTagListHeight: CGFloat = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch store.linkDeduplicationStep {
            case .scan:
                scanStep
            case .review:
                reviewStep
            case .finished:
                finishedStep
            }
        }
        .padding(24)
        .frame(maxWidth: 760, maxHeight: .infinity)
    }

    private var scanStep: some View {
        VStack(spacing: 16) {
            if store.isScanningLinkDuplicates {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. Load Links")
                            .font(.headline)
                        ProgressView(
                            value: Double(store.linkDeduplicationLoadProgress),
                            total: Double(max(store.linkDeduplicationLoadProgressTotal, 1))
                        )
                        Text(linkDeduplicationLoadProgressText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("2. Analyze Links")
                            .font(.headline)
                        ProgressView(
                            value: Double(store.linkDeduplicationAnalysisProgress),
                            total: Double(max(store.linkDeduplicationAnalysisProgressTotal, 1))
                        )
                        Text(linkDeduplicationAnalysisProgressText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    "Scan Links",
                    systemImage: "magnifyingglass",
                    description: Text("Find duplicate URLs and review each merge.")
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }

            HStack {
                if store.isScanningLinkDuplicates {
                    Button("Stop") {
                        store.stopToolScan(.deduplicate)
                    }
                    .accessibilityIdentifier("stopScan-deduplicate")
                }
                Button {
                    store.startToolScan(.deduplicate)
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("scanDuplicateLinksButton")
                .buttonStyle(.borderedProminent)
                .disabled(store.isScanningLinkDuplicates)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            if store.isApplyingLinkDuplicateMerge {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(store.linkDeduplicationActionTitle)
                            .font(.headline)
                        ProgressView(
                            value: Double(store.linkDeduplicationProgress),
                            total: Double(max(store.linkDeduplicationProgressTotal, 1))
                        )
                        Text(linkDeduplicationProgressText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Refresh Links")
                            .font(.headline)
                        ProgressView(
                            value: Double(store.linkDeduplicationRefreshProgress),
                            total: Double(max(store.linkDeduplicationRefreshProgressTotal, 1))
                        )
                        Text(linkDeduplicationRefreshProgressText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else if let group = store.currentLinkDuplicateGroup {
                Text("Duplicate \(store.currentLinkDuplicateGroupIndex + 1) of \(store.linkDuplicateGroups.count)")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 12) {
                    if let url = URL(string: group.normalizedURL) {
                        Link(group.normalizedURL, destination: url)
                            .font(.headline)
                            .textSelection(.enabled)
                    } else {
                        Text(group.normalizedURL)
                            .font(.headline)
                            .textSelection(.enabled)
                    }

                    Text("Found \(group.links.count) duplicates. Removing \(group.linksToDeleteCount).")
                        .foregroundStyle(.secondary)

                    Picker("Category", selection: $store.linkDeduplicationCollectionID) {
                        Text("Unorganized").tag(-1)
                        ForEach(group.collectionOptions) { collection in
                            Text(collection.name).tag(collection.id)
                        }
                    }

                    if !group.tags.isEmpty {
                        GroupBox {
                            ScrollView {
                                FlowLayout(spacing: 8) {
                                    ForEach(group.tags) { tag in
                                        Label(tag.name, systemImage: "tag")
                                            .font(.caption)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(.quaternary, in: Capsule())
                                    }
                                }
                                .padding(.vertical, 4)
                                .background {
                                    GeometryReader { proxy in
                                        Color.clear.preference(
                                            key: TagContentHeightPreferenceKey.self,
                                            value: proxy.size.height
                                        )
                                    }
                                }
                            }
                            .frame(height: min(max(tagContentHeight, 32), maximumTagListHeight))
                            .scrollDisabled(tagContentHeight <= maximumTagListHeight)
                            .scrollIndicators(
                                tagContentHeight > maximumTagListHeight ? .visible : .hidden,
                                axes: .vertical
                            )
                            .onPreferenceChange(TagContentHeightPreferenceKey.self) { height in
                                tagContentHeight = height
                            }
                        } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text("New Tags")
                                    .font(.headline)
                                Text("\(group.tags.count) total")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    GroupBox("Duplicate Links") {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(group.links) { link in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(link.displayName)
                                            .font(.headline)
                                        if group.keeper?.id == link.id {
                                            Text("Keep")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    if let url = link.url {
                                        Text(url)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let collectionName = store.collectionName(for: link) {
                                        Label(collectionName, systemImage: "folder")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 8)

                                Divider()
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(minHeight: 160, maxHeight: .infinity)
                    .scrollIndicators(.visible, axes: .vertical)
                }
            } else {
                ContentUnavailableView("No Duplicates", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }

            Spacer()
            HStack {
                Button("Cancel") {
                    store.cancelLinkDeduplicationTool()
                }
                .disabled(store.isApplyingLinkDuplicateMerge)
                Button(role: .destructive) {
                    Task { await store.deleteCurrentLinkDuplicateGroup() }
                } label: {
                    Label("Delete All", systemImage: "trash")
                }
                .accessibilityIdentifier("deleteAllDuplicateLinksButton")
                .keyboardShortcut("d", modifiers: .command)
                .disabled(store.isApplyingLinkDuplicateMerge)
                Spacer()
                Button {
                    store.rejectCurrentLinkDuplicateGroup()
                } label: {
                    Label("Reject", systemImage: "xmark")
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(store.isApplyingLinkDuplicateMerge)
                Button {
                    Task { await store.acceptCurrentLinkDuplicateGroup() }
                } label: {
                    Label("Accept", systemImage: "checkmark")
                }
                .accessibilityIdentifier("acceptDuplicateLinksButton")
                .keyboardShortcut(.return, modifiers: [])
                .buttonStyle(.borderedProminent)
                .disabled(store.isApplyingLinkDuplicateMerge)
            }
        }
    }

    private var finishedStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContentUnavailableView(
                "Finished",
                systemImage: "checkmark.circle",
                description: Text("Merged \(store.acceptedLinkDuplicateGroups) groups. Deleted \(store.deletedDuplicateLinksCount) links across \(store.deletedLinkDuplicateGroups) groups. Rejected \(store.rejectedLinkDuplicateGroups).")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            Spacer()
            HStack {
                Button("Rescan") {
                    store.startToolScan(.deduplicate)
                }
                Spacer()
                Button("Done") {
                    store.cancelLinkDeduplicationTool()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var linkDeduplicationLoadProgressText: String {
        "\(store.linkDeduplicationProgressLabel) \(store.linkDeduplicationLoadProgress) of \(store.linkDeduplicationLoadProgressTotal) links loaded."
    }

    private var linkDeduplicationAnalysisProgressText: String {
        guard store.linkDeduplicationAnalysisProgressTotal > 0 else {
            return "Waiting for links to finish loading."
        }

        return "\(store.linkDeduplicationAnalysisProgress) of \(store.linkDeduplicationAnalysisProgressTotal) analysis steps complete."
    }

    private var linkDeduplicationProgressText: String {
        if store.linkDeduplicationProgressLabel.isEmpty {
            return "\(store.linkDeduplicationProgress) of \(store.linkDeduplicationProgressTotal) processed."
        }

        return "\(store.linkDeduplicationProgressLabel) \(store.linkDeduplicationProgress) of \(store.linkDeduplicationProgressTotal) processed."
    }

    private var linkDeduplicationRefreshProgressText: String {
        if store.linkDeduplicationRefreshProgressLabel.isEmpty {
            return "\(store.linkDeduplicationRefreshProgress) of \(store.linkDeduplicationRefreshProgressTotal) refresh steps complete."
        }

        return "\(store.linkDeduplicationRefreshProgressLabel) \(store.linkDeduplicationRefreshProgress) of \(store.linkDeduplicationRefreshProgressTotal) refresh steps complete."
    }
}

private struct TagContentHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct TagMergeSuggestionsToolView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch store.tagMergeSuggestionsStep {
            case .scan:
                scanStep
            case .review:
                reviewStep
            case .finished:
                finishedStep
            }
        }
        .padding(24)
        .frame(maxWidth: 760, maxHeight: .infinity)
        .interactiveDismissDisabled(store.isScanningTagMergeSuggestions || store.isApplyingTagMergeSuggestion)
    }

    private var scanStep: some View {
        VStack(spacing: 16) {
            if store.isScanningTagMergeSuggestions {
                LinearLoadingView(title: "Scanning tags...")
                    .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    "Scan Tags",
                    systemImage: "magnifyingglass",
                    description: Text("Find similar tag names and review each possible merge.")
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }
            HStack {
                if store.isScanningTagMergeSuggestions {
                    Button("Stop") {
                        store.stopToolScan(.tagMerge)
                    }
                    .accessibilityIdentifier("stopScan-tagMerge")
                }
                Button {
                    store.startToolScan(.tagMerge)
                } label: {
                    Label(store.isScanningTagMergeSuggestions ? "Scanning..." : "Scan", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isScanningTagMergeSuggestions)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let suggestion = store.currentTagMergeSuggestion {
                Text("Suggestion \(store.currentTagMergeSuggestionIndex + 1) of \(store.tagMergeSuggestions.count)")
                    .foregroundStyle(.secondary)

                MergeSuggestionPairView(
                    sourceName: "#\(suggestion.source.name)",
                    sourceCount: suggestion.source.linkCount,
                    sourceID: suggestion.source.id,
                    targetName: "#\(suggestion.target.name)",
                    targetID: suggestion.target.id,
                    targetCount: suggestion.target.linkCount,
                    score: suggestion.score,
                    sourceSystemImage: "tag",
                    targetSystemImage: "tag",
                    reverseDirection: { store.reverseCurrentTagMergeSuggestion() },
                    isReversingDisabled: store.isApplyingTagMergeSuggestion
                )
            } else {
                ContentUnavailableView("No Suggestions", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }

            if store.isApplyingTagMergeSuggestion {
                ProgressView(value: Double(store.tagMergeSuggestionProgress), total: Double(max(store.tagMergeSuggestionProgressTotal, 1)))
                Text("\(store.tagMergeSuggestionProgress) of \(store.tagMergeSuggestionProgressTotal) processed.")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Cancel") {
                    store.cancelTagMergeSuggestionsTool()
                }
                .disabled(store.isApplyingTagMergeSuggestion)
                Spacer()
                Button {
                    store.rejectCurrentTagMergeSuggestion()
                } label: {
                    Label("Reject", systemImage: "xmark")
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(store.isApplyingTagMergeSuggestion)
                Button {
                    Task { await store.acceptCurrentTagMergeSuggestion() }
                } label: {
                    Label("Accept", systemImage: "checkmark")
                }
                .keyboardShortcut(.return, modifiers: [])
                .buttonStyle(.borderedProminent)
                .disabled(store.isApplyingTagMergeSuggestion)
            }
        }
    }

    private var finishedStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContentUnavailableView(
                "Finished",
                systemImage: "checkmark.circle",
                description: Text("Accepted \(store.acceptedTagMergeSuggestions) suggestions. Rejected \(store.rejectedTagMergeSuggestions).")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            Spacer()
            HStack {
                Button("Rescan") {
                    store.startToolScan(.tagMerge)
                }
                Spacer()
                Button("Done") {
                    store.cancelTagMergeSuggestionsTool()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct CollectionMergeSuggestionsToolView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch store.collectionMergeSuggestionsStep {
            case .scan:
                scanStep
            case .review:
                reviewStep
            case .finished:
                finishedStep
            }
        }
        .padding(24)
        .frame(maxWidth: 760, maxHeight: .infinity)
        .interactiveDismissDisabled(store.isScanningCollectionMergeSuggestions || store.isApplyingCollectionMergeSuggestion)
    }

    private var scanStep: some View {
        VStack(spacing: 16) {
            if store.isScanningCollectionMergeSuggestions {
                LinearLoadingView(title: "Scanning collections...")
                    .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    "Scan Collections",
                    systemImage: "magnifyingglass",
                    description: Text("Find similar collection names and review each possible merge.")
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }
            HStack {
                if store.isScanningCollectionMergeSuggestions {
                    Button("Stop") {
                        store.stopToolScan(.collectionMerge)
                    }
                    .accessibilityIdentifier("stopScan-collectionMerge")
                }
                Button {
                    store.startToolScan(.collectionMerge)
                } label: {
                    Label(store.isScanningCollectionMergeSuggestions ? "Scanning..." : "Scan", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isScanningCollectionMergeSuggestions)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let suggestion = store.currentCollectionMergeSuggestion {
                Text("Suggestion \(store.currentCollectionMergeSuggestionIndex + 1) of \(store.collectionMergeSuggestions.count)")
                    .foregroundStyle(.secondary)

                MergeSuggestionPairView(
                    sourceName: suggestion.source.name,
                    sourceCount: suggestion.source.linkCount,
                    sourceID: suggestion.source.id,
                    targetName: suggestion.target.name,
                    targetID: suggestion.target.id,
                    targetCount: suggestion.target.linkCount,
                    score: suggestion.score,
                    sourceSystemImage: suggestion.source.isPublic == true ? "folder.badge.person.crop" : "folder",
                    targetSystemImage: suggestion.target.isPublic == true ? "folder.badge.person.crop" : "folder",
                    reverseDirection: { store.reverseCurrentCollectionMergeSuggestion() },
                    isReversingDisabled: store.isApplyingCollectionMergeSuggestion,
                    reverseAccessibilityID: "reverseCollectionMergeDirectionButton"
                )
            } else {
                ContentUnavailableView("No Suggestions", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }

            if store.isApplyingCollectionMergeSuggestion {
                ProgressView(value: Double(store.collectionMergeSuggestionProgress), total: Double(max(store.collectionMergeSuggestionProgressTotal, 1)))
                Text("\(store.collectionMergeSuggestionProgress) of \(store.collectionMergeSuggestionProgressTotal) processed.")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Cancel") {
                    store.cancelCollectionMergeSuggestionsTool()
                }
                .disabled(store.isApplyingCollectionMergeSuggestion)
                Spacer()
                Button {
                    store.rejectCurrentCollectionMergeSuggestion()
                } label: {
                    Label("Reject", systemImage: "xmark")
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(store.isApplyingCollectionMergeSuggestion)
                Button {
                    Task { await store.acceptCurrentCollectionMergeSuggestion() }
                } label: {
                    Label("Accept", systemImage: "checkmark")
                }
                .keyboardShortcut(.return, modifiers: [])
                .buttonStyle(.borderedProminent)
                .disabled(store.isApplyingCollectionMergeSuggestion)
            }
        }
    }

    private var finishedStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContentUnavailableView(
                "Finished",
                systemImage: "checkmark.circle",
                description: Text("Accepted \(store.acceptedCollectionMergeSuggestions) suggestions. Rejected \(store.rejectedCollectionMergeSuggestions).")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            Spacer()
            HStack {
                Button("Rescan") {
                    store.startToolScan(.collectionMerge)
                }
                Spacer()
                Button("Done") {
                    store.cancelCollectionMergeSuggestionsTool()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct MergeSuggestionPairView: View {
    var sourceName: String
    var sourceCount: Int?
    var sourceID: Int
    var targetName: String
    var targetID: Int
    var targetCount: Int?
    var score: Double
    var sourceSystemImage: String
    var targetSystemImage: String
    var reverseDirection: (() -> Void)? = nil
    var isReversingDisabled = false
    var reverseAccessibilityID = "reverseTagMergeDirectionButton"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            suggestionRow(title: "From", name: sourceName, count: sourceCount, id: sourceID, systemImage: sourceSystemImage, edge: .bottom)
            Group {
                if let reverseDirection {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            reverseDirection()
                        }
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.title3)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isReversingDisabled)
                    .help("Reverse merge direction")
                    .accessibilityLabel("Reverse merge direction")
                    .accessibilityIdentifier(reverseAccessibilityID)
                } else {
                    Image(systemName: "arrow.down")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            suggestionRow(title: "Into", name: targetName, count: targetCount, id: targetID, systemImage: targetSystemImage, edge: .top)

            Text("\(Int((score * 100).rounded()))% match")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(reverseDirection == nil ? 16 : 0)
        .background {
            if reverseDirection == nil {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
            }
        }
    }

    private func suggestionRow(title: String, name: String, count: Int?, id: Int, systemImage: String, edge: Edge) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(name)
                    .font(.headline)
                    .id(id)
                    .transition(.move(edge: edge).combined(with: .opacity))
            }
            Spacer()
            if let count {
                Text(count, format: .number)
                    .foregroundStyle(.secondary)
                    .id(id)
                    .transition(.move(edge: edge).combined(with: .opacity))
            }
        }
        .padding(reverseDirection == nil ? 0 : 12)
        .background {
            if reverseDirection != nil {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
            }
        }
    }
}

private struct TagManagerView: View {
    @Bindable var store: LinkwardenStore
    @State private var tagSearchText = ""
    @State private var isDeleteConfirmationPresented = false
    @State private var isMergeConfirmationPresented = false

    private var visibleTags: [LinkwardenTag] {
        let query = tagSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.tags }
        return store.tags.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var selectedDeleteCount: Int {
        store.selectedTagManagerTagIDs.count
    }

    private var selectedMergeSourceCount: Int {
        store.selectedTagManagerMergeSourceIDs.subtracting([store.tagManagerMergeTargetID]).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("Mode", selection: $store.tagManagerMode) {
                ForEach(TagManagerMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(store.isTagManagerWorking)

            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search tags", text: $tagSearchText)
                    .textFieldStyle(.plain)
                if !tagSearchText.isEmpty {
                    Button {
                        tagSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            .disabled(store.isTagManagerWorking)

            Group {
                switch store.tagManagerMode {
                case .delete:
                    deleteTagsView
                case .merge:
                    mergeTagsView
                case .rename:
                    renameTagView
                }
            }

            if store.isTagManagerWorking {
                ProgressView(value: Double(store.tagManagerProgress), total: Double(max(store.tagManagerProgressTotal, 1)))
                Text("\(store.tagManagerProgress) of \(store.tagManagerProgressTotal) processed.")
                    .foregroundStyle(.secondary)
            }

            if let summary = store.tagManagerSummary {
                Label(summary, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }

            Spacer()
            footer
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .interactiveDismissDisabled(store.isTagManagerWorking)
        .confirmationDialog(
            "Delete \(selectedDeleteCount) Tags?",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Delete \(selectedDeleteCount)", role: .destructive) {
                Task { await store.deleteSelectedTags() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Merge \(selectedMergeSourceCount) Tags?",
            isPresented: $isMergeConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Merge \(selectedMergeSourceCount)", role: .destructive) {
                Task { await store.mergeSelectedTags() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: store.tagManagerRenameTagID) {
            store.tagManagerRenameSelectionChanged()
        }
        .onChange(of: store.tagManagerMergeTargetID) {
            store.selectedTagManagerMergeSourceIDs.remove(store.tagManagerMergeTargetID)
        }
    }

    private var deleteTagsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.tags.isEmpty {
                ContentUnavailableView("No Tags", systemImage: "tag")
            } else if visibleTags.isEmpty {
                ContentUnavailableView("No Matches", systemImage: "magnifyingglass")
            } else {
                List(visibleTags) { tag in
                    Toggle(isOn: deleteBinding(for: tag)) {
                        tagRow(tag)
                    }
                }
                .frame(minHeight: 240)
            }
        }
    }

    private var mergeTagsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Target", selection: $store.tagManagerMergeTargetID) {
                Text("Choose a tag").tag(-1)
                ForEach(visibleTags) { tag in
                    Text("#\(tag.name)").tag(tag.id)
                }
            }

            if store.tags.isEmpty {
                ContentUnavailableView("No Tags", systemImage: "tag")
            } else if visibleTags.filter({ $0.id != store.tagManagerMergeTargetID }).isEmpty {
                ContentUnavailableView("No Matches", systemImage: "magnifyingglass")
            } else {
                List(visibleTags.filter { $0.id != store.tagManagerMergeTargetID }) { tag in
                    Toggle(isOn: mergeSourceBinding(for: tag)) {
                        tagRow(tag)
                    }
                }
                .frame(minHeight: 220)
            }
        }
    }

    private var renameTagView: some View {
        Form {
            Picker("Tag", selection: $store.tagManagerRenameTagID) {
                Text("Choose a tag").tag(-1)
                ForEach(visibleTags) { tag in
                    Text("#\(tag.name)").tag(tag.id)
                }
            }

            TextField("Name", text: $store.tagManagerRenameName)
        }
        .formStyle(.grouped)
    }

    private var footer: some View {
        HStack {
            Spacer()

            switch store.tagManagerMode {
            case .delete:
                Button(role: .destructive) {
                    isDeleteConfirmationPresented = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedDeleteCount == 0 || store.isTagManagerWorking)
            case .merge:
                Button(role: .destructive) {
                    isMergeConfirmationPresented = true
                } label: {
                    Label("Merge", systemImage: "arrow.triangle.merge")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.tagManagerMergeTargetID == -1 || selectedMergeSourceCount == 0 || store.isTagManagerWorking)
            case .rename:
                Button {
                    Task { await store.renameTag() }
                } label: {
                    Label("Rename", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.tagManagerRenameTagID == -1 || store.tagManagerRenameName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isTagManagerWorking)
            }
        }
    }

    private func tagRow(_ tag: LinkwardenTag) -> some View {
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
    }

    private func deleteBinding(for tag: LinkwardenTag) -> Binding<Bool> {
        Binding {
            store.selectedTagManagerTagIDs.contains(tag.id)
        } set: { isSelected in
            if isSelected {
                store.selectedTagManagerTagIDs.insert(tag.id)
            } else {
                store.selectedTagManagerTagIDs.remove(tag.id)
            }
        }
    }

    private func mergeSourceBinding(for tag: LinkwardenTag) -> Binding<Bool> {
        Binding {
            store.selectedTagManagerMergeSourceIDs.contains(tag.id)
        } set: { isSelected in
            if isSelected {
                store.selectedTagManagerMergeSourceIDs.insert(tag.id)
            } else {
                store.selectedTagManagerMergeSourceIDs.remove(tag.id)
            }
        }
    }
}

private struct EmptyTagsToolView: View {
    @Bindable var store: LinkwardenStore

    private var selectedCount: Int {
        store.selectedEmptyTagIDs.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch store.emptyTagsStep {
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
        .frame(maxWidth: 760, maxHeight: .infinity)
        .interactiveDismissDisabled(store.isDeletingEmptyTags || store.isScanningEmptyTags)
    }

    private var scanStep: some View {
        VStack(spacing: 16) {
            if store.isScanningEmptyTags {
                LinearLoadingView(title: "Scanning tags...")
                    .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    "Scan Tags",
                    systemImage: "magnifyingglass",
                    description: Text("Find tags with zero links before choosing what to delete.")
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }
            HStack {
                if store.isScanningEmptyTags {
                    Button("Stop") {
                        store.stopToolScan(.emptyTags)
                    }
                    .accessibilityIdentifier("stopScan-emptyTags")
                }
                Button {
                    store.startToolScan(.emptyTags)
                } label: {
                    Label(store.isScanningEmptyTags ? "Scanning..." : "Scan", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isScanningEmptyTags)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.emptyTagCandidates.isEmpty {
                ContentUnavailableView("No Empty Tags", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                Text("\(store.emptyTagCandidates.count) empty tags found.")
                    .foregroundStyle(.secondary)

                List(store.emptyTagCandidates) { tag in
                    Toggle(isOn: binding(for: tag)) {
                        Label(tag.name, systemImage: "tag")
                    }
                }
                .frame(minHeight: 180)
            }

            Spacer()
            HStack {
                Button("Cancel") {
                    store.cancelEmptyTagsTool()
                }
                Spacer()
                Button("Rescan") {
                    store.startToolScan(.emptyTags)
                }
                .disabled(store.isScanningEmptyTags)
                Button {
                    store.confirmEmptyTagsDeletion()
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
                "Really Delete \(selectedCount) Tags?",
                systemImage: "exclamationmark.triangle",
                description: Text("This removes the selected empty tags from Linkwarden.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            Spacer()
            HStack {
                Button("Back") {
                    store.emptyTagsStep = .review
                }
                Spacer()
                Button(role: .destructive) {
                    Task { await store.deleteSelectedEmptyTags() }
                } label: {
                    Label("Delete \(selectedCount)", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var deletingStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Deleting tags...")
                .font(.headline)
            ProgressView(
                value: Double(store.emptyTagsDeleteProgress),
                total: Double(max(store.emptyTagsDeleteTotal, 1))
            )
            Text("\(store.emptyTagsDeleteProgress) of \(store.emptyTagsDeleteTotal) processed.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var finishedStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContentUnavailableView(
                "Finished",
                systemImage: "checkmark.circle",
                description: Text("\(store.emptyTagsDeletedCount) tags were deleted.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            Spacer()
            HStack {
                Spacer()
                Button("Done") {
                    store.cancelEmptyTagsTool()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func binding(for tag: LinkwardenTag) -> Binding<Bool> {
        Binding {
            store.selectedEmptyTagIDs.contains(tag.id)
        } set: { isSelected in
            if isSelected {
                store.selectedEmptyTagIDs.insert(tag.id)
            } else {
                store.selectedEmptyTagIDs.remove(tag.id)
            }
        }
    }
}

private struct EmptyCollectionsToolView: View {
    @Bindable var store: LinkwardenStore

    private var selectedCount: Int {
        store.selectedEmptyCollectionIDs.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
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
        .frame(maxWidth: 760, maxHeight: .infinity)
        .interactiveDismissDisabled(store.isDeletingEmptyCollections || store.isScanningEmptyCollections)
    }

    private var scanStep: some View {
        VStack(spacing: 16) {
            if store.isScanningEmptyCollections {
                LinearLoadingView(title: "Scanning collections...")
                    .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    "Scan Collections",
                    systemImage: "magnifyingglass",
                    description: Text("Find collections with zero links before choosing what to delete.")
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }
            HStack {
                if store.isScanningEmptyCollections {
                    Button("Stop") {
                        store.stopToolScan(.emptyCollections)
                    }
                    .accessibilityIdentifier("stopScan-emptyCollections")
                }
                Button {
                    store.startToolScan(.emptyCollections)
                } label: {
                    Label(store.isScanningEmptyCollections ? "Scanning..." : "Scan", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isScanningEmptyCollections)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.emptyCollectionCandidates.isEmpty {
                ContentUnavailableView("No Empty Collections", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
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
                    store.startToolScan(.emptyCollections)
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
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var finishedStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ContentUnavailableView(
                "Finished",
                systemImage: store.emptyCollectionsFailedCount == 0 ? "checkmark.circle" : "exclamationmark.triangle",
                description: Text(summaryText)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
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

                            if let url = link.url, let destination = URL(string: url) {
                                Link(url, destination: destination)
                                    .font(.callout)
                                    .foregroundStyle(.blue)
                            } else if let url = link.url {
                                Text(url)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }

                        HStack {
                            Button {
                                Task { await store.prepareEditSelectedLink() }
                            } label: {
                                Label("Edit", systemImage: "square.and.pencil")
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
                                    HumanizedDateText(timestamp: createdAt)
                                }
                            }

                            if let updatedAt = link.updatedAt {
                                GridRow {
                                    Text("Updated")
                                        .foregroundStyle(.secondary)
                                    HumanizedDateText(timestamp: updatedAt)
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

                        PreservedFormatsSection(
                            formats: link.preservedFormats,
                            isPreserving: store.isPreservingSelectedLink,
                            isOpening: store.isOpeningPreservedFormat,
                            refresh: {
                                store.requestSelectedLinkPreservation()
                            },
                            open: { format in
                                Task { await store.openSelectedPreservedFormat(format) }
                            }
                        )

                        if let description = link.description, !description.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Description")
                                    .font(.headline)
                                Text(description)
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
    }
}

private struct HumanizedDateText: View {
    let timestamp: String
    @State private var isShowingFullDate = false

    var body: some View {
        if let date = LinkwardenTimestampParser.date(from: timestamp) {
            Button {
                isShowingFullDate = true
            } label: {
                RelativeDateLabel(date: date)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show full date and time: \(date.formatted(date: .complete, time: .standard))")
            .popover(isPresented: $isShowingFullDate, arrowEdge: .bottom) {
                Text(date, format: .dateTime.weekday(.wide).month(.wide).day().year().hour().minute())
                    .multilineTextAlignment(.leading)
                    .padding()
            }
        } else {
            Text(timestamp)
        }
    }
}

private struct RelativeDateLabel: View {
    let date: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if date <= context.date && context.date.timeIntervalSince(date) < 5 * 60 {
                Text("Less than 5 minutes ago")
            } else {
                Text(date, style: .relative)
            }
        }
    }
}

private enum LinkwardenTimestampParser {
    static func date(from timestamp: String) -> Date? {
        if let date = try? Date(timestamp, strategy: .iso8601) {
            return date
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: timestamp)
    }
}

private struct PreservedFormatsSection: View {
    let formats: [PreservedFormat]
    let isPreserving: Bool
    let isOpening: Bool
    let refresh: () -> Void
    let open: (PreservedFormat) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Preserved Formats")
                    .font(.headline)
                Button(action: refresh) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(isPreserving)
                .accessibilityLabel(isPreserving ? "Preservation is being queued" : "Preserve formats again")
                Spacer()
            }

            if formats.isEmpty {
                Text("No preserved formats are available yet.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(formats) { format in
                        PreservedFormatRow(
                            format: format,
                            isOpening: isOpening,
                            open: { open(format) }
                        )
                        if format != formats.last {
                            Divider()
                        }
                    }
                }
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .frame(maxWidth: 520, alignment: .leading)
    }
}

private struct PreservedFormatRow: View {
    let format: PreservedFormat
    let isOpening: Bool
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label(format.title, systemImage: format.systemImage)
            Spacer()
            Button(action: open) {
                Image(systemName: "arrow.up.forward.square")
            }
            .buttonStyle(.borderless)
            .disabled(isOpening)
            .accessibilityLabel(Text(format.openAccessibilityLabel))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

private struct EditLinkView: View {
    @Bindable var store: LinkwardenStore
    @State private var name = ""
    @State private var url = ""
    @State private var description = ""
    @State private var selectedCollectionID = -1
    @State private var selectedTagIDs: Set<Int> = []
    @State private var newTagNames: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Edit Link")
                .font(.title2.weight(.semibold))

            LinkEditDetailsSection(name: $name, url: $url, description: $description)

            LinkEditOrganizationSection(
                collections: store.collections,
                tags: store.tags,
                selectedCollectionID: $selectedCollectionID,
                selectedTagIDs: $selectedTagIDs,
                newTagNames: $newTagNames
            )

            EditLinkActions(
                isUpdating: store.isUpdatingLink,
                cancel: store.cancelLinkEditing,
                save: {
                    let collection = store.collections.first { $0.id == selectedCollectionID }
                    let tags = store.tags.filter { selectedTagIDs.contains($0.id) }
                    Task {
                        await store.updateSelectedLink(
                            name: name,
                            url: url,
                            description: description,
                            collection: collection,
                            tags: tags,
                            newTagNames: newTagNames
                        )
                    }
                }
            )
        }
        .padding(24)
        .frame(width: 580)
        .onAppear {
            if let link = store.selectedLink {
                name = link.name ?? ""
                url = link.url ?? ""
                description = link.description ?? ""
                selectedCollectionID = link.collection?.id ?? link.collectionId ?? -1
                selectedTagIDs = Set((link.tags ?? []).map(\.id))
                newTagNames = []
            }
        }
    }
}

private struct LinkEditDetailsSection: View {
    @Binding var name: String
    @Binding var url: String
    @Binding var description: String

    var body: some View {
        GroupBox("Link Details") {
            VStack(alignment: .leading, spacing: 14) {
                LabeledTextField(
                    title: "Name",
                    prompt: "Give this link a title",
                    text: $name
                )
                LabeledTextField(
                    title: "URL",
                    prompt: "https://example.com",
                    text: $url,
                    contentType: .URL
                )
                LabeledMultilineTextField(text: $description)
            }
            .padding(.top, 4)
        }
    }
}

private struct LabeledTextField: View {
    let title: LocalizedStringKey
    let prompt: LocalizedStringKey
    @Binding var text: String
    var contentType: NSTextContentType?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)

            TextField(text: $text, prompt: Text(prompt)) {
                EmptyView()
            }
            .textContentType(contentType)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel(Text(title))
        }
    }
}

private struct LabeledMultilineTextField: View {
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Description")
                .font(.headline)

            TextField(
                text: $text,
                prompt: Text("Add notes about this link"),
                axis: .vertical
            ) {
                EmptyView()
            }
            .lineLimit(3...5)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Description")
        }
    }
}

private struct LinkEditOrganizationSection: View {
    let collections: [LinkwardenCollection]
    let tags: [LinkwardenTag]
    @Binding var selectedCollectionID: Int
    @Binding var selectedTagIDs: Set<Int>
    @Binding var newTagNames: [String]

    var body: some View {
        GroupBox("Organization") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Collection")
                        .font(.headline)

                    Picker("Collection", selection: $selectedCollectionID) {
                        Text("Unorganized").tag(-1)
                        ForEach(collections) { collection in
                            Text(collection.name).tag(collection.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                TagTokenEditor(
                    availableTags: tags,
                    selectedTagIDs: $selectedTagIDs,
                    newTagNames: $newTagNames
                )
            }
            .padding(.top, 4)
        }
    }
}

private struct TagTokenEditor: View {
    let availableTags: [LinkwardenTag]
    @Binding var selectedTagIDs: Set<Int>
    @Binding var newTagNames: [String]
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingTags: [LinkwardenTag] {
        var scoredTags: [(tag: LinkwardenTag, score: Int)] = []

        for tag in availableTags {
            if let score = TagFuzzyMatcher.score(query: trimmedQuery, candidate: tag.name) {
                scoredTags.append((tag, score))
            }
        }

        scoredTags.sort { lhs, rhs in
            if lhs.score == rhs.score {
                return lhs.tag.name.localizedCaseInsensitiveCompare(rhs.tag.name) == .orderedAscending
            }
            return lhs.score < rhs.score
        }

        return Array(scoredTags.prefix(8).map(\.tag))
    }

    private var hasMatchingTagName: Bool {
        availableTags.contains { $0.name.compare(trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            || newTagNames.contains { $0.compare(trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    private var canCreateTag: Bool {
        !trimmedQuery.isEmpty && !hasMatchingTagName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tags")
                .font(.headline)

            TextField("Search or add a tag", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit(addQuery)
                .accessibilityLabel("Search or add a tag")

            Text("Press Return to add a new tag, or select an existing tag from the list.")
                .font(.caption)
                .foregroundStyle(.secondary)

            TagCheckboxList(
                tags: matchingTags,
                selectedTagIDs: $selectedTagIDs
            )

            TagTokenStrip(
                availableTags: availableTags,
                selectedTagIDs: $selectedTagIDs,
                newTagNames: $newTagNames
            )

            Text("New tags will be created when you save this link.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .opacity(newTagNames.isEmpty ? 0 : 1)
        }
    }

    private func addQuery() {
        if let exactMatch = availableTags.first(where: {
            $0.name.compare(trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) {
            select(exactMatch)
        } else {
            addNewTag()
        }
    }

    private func select(_ tag: LinkwardenTag) {
        selectedTagIDs.insert(tag.id)
        query = ""
    }

    private func addNewTag() {
        guard canCreateTag else { return }
        newTagNames.append(trimmedQuery)
        query = ""
    }
}

private struct TagTokenStrip: View {
    let availableTags: [LinkwardenTag]
    @Binding var selectedTagIDs: Set<Int>
    @Binding var newTagNames: [String]

    var body: some View {
        ScrollView {
            if selectedTagIDs.isEmpty && newTagNames.isEmpty {
                Text("No tags selected.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(availableTags.filter { selectedTagIDs.contains($0.id) }) { tag in
                        TagToken(title: tag.name) {
                            selectedTagIDs.remove(tag.id)
                        }
                    }

                    ForEach(newTagNames, id: \.self) { name in
                        TagToken(title: "\(name) (new)") {
                            newTagNames.removeAll { $0 == name }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: 76)
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct TagToken: View {
    let title: String
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityLabel("Remove \(title)")
    }
}

private struct TagCheckboxList: View {
    let tags: [LinkwardenTag]
    @Binding var selectedTagIDs: Set<Int>

    var body: some View {
        ScrollView {
            if tags.isEmpty {
                Text("No matching tags.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(tags) { tag in
                        Toggle(tag.name, isOn: selectionBinding(for: tag))
                            .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: 132)
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func selectionBinding(for tag: LinkwardenTag) -> Binding<Bool> {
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

private enum TagFuzzyMatcher {
    static func score(query: String, candidate: String) -> Int? {
        let normalizedQuery = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let normalizedCandidate = candidate.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)

        guard !normalizedQuery.isEmpty else { return 0 }

        var searchStart = normalizedCandidate.startIndex
        var score = 0

        for character in normalizedQuery {
            guard let match = normalizedCandidate[searchStart...].firstIndex(of: character) else {
                return nil
            }

            score += normalizedCandidate.distance(from: searchStart, to: match)
            searchStart = normalizedCandidate.index(after: match)
        }

        return score
    }
}

private struct EditLinkActions: View {
    let isUpdating: Bool
    let cancel: () -> Void
    let save: () -> Void

    var body: some View {
        HStack {
            Spacer()

            Button("Cancel", action: cancel)
                .disabled(isUpdating)

            Button(action: save) {
                Label("Save", systemImage: "checkmark")
            }
            .buttonStyle(.borderedProminent)
            .disabled(isUpdating)
        }
    }
}

private struct AddLinkView: View {
    @Bindable var store: LinkwardenStore
    @State private var selectedCollectionID = -1
    @State private var selectedTagIDs: Set<Int> = []

    private var associatedTags: [LinkwardenTag] {
        store.addDraft.tags
    }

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

                if !associatedTags.isEmpty {
                    Section("Tags") {
                        ScrollView {
                            FlowLayout(spacing: 8) {
                                ForEach(associatedTags) { tag in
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
                    store.addDraft.tags = associatedTags.filter { selectedTagIDs.contains($0.id) }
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

private struct DeadLinkToolView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch store.deadLinkScanStep {
            case .scan:
                DeadLinkScanView(store: store)
            case .review:
                DeadLinkReviewView(store: store)
            case .finished:
                DeadLinkFinishedView(store: store)
            }
        }
        .padding(24)
        .frame(maxWidth: 760, maxHeight: .infinity)
        .interactiveDismissDisabled(store.isScanningDeadLinks || store.isDeletingDeadLinkCopies)
    }
}

private struct DeadLinkScanView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        VStack(spacing: 18) {
            if store.isScanningDeadLinks {
                VStack(alignment: .leading, spacing: 10) {
                    ProgressView(
                        value: Double(store.deadLinkScanProgress),
                        total: Double(max(store.deadLinkScanTotal, 1))
                    )
                    Text("Checked \(store.deadLinkScanProgress) of \(store.deadLinkScanTotal) unique URLs.")
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    "Scan Links",
                    systemImage: "exclamationmark.magnifyingglass",
                    description: Text(store.deadLinkScanError ?? "Check each unique URL for connection failures and HTTP errors. Results should be reviewed before deleting.")
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }

            HStack {
                if store.isScanningDeadLinks {
                    Button("Stop") {
                        store.stopDeadLinkScan()
                    }
                }

                Button {
                    store.startDeadLinkScan()
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isScanningDeadLinks)
                .accessibilityIdentifier("scanDeadLinksButton")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DeadLinkReviewView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        if let group = store.currentDeadLinkGroup {
            VStack(alignment: .leading, spacing: 16) {
                Text("URL to review \(store.currentDeadLinkGroupIndex + 1) of \(store.deadLinkGroups.count)")
                    .foregroundStyle(.secondary)

                DeadLinkURLSection(group: group)

                if let error = store.deadLinkScanError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("deadLinkActionError")
                }

                Text("\(group.links.count) Linkwarden \(group.links.count == 1 ? "link" : "links") use this URL. Deleting removes every copy.")
                    .foregroundStyle(.secondary)

                List(group.links) { link in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(link.displayName)
                        Text("Link ID \(link.id)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxHeight: 190)

                HStack {
                    Button("Skip") {
                        store.skipCurrentDeadLinkGroup()
                    }
                    .disabled(store.isDeletingDeadLinkCopies)

                    Spacer()

                    Button(role: .destructive) {
                        Task { await store.deleteCurrentDeadLinkCopies() }
                    } label: {
                        Label("Delete All Copies", systemImage: "trash")
                    }
                    .disabled(store.isDeletingDeadLinkCopies)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("deleteDeadLinkCopiesButton")
                }
            }
        }
    }
}

private struct DeadLinkURLSection: View {
    let group: DeadLinkGroup

    @ViewBuilder private var resultLabel: some View {
        switch group.result {
        case .http(let code): Label("HTTP \(code)", systemImage: "exclamationmark.triangle")
        case .serverNotFound: Label("Server not found", systemImage: "exclamationmark.triangle")
        case .timeout: Label("Connection timed out", systemImage: "exclamationmark.triangle")
        case .connectionFailed: Label("Connection failed", systemImage: "exclamationmark.triangle")
        case .secureConnectionFailed: Label("Secure connection failed", systemImage: "exclamationmark.triangle")
        case .insecureHTTP: Label("HTTP could not be checked", systemImage: "exclamationmark.triangle")
        case .unsupportedURL: Label("URL could not be checked", systemImage: "exclamationmark.triangle")
        }
    }

    @ViewBuilder private var resultExplanation: some View {
        switch group.result {
        case .http:
            Text("The site may be temporarily unavailable, require sign-in, or block automated checks. Open it in a browser before deleting.")
        case .serverNotFound:
            Text("The domain could not be found. It may have expired, or DNS may be temporarily unavailable.")
        case .timeout, .connectionFailed:
            Text("The site may be down, blocking automated checks, or temporarily unreachable.")
        case .secureConnectionFailed:
            Text("The site's secure connection failed. Its certificate or server configuration may need attention.")
        case .insecureHTTP:
            Text("This address uses or redirects to insecure HTTP, which the app cannot check. Try opening it in a browser or using HTTPS.")
        case .unsupportedURL:
            Text("Only web addresses can be checked.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                resultLabel
                    .foregroundStyle(.red)
                if group.wasCached {
                    Text("Cached")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            resultExplanation
                .foregroundStyle(.secondary)

            if let destination = URL(string: group.url) {
                Link(group.url, destination: destination)
                    .textSelection(.enabled)
            } else {
                Text(group.url)
                    .textSelection(.enabled)
            }

            Text(group.lastTestedAt, format: .dateTime.day().month().year().hour().minute())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct DeadLinkFinishedView: View {
    @Bindable var store: LinkwardenStore

    var body: some View {
        VStack(spacing: 18) {
            if store.isLoading {
                ProgressView("Refreshing the library…")
            }
            if let error = store.deadLinkScanError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("deadLinkActionError")
            }
            ContentUnavailableView(
                store.deadLinkGroups.isEmpty ? "No Problems Found" : "Link Review Finished",
                systemImage: store.deletedDeadLinkCount == 0 ? "checkmark.circle" : "trash",
                description: Text(
                    store.deadLinkGroups.isEmpty
                        ? "No connection failures or HTTP errors were found."
                        : "Deleted \(store.deletedDeadLinkCount) Linkwarden links."
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Button("Close") {
                    store.cancelDeadLinkTool()
                }

                Spacer()

                Button {
                    store.prepareDeadLinkTool()
                } label: {
                    Label("Scan Again", systemImage: "arrow.clockwise")
                }
                .disabled(store.isLoading)
            }
        }
    }
}

#Preview {
    ContentView(
        store: LinkwardenStore(),
        isActivityLogPresented: .constant(true),
        activityLogWidth: .constant(320)
    )
}
