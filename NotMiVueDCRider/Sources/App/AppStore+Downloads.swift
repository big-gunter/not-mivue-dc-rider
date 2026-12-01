import Foundation

/// Download queue management & Files app transfer helpers for `AppStore`.
extension AppStore {
    var activeOrPendingDownloadCount: Int {
        downloadQueue.filter { item in
            switch item.status {
            case .queued, .downloading, .paused, .failed:
                return true
            case .completed:
                return false
            }
        }.count
    }

    var overallDownloadProgress: Double {
        let relevant = downloadQueue.filter {
            if case .completed = $0.status { return false }
            return true
        }
        guard !relevant.isEmpty else { return 0 }
        let sum = relevant.reduce(0.0) { $0 + $1.status.progressFraction }
        return sum / Double(relevant.count)
    }

    var downloadSummaryText: String {
        let total = downloadQueue.count
        let activeIndex = downloadQueue.firstIndex(where: {
            if case .downloading = $0.status { return true }
            return false
        })
        let completedCount = downloadQueue.filter {
            if case .completed = $0.status { return true }
            return false
        }.count
        let percent = Int((overallDownloadProgress * 100).rounded())

        if let activeIndex, case .downloading(_, let bps) = downloadQueue[activeIndex].status {
            let speedMBs = bps / 1_000_000.0
            return String(
                format: "Downloading %d of %d • %d%% (%.1f MB/s)",
                completedCount + 1,
                total,
                percent,
                speedMBs
            )
        }

        let pausedCount = downloadQueue.filter {
            if case .paused = $0.status { return true }
            return false
        }.count
        if pausedCount > 0 {
            return "Paused — Waiting for Camera Wi-Fi (\(pausedCount) pending)"
        }

        let failedCount = downloadQueue.filter {
            if case .failed = $0.status { return true }
            return false
        }.count
        if failedCount > 0 {
            return "\(failedCount) transfer(s) interrupted • Tap to retry"
        }

        return "\(completedCount) of \(total) saved to Files"
    }

    func enqueueDownload(_ item: MediaItem) {
        enqueueDownloads([item])
    }

    func enqueueDownloads(_ items: [MediaItem]) {
        downloadsPaused = false
        for item in items {
            if storageService.existingLocalURL(for: item) != nil {
                continue
            }
            if let existingIndex = downloadQueue.firstIndex(where: { $0.id == item.id }) {
                switch downloadQueue[existingIndex].status {
                case .failed, .paused:
                    downloadQueue[existingIndex].status = .queued
                    startDownloadTask(for: item)
                case .queued, .downloading, .completed:
                    continue
                }
            } else {
                let entry = DownloadItem(id: item.id, mediaItem: item, status: .queued, enqueuedAt: Date())
                downloadQueue.append(entry)
                startDownloadTask(for: item)
            }
        }
    }

    private func startDownloadTask(for item: MediaItem) {
        activeDownloadTasks[item.id]?.cancel()
        let client = activeClient
        let storage = storageService

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let stagedURL = try storage.createStagingFileURL(for: item.id)
                self.updateDownloadStatus(id: item.id, status: .downloading(progress: 0.02, bytesPerSecond: 0))

                try await client.downloadMedia(item, to: stagedURL) { [weak self] progress, bps in
                    Task { @MainActor [weak self] in
                        self?.updateDownloadStatus(
                            id: item.id,
                            status: .downloading(progress: progress, bytesPerSecond: bps)
                        )
                    }
                }

                let finalURL = try storage.commitStagedFile(at: stagedURL, for: item)
                self.updateDownloadStatus(id: item.id, status: .completed(localURL: finalURL))
                self.refreshSavedMedia()
            } catch is CancellationError {
                self.updateDownloadStatus(id: item.id, status: .paused(reason: "Cancelled"))
            } catch {
                let message = self.downloadsPaused ? "Waiting for Camera Wi-Fi" : error.localizedDescription
                self.updateDownloadStatus(
                    id: item.id,
                    status: self.downloadsPaused ? .paused(reason: message) : .failed(message: message)
                )
            }
            self.activeDownloadTasks[item.id] = nil
            self.syncIdleTimer()
        }
        activeDownloadTasks[item.id] = task
        syncIdleTimer()
    }

    private func updateDownloadStatus(id: String, status: DownloadStatus) {
        guard let index = downloadQueue.firstIndex(where: { $0.id == id }) else { return }
        downloadQueue[index].status = status
    }

    func downloadState(for item: MediaItem) -> DownloadStatus? {
        downloadQueue.first(where: { $0.id == item.id })?.status
    }

    func cancelDownload(id: String) {
        activeDownloadTasks[id]?.cancel()
        activeDownloadTasks[id] = nil
        downloadQueue.removeAll { $0.id == id }
        syncIdleTimer()
    }

    func pauseAllDownloads() {
        downloadsPaused = true
        for (id, task) in activeDownloadTasks {
            task.cancel()
            updateDownloadStatus(id: id, status: .paused(reason: "Paused by user"))
        }
        activeDownloadTasks.removeAll()
        syncIdleTimer()
    }

    func retryFailedDownloads() {
        downloadsPaused = false
        let itemsToRetry = downloadQueue.compactMap { entry -> MediaItem? in
            switch entry.status {
            case .failed, .paused:
                return entry.mediaItem
            case .queued, .downloading, .completed:
                return nil
            }
        }
        enqueueDownloads(itemsToRetry)
    }

    func clearCompletedDownloads() {
        downloadQueue.removeAll { entry in
            if case .completed = entry.status { return true }
            return false
        }
    }

    func downloadAndPrepareShare(for item: MediaItem) async -> URL? {
        if let localURL = item.localFileURL ?? storageService.existingLocalURL(for: item) {
            return localURL
        }
        do {
            let stagedURL = try storageService.createStagingFileURL(for: item.id)
            try await activeClient.downloadMedia(item, to: stagedURL) { _, _ in }
            let finalURL = try storageService.commitStagedFile(at: stagedURL, for: item)
            refreshSavedMedia()
            return finalURL
        } catch {
            showToast("Unable to prepare clip for sharing: \(error.localizedDescription)")
            return nil
        }
    }
}
