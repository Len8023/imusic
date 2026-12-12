#if os(iOS)
import SwiftUI

// MARK: - Category picker

/// "选择想听的音乐": two groups of dark gradient cards, base modes then
/// scenes. Tapping a card opens the full-screen swipe feed for that category.
///
/// The cards follow the reference design (dark gradient + icon + title +
/// subtitle) but stay inside the project's design language: system font
/// hierarchy, `Theme.Radius.large`, and the accent color only for selection.
struct SwipeCategoryPickerView: View {
    @State private var selectedCategory: SwipeCategory?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                pickerSection(title: "基础模式", categories: SwipeCategory.baseModes,
                              columns: 3, cardHeight: 132)
                pickerSection(title: "场景模式", categories: SwipeCategory.scenes,
                              columns: 2, cardHeight: 148)
                PlayerClearanceSpacer()
            }
            .padding(.top, 6)
        }
        .navigationTitle("选择想听的音乐")
        .fullScreenCover(item: $selectedCategory) { category in
            SwipeFeedView(category: category)
        }
    }

    private func pickerSection(title: String, categories: [SwipeCategory],
                               columns: Int, cardHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Layout.contentInset)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns),
                spacing: 12
            ) {
                ForEach(categories) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        SwipeCategoryCard(category: category, height: cardHeight)
                    }
                    .buttonStyle(.interactiveCard)
                    .accessibilityLabel("开始刷\(category.title)")
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }
}

/// Dark gradient card with a glass icon chip, a calligraphy title and a
/// quiet subtitle. The fixed dark neutrals follow the FM station card's
/// gradient fallback, so the card reads dark in either appearance.
private struct SwipeCategoryCard: View {
    let category: SwipeCategory
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [Color(red: 0.24, green: 0.24, blue: 0.28),
                         Color(red: 0.11, green: 0.11, blue: 0.14)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: category.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(.white.opacity(0.16), in: Circle())
                Spacer(minLength: 12)
                Text(category.title)
                    .font(AppFont.xingKai(size: 22))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(category.subtitle)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            Image(systemName: "play.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(.white.opacity(0.18), in: Circle())
                .padding(12)
        }
        .frame(maxWidth: .infinity, minHeight: height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        )
    }
}

// MARK: - Swipe feed

/// Full-screen vertical feed: one song per page, cover art as the whole
/// page, swipe up/down to change songs, auto-advance on track end.
///
/// The feed owns no player of its own. It hands its list to the shared
/// `PlayerService` queue and follows `currentTrack`: a swipe calls
/// `playTrack`, a track end advances the queue and the scroll follows.
/// The mini player and tab bar are covered by the full-screen presentation
/// while the feed is open; closing it leaves playback running.
struct SwipeFeedView: View {
    let category: SwipeCategory
    @StateObject private var viewModel = SwipeFeedViewModel()
    @EnvironmentObject private var player: PlayerService
    @Environment(\.dismiss) private var dismiss

