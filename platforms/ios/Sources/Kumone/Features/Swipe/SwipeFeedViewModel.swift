#if os(iOS)
import Foundation
import OSLog
import SwiftUI

/// Loads and drives one swipe feed. The view owns the paging UI; this object
/// owns the data and the hand-off to the shared player.
///
/// Data priority per category (see `SwipeCategory`):
///   1. a curated playlist found by keyword (`searchSonglists` + `playlistDetail`);
///   2. for the familiar mode, the local library (favorites + recents);
///   3. aggregate keyword song search as a last resort.
///
/// Playback reuses the shared queue: the feed hands its list to
/// `PlayerService.play(tracks:source:)`, so track-end auto-advance, lock
/// screen controls and lyrics all keep working with no second player. The
/// feed only ever *replaces* the queue when a category opens — the same
/// queue-ownership rule as personal FM.
@MainActor
final class SwipeFeedViewModel: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case empty
        case error(String)
    }

    @Published private(set) var category: SwipeCategory?
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var state: LoadState = .idle
    @Published private(set) var playlistName: String?
    /// Ambient colors extracted from the current track's cover. The feed
    /// background is a gradient of these; `.fallback` is the neutral dark
    /// pair used before the first extraction.
    @Published private(set) var palette: ArtworkColors = .fallback

    private let player = PlayerService.shared
    private let logger = Logger(subsystem: "com.jiajia2222.imusic.ios", category: "SwipeFeed")
    private var loadGeneration = 0
    private var searchPage = 1

    // MARK: - Loading

    /// Opens a category from scratch: clears the old list, loads page 1.
    func open(category: SwipeCategory) async {
        loadGeneration += 1
        let generation = loadGeneration
        self.category = category
        searchPage = 1
        tracks = []
        playlistName = nil
        palette = .fallback
        state = .loading

        let result = await fetchTracks(for: category, page: 1)
        guard generation == loadGeneration, !Task.isCancelled else { return }
        commit(result: result, generation: generation)
    }

    /// "换一批": loads the next page of the same category and replaces the
    /// list. The old list stays visible until the new one arrives, so a
    /// failed refresh never blanks a playing feed.
    func loadNextBatch() async {
        guard let category else { return }
        loadGeneration += 1
        let generation = loadGeneration
        searchPage += 1

        let result = await fetchTracks(for: category, page: searchPage)
        guard generation == loadGeneration, !Task.isCancelled else { return }
        if result.tracks.isEmpty {
            searchPage = max(1, searchPage - 1)
            ToastCenter.shared.show(String(localized: "没有更多歌曲了，换个分类试试"))
            return
        }
        commit(result: result, generation: generation)
    }

    func retry() async {
        guard let category else { return }
        await open(category: category)
    }

    private func commit(result: (playlistName: String?, tracks: [Track]), generation: Int) {
        guard generation == loadGeneration else { return }
        guard !result.tracks.isEmpty else {
            state = .empty
            return
        }
        playlistName = result.playlistName
        tracks = result.tracks
        state = .loaded
        startPlayback()
    }

    // MARK: - Playback

    /// Hands the feed's list to the shared player. Mirrors `startFM`: the
    /// feed owns the queue while it is open, so shuffle and repeat are
    /// switched off — the feed's order is the swipe order.
    private func startPlayback() {
        guard !tracks.isEmpty else { return }
        // `toggleShuffle` is a no-op while FM owns the queue; `play` leaves
        // FM anyway, and FM always runs with shuffle off, so one toggle is
        // enough to guarantee the feed starts at its first song.
        if player.shuffleEnabled { player.toggleShuffle() }
        player.repeatMode = .off
        player.play(tracks: tracks, source: .none)
    }

    /// Plays the track at the swiped-to page from the start.
    func playTrack(at index: Int) {
        guard tracks.indices.contains(index) else { return }
        player.playTrack(tracks[index])
    }

    func index(ofPlaybackKey key: String?) -> Int? {
        guard let key else { return nil }
        return tracks.firstIndex { $0.playbackKey == key }
    }

    // MARK: - Ambient color

    /// Extracts the current cover's palette for the feed background. Called
    /// from `.task(id:)` on the current track, so a fast swipe cancels the
    /// stale extraction instead of flashing the wrong colors.
    func updatePalette(for track: Track) async {
        guard let url = track.album.picUrl?.resizedImageURL(1024),
              let image = await ImageCache.shared.image(for: url),
              !Task.isCancelled else { return }
        let colors = ArtworkPalette.extract(from: image, cacheKey: track.playbackKey)
        guard colors != palette else { return }
        withAnimation(AppAnimation.smooth) { palette = colors }
    }

    // MARK: - Fetching

    private func fetchTracks(for category: SwipeCategory, page: Int) async
        -> (playlistName: String?, tracks: [Track]) {
        switch category.source {
        case .playlist(let keyword):
            let playlist = await fetchPlaylistTracks(keyword: keyword, page: page)
            if !playlist.tracks.isEmpty { return playlist }
        case .localLibrary(let fallbackKeyword):
            if page == 1 {
                let local = localLibraryTracks()
                if local.count >= SwipeCategory.minimumTracks {
                    return (nil, Array(local.prefix(SwipeCategory.maximumTracks)))
                }
            }
            let playlist = await fetchPlaylistTracks(keyword: fallbackKeyword, page: page)
            if !playlist.tracks.isEmpty { return playlist }
        }
        // Last resort: keyword song search.
        let songs = await fetchSongTracks(keywords: category.songKeywords, page: page)
        return (nil, songs)
    }

    /// Searches the aggregate catalogue for a playlist matching the keyword
    /// and returns the first list (of the top three) that has tracks.
    private func fetchPlaylistTracks(keyword: String, page: Int) async
        -> (playlistName: String?, tracks: [Track]) {
        guard let summaries = try? await LXCatalogService.searchSonglists(
            keyword, platform: .aggregate, page: page, limit: 12
        ), !summaries.isEmpty else { return (nil, []) }

        for summary in summaries.prefix(3) {
            guard !Task.isCancelled else { return (nil, []) }
            guard let detail = try? await LXCatalogService.playlistDetail(
                source: summary.source, id: summary.id
            ), !detail.tracks.isEmpty else { continue }
            logger.info("Swipe feed playlist: \(detail.name, privacy: .public)")
            return (detail.name, Array(detail.tracks.prefix(SwipeCategory.maximumTracks)))
        }
        return (nil, [])
    }

    /// Aggregate song search for each keyword in parallel, merged in keyword
    /// order with same-recording duplicates removed by `SearchRecordingGroups`.
    private func fetchSongTracks(keywords: [String], page: Int) async -> [Track] {
        let results = await withTaskGroup(of: (Int, [Track]).self) { group in
            for (offset, keyword) in keywords.enumerated() {
                group.addTask {
                    let tracks = (try? await LXCatalogService.search(
                        keyword, platform: .aggregate, page: page, limit: 30
                    )) ?? []
                    return (offset, tracks)
                }
            }
            var collected: [(Int, [Track])] = []
            for await result in group { collected.append(result) }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }
        var groups = SearchRecordingGroups()
        for list in results { groups.append(list) }
        return Array(groups.tracks.prefix(SwipeCategory.maximumTracks))
    }

    private func localLibraryTracks() -> [Track] {
        let store = LocalPlaylistStore.shared
        var seen = Set<String>()
        var output: [Track] = []
        for track in store.favoriteTracks + store.recentTracks {
            guard seen.insert(track.playbackKey).inserted else { continue }
            output.append(track)
        }
        return output.shuffled()
    }

    // MARK: - Test seam

    /// Merges keyword search results the same way the feed does: same
    /// recordings collapse to their first occurrence, order preserved.
    /// Pure function, so it is `nonisolated` and directly testable.
    nonisolated static func mergedUnique(_ lists: [[Track]], limit: Int) -> [Track] {
        var groups = SearchRecordingGroups()
        for list in lists { groups.append(list) }
        return Array(groups.tracks.prefix(limit))
    }
}
#endif
