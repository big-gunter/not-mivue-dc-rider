import SwiftUI

/// Media Library separating `On Camera` SD clips from offline-ready `Saved in Files` media.
struct LibraryView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var selectedFilter: MediaFilter = .all
    @State private var sortOrder: MediaSortOrder = .newestFirst
    @State private var isGridLayout = true
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var activePlaybackItem: MediaItem?
    @State private var isQueueSheetPresented = false
    @State private var showDeleteConfirm = false
    @State private var preparedShareItem: ShareableURLItem?

    private var displayedItems: [MediaItem] {
        let base = store.libraryScope == .onCamera ? store.onCameraMedia : store.savedInFilesMedia
        let filtered = base.filter { selectedFilter.matches($0) }
        switch sortOrder {
        case .newestFirst:
            return filtered.sorted { $0.createdAt > $1.createdAt }
        case .oldestFirst:
            return filtered.sorted { $0.createdAt < $1.createdAt }
        }
    }

    private var gridColumns: [GridItem] {
        if horizontalSizeClass == .regular {
            return [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: RiderSpacing.md)]
        }
        return [
            GridItem(.flexible(), spacing: RiderSpacing.sm),
            GridItem(.flexible(), spacing: RiderSpacing.sm)
        ]
    }

    var body: some View {
        @Bindable var bindableStore = store

        NavigationStack {
            VStack(spacing: 0) {
                scopeAndFilterHeader

                Group {
                    if store.libraryScope == .onCamera && !store.connectionState.isConnectedOrWarning {
                        disconnectedCameraPrompt
                    } else if displayedItems.isEmpty {
                        emptyStateView
                    } else {
                        mediaCollectionView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(RiderColor.bgPrimary)
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ConnectionStatusPill(
                        state: store.connectionState,
                        onTap: { store.isConnectionPopoverPresented = true }
                    )
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        isGridLayout.toggle()
                    } label: {
                        Image(systemName: isGridLayout ? "list.bullet" : "square.grid.2x2")
                    }
                    .accessibilityLabel(isGridLayout ? "Switch to list view" : "Switch to grid view")

                    Menu {
                        ForEach(MediaSortOrder.allCases) { order in
                            Button {
                                sortOrder = order
                            } label: {
                                if sortOrder == order {
                                    Label(order.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(order.rawValue)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort media")

                    Button(isSelecting ? "Done" : "Select") {
                        isSelecting.toggle()
                        if !isSelecting { selectedIDs.removeAll() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    if isSelecting && !selectedIDs.isEmpty {
                        multiSelectBatchBar
                    } else if !store.downloadQueue.isEmpty {
                        DownloadQueueBannerBar(
                            summaryText: store.downloadSummaryText,
                            progress: store.overallDownloadProgress,
                            onExpand: { isQueueSheetPresented = true }
                        )
                    }
                }
            }
            .sheet(item: $activePlaybackItem) { item in
                MediaPlaybackSheet(item: item)
                    .applyRiderTheme(store.selectedTheme)
            }
            .sheet(isPresented: $isQueueSheetPresented) {
                DownloadQueueSheet()
                    .applyRiderTheme(store.selectedTheme)
            }
            .sheet(item: $preparedShareItem) { shareItem in
                ShareSheetActivityView(activityItems: [shareItem.url])
            }
            .confirmationDialog(
                "Delete \(selectedIDs.count) Saved Item(s)?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete from Files", role: .destructive) {
                    let targets = displayedItems.filter { selectedIDs.contains($0.id) }
                    store.deleteSavedMedia(targets)
                    selectedIDs.removeAll()
                    isSelecting = false
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes the selected local copies from the Files app.")
            }
        }
    }

    private var scopeAndFilterHeader: some View {
        @Bindable var bindableStore = store

        return VStack(spacing: RiderSpacing.sm) {
            Picker("Source", selection: $bindableStore.libraryScope) {
                ForEach(MediaLibraryScope.allCases) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, RiderSpacing.md)
            .onChange(of: store.libraryScope) { _, _ in
                selectedIDs.removeAll()
                isSelecting = false
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RiderSpacing.xs) {
                    ForEach(MediaFilter.allCases) { filter in
                        let active = selectedFilter == filter
                        Button {
                            selectedFilter = filter
                        } label: {
                            Text(filter.rawValue)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(active ? RiderColor.onAccent : RiderColor.textPrimary)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(
                                    active ? RiderColor.accentPrimary : RiderColor.surfaceCard,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        active ? Color.clear : RiderColor.surfaceStroke,
                                        lineWidth: 1
                                    )
                                )
                                .frame(minHeight: RiderSpacing.minTap)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(.horizontal, RiderSpacing.md)
            }
        }
        .padding(.vertical, RiderSpacing.xs)
        .background(RiderColor.bgPrimary)
    }

    private var mediaCollectionView: some View {
        ScrollView {
            if isGridLayout {
                LazyVGrid(columns: gridColumns, spacing: RiderSpacing.md) {
                    ForEach(displayedItems) { item in
                        MediaGridCard(
                            item: item,
                            downloadStatus: store.downloadState(for: item),
                            isSelecting: isSelecting,
                            isSelected: selectedIDs.contains(item.id),
                            onTap: { handleItemTap(item) },
                            onDownload: { store.enqueueDownload(item) },
                            onCancelDownload: { store.cancelDownload(id: item.id) },
                            onOpenInFiles: { store.openDocumentsInFilesApp() },
                            onPrepareShare: { prepareShare(for: item) }
                        )
                    }
                }
                .padding(RiderSpacing.md)
            } else {
                LazyVStack(spacing: RiderSpacing.sm) {
                    ForEach(displayedItems) { item in
                        MediaRowCard(
                            item: item,
                            downloadStatus: store.downloadState(for: item),
                            isSelecting: isSelecting,
                            isSelected: selectedIDs.contains(item.id),
                            onTap: { handleItemTap(item) },
                            onDownload: { store.enqueueDownload(item) },
                            onCancelDownload: { store.cancelDownload(id: item.id) },
                            onOpenInFiles: { store.openDocumentsInFilesApp() },
                            onPrepareShare: { prepareShare(for: item) }
                        )
                    }
                }
                .padding(RiderSpacing.md)
            }
        }
        .refreshable {
            if store.libraryScope == .onCamera {
                await store.loadConnectedCameraData()
            } else {
                store.refreshSavedMedia()
            }
        }
    }

    private var disconnectedCameraPrompt: some View {
        VStack(spacing: RiderSpacing.md) {
            Spacer()
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 42))
                .foregroundStyle(RiderColor.statusError)
            Text("Camera Not Connected")
                .font(.title3.bold())
                .foregroundStyle(RiderColor.textPrimary)
            Text(
                "Connect to your MiVue_{UID} Wi-Fi network to browse clips on the microSD card, or switch to Saved in Files."
            )
            .font(.subheadline)
                .foregroundStyle(RiderColor.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            VStack(spacing: RiderSpacing.sm) {
                Button {
                    store.isGuidedConnectPresented = true
                } label: {
                    Label("Connect to Camera", systemImage: "wifi")
                        .font(.headline)
                        .foregroundStyle(RiderColor.onAccent)
                        .frame(maxWidth: 280, minHeight: RiderSpacing.roadsideTap)
                        .background(RiderColor.accentPrimary, in: RoundedRectangle(cornerRadius: RiderRadius.card))
                }
                .buttonStyle(.plain)

                Button {
                    store.libraryScope = .savedInFiles
                } label: {
                    Label("View Saved in Files", systemImage: "folder.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 280, minHeight: RiderSpacing.minTap)
                }
                .buttonStyle(.bordered)
            }
            Spacer()
        }
        .padding(RiderSpacing.lg)
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                store.libraryScope == .onCamera ? "No Camera Clips Found" : "No Clips Saved in Files",
                systemImage: "film.stack"
            )
        } description: {
            Text(
                store.libraryScope == .onCamera
                    ? "No matching footage was reported by the camera for this filter."
                    : "Download clips from your camera to access them offline here and in the Apple Files app."
            )
        } actions: {
            if store.libraryScope == .savedInFiles {
                Button("Open Files App Folder") {
                    store.openDocumentsInFilesApp()
                }
            }
        }
    }

    private var multiSelectBatchBar: some View {
        HStack(spacing: RiderSpacing.sm) {
            Text("\(selectedIDs.count) selected")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RiderColor.textPrimary)

            Spacer()

            if store.libraryScope == .onCamera {
                Button {
                    let chosen = displayedItems.filter { selectedIDs.contains($0.id) }
                    store.enqueueDownloads(chosen)
                    isSelecting = false
                    selectedIDs.removeAll()
                } label: {
                    Label("Download", systemImage: "arrow.down.circle.fill")
                        .frame(minHeight: RiderSpacing.minTap)
                }
                .buttonStyle(.borderedProminent)
            } else {
                let selectedURLs = displayedItems
                    .filter { selectedIDs.contains($0.id) }
                    .compactMap(\.localFileURL)
                if !selectedURLs.isEmpty {
                    ShareLink(items: selectedURLs) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(minHeight: RiderSpacing.minTap)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Delete", systemImage: "trash.fill")
                        .frame(minHeight: RiderSpacing.minTap)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(RiderSpacing.md)
        .background(RiderColor.surfaceElevated)
        .overlay(alignment: .top) {
            Rectangle().fill(RiderColor.surfaceStroke).frame(height: 1)
        }
    }

    private func handleItemTap(_ item: MediaItem) {
        if isSelecting {
            if selectedIDs.contains(item.id) {
                selectedIDs.remove(item.id)
            } else {
                selectedIDs.insert(item.id)
            }
        } else {
            activePlaybackItem = item
        }
    }

    private func prepareShare(for item: MediaItem) {
        Task {
            store.showToast("Saving clip to Files before sharing…")
            if let url = await store.downloadAndPrepareShare(for: item) {
                preparedShareItem = ShareableURLItem(url: url)
            }
        }
    }
}

private struct ShareableURLItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ShareSheetActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#Preview {
    LibraryView()
        .environment(AppStore())
}