    @State private var currentPageIndex: Int? = 0
    @State private var isRefreshing = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                feedBackground
                feedContent(geo: geo)
                topBar(geo: geo)
            }
        }
        .task {
            await viewModel.open(category: category)
        }
        .task(id: player.currentTrack?.playbackKey) {
            if let track = player.currentTrack {
                await viewModel.updatePalette(for: track)
            }
        }
        .onChange(of: player.currentTrack?.playbackKey) { key in
            guard let index = viewModel.index(ofPlaybackKey: key),
                  index != currentPageIndex else { return }
            withAnimation(AppAnimation.standard) { currentPageIndex = index }
        }
        .onChange(of: currentPageIndex) { index in
            guard let index,
                  viewModel.tracks.indices.contains(index) else { return }
            let track = viewModel.tracks[index]
            guard track.playbackKey != player.currentTrack?.playbackKey else { return }
            viewModel.playTrack(at: index)
        }
    }

    /// Ambient background: the current cover's palette, crossfading between
    /// tracks. The neutral fallback pair shows before the first extraction.
    private var feedBackground: some View {
        LinearGradient(
            colors: [viewModel.palette.primary, viewModel.palette.secondary],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func feedContent(geo: GeometryProxy) -> some View {
        switch viewModel.state {
        case .loading where viewModel.tracks.isEmpty:
            SwipeFeedLoadingView()
        case .empty:
            SwipeFeedMessageView(
                icon: "music.note",
                title: "这里暂时没有歌",
                message: "这个分类下没有找到可播放的歌曲，换个分类试试。"
            ) {
                Task { await viewModel.retry() }
            }
        case .error(let message):
            SwipeFeedMessageView(
                icon: "wifi.exclamationmark",
                title: "出了点问题",
                message: message
            ) {
                Task { await viewModel.retry() }
            }
        default:
            feedPages(geo: geo)
        }
    }

    private func feedPages(geo: GeometryProxy) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(Array(viewModel.tracks.enumerated()), id: \.offset) { index, track in
                    SwipeFeedCard(
                        track: track,
                        playlistName: viewModel.playlistName,
                        bottomInset: geo.safeAreaInsets.bottom + 24,
                        lyricsCursor: player.lyricsCursor,
                        clock: player.clock
                    )
                    .id(index)
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                endCard
                    .id(viewModel.tracks.count)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentPageIndex)
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
    }

    /// Close button, category chips and a refresh action. The chips are the
    /// feed's category switcher; the selected one is accent-filled.
    private func topBar(geo: GeometryProxy) -> some View {
        VStack {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .compatGlass(interactive: true, in: Circle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("关闭刷歌")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SwipeCategory.all) { item in
                            Button {
                                switchCategory(item)
                            } label: {
                                Text(item.title)
                            }
                            .buttonStyle(SwipeFeedChipStyle(
                                isSelected: viewModel.category?.id == item.id
                            ))
                        }
                    }
                }

                Button {
                    Task { await refresh() }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .compatGlass(interactive: true, in: Circle())
                }
                .buttonStyle(.pressable)
                .disabled(isRefreshing || viewModel.state == .loading)
                .accessibilityLabel("换一批")
            }
            .padding(.horizontal, 16)
            .padding(.top, geo.safeAreaInsets.top + 8)
            Spacer()
        }
        .ignoresSafeArea(edges: .top)
    }

    private var endCard: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("已经到底啦")
                .font(AppFont.xingKai(size: 30))
                .foregroundStyle(.white)
            Text("这一分类的歌都听完啦，换一批或者换个分类继续刷。")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button {
                Task { await refresh() }
            } label: {
                Label("换一批", systemImage: "arrow.triangle.2.circlepath")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(isRefreshing)
            .padding(.top, 6)
            if isRefreshing {
                ProgressView()
                    .tint(.white)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func switchCategory(_ category: SwipeCategory) {
        guard category.id != viewModel.category?.id else { return }
        currentPageIndex = 0
        Task { await viewModel.open(category: category) }
    }

    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        await viewModel.loadNextBatch()
        withAnimation(AppAnimation.standard) { currentPageIndex = 0 }
    }
}

/// Chips for the always-dark feed header. The shared `.chip` style uses
/// adaptive `.primary` text, which turns near-black over cover art in light
/// mode, so the feed pins white text on glass here instead.
private struct SwipeFeedChipStyle: ButtonStyle {
    var isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typography.chip.weight(isSelected ? .semibold : .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(
                    isSelected
                        ? AnyShapeStyle(Theme.accent)
                        : AnyShapeStyle(Color.white.opacity(0.16))
                )
            )
            .foregroundStyle(.white)
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(AppAnimation.spring, value: configuration.isPressed)
    }
}

/// Loading state: the palette gradient behind a glass note, a calligraphy
/// caption and skeleton title lines where the song info will land. Never a
/// blank page.
private struct SwipeFeedLoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "music.note")
                .font(.system(size: 40, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 96, height: 96)
                .compatGlass(in: Circle())
            Text("正在为你找歌…")
                .font(AppFont.xingKai(size: 26))
                .foregroundStyle(.white)
            ProgressView()
                .tint(.white)
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                SkeletonView(cornerRadius: 4)
                    .frame(width: 200, height: 26)
                SkeletonView(cornerRadius: 4)
                    .frame(width: 140, height: 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Empty/error state: glass icon, calligraphy title, quiet message, retry.
private struct SwipeFeedMessageView: View {
    let icon: String
    let title: String
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 96, height: 96)
                .compatGlass(in: Circle())
            Text(title)
                .font(AppFont.xingKai(size: 28))
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button("重试") { onRetry() }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .padding(.top, 6)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - One feed page

/// One full-screen page: cover art as the whole page, scrims for legibility,
/// and the track's own info + controls at the bottom.
///
/// The info lives in the card (not in a shared overlay) so the text always
/// matches the cover sliding under the finger. The controls read the shared
/// player: play/pause, like, next. The progress bar and the live lyric line
/// only render for the currently playing page, so off-screen pages never
/// subscribe to the playback clock.
private struct SwipeFeedCard: View {
    let track: Track
    let playlistName: String?
    let bottomInset: CGFloat
    @ObservedObject var lyricsCursor: LyricsCursor
    @ObservedObject var clock: PlaybackClock

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var localLibrary = LocalPlaylistStore.shared

    private var isCurrent: Bool {
        player.currentTrack?.playbackKey == track.playbackKey
    }

    private var progressFraction: CGFloat {
        guard player.duration > 0 else { return 0 }
        return CGFloat(min(max(clock.progress / player.duration, 0), 1))
    }

    private var currentLyricLine: String? {
        guard isCurrent, let lyrics = player.lyrics,
              let index = lyricsCursor.activeIndex,
              lyrics.lines.indices.contains(index) else { return nil }
        let text = lyrics.lines[index].text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    var body: some View {
        ZStack {
            coverImage
            topScrim
            bottomScrim
            bottomContent
        }
    }

    @ViewBuilder
    private var coverImage: some View {
        if let url = track.album.picUrl?.resizedImageURL(1024) {
            CachedAsyncImage(url: url)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.24, green: 0.24, blue: 0.28),
                             Color(red: 0.11, green: 0.11, blue: 0.14)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                Image(systemName: "music.note")
                    .font(.system(size: 72, weight: .light))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    /// Top scrim keeps the close button and chips legible over bright art.
    private var topScrim: some View {
        LinearGradient(
            stops: [.init(color: .black.opacity(0.28), location: 0),
                    .init(color: .clear, location: 0.28)],
            startPoint: .top, endPoint: .bottom
        )
    }

    /// Bottom scrim keeps the title/artist/lyric legible. Stops match the
    /// feature card overlay in HomeView.
    private var bottomScrim: some View {
        LinearGradient(
            stops: [.init(color: .clear, location: 0.42),
                    .init(color: .black.opacity(0.62), location: 1)],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var bottomContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer()
            if let playlistName {
                Text("来自歌单 · \(playlistName)")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
            }
            Text(track.name)
                .font(AppFont.xingKai(size: 34))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(track.artistNames)
                .font(.title3)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
            if let lyric = currentLyricLine {
                Text(lyric)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            if isCurrent, let failure = player.playbackFailure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(2)
            }
            if isCurrent {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.3))
                        Capsule().fill(.white)
                            .frame(width: geo.size.width * progressFraction)
                    }
                }
                .frame(height: 3)
                .padding(.top, 4)
            }
            controls
        }
        .padding(.horizontal, 20)
        .padding(.bottom, bottomInset)
    }

    private var controls: some View {
        HStack(spacing: 32) {
            Spacer()
            likeButton
            playPauseButton
            nextButton
            Spacer()
        }
        .padding(.top, 6)
    }

    private var likeButton: some View {
        let liked = localLibrary.isFavorite(track)
        return Button {
            localLibrary.toggleFavorite(track)
        } label: {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(liked ? Theme.accent : .white)
                .frame(width: 52, height: 52)
                .compatGlass(interactive: true, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(liked ? "取消喜欢" : "喜欢")
    }

    private var playPauseButton: some View {
        Button {
            player.togglePlayPause()
        } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 72, height: 72)
                .compatGlass(interactive: true, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
    }

    private var nextButton: some View {
        Button {
            player.next()
        } label: {
            Image(systemName: "forward.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .compatGlass(interactive: true, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("下一首")
    }
}
#endif
