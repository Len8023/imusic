#if os(iOS)
import Foundation

/// One swipe-feed category: a mode the user picks before swiping through songs.
///
/// The reference picker (see the "选择想听的音乐" design) has two groups:
/// base modes that change *how* songs are picked, and scene modes that
/// change *what* is picked. Both groups share one loading path in
/// `SwipeFeedViewModel`, so a card here only declares where its songs come
/// from — it never fetches anything itself.
struct SwipeCategory: Identifiable, Hashable, Sendable {
    /// Where the feed's tracks come from, in priority order.
    enum Source: Hashable, Sendable {
        /// Primary route: search the aggregate catalogue for a playlist
        /// matching the keyword, then play that playlist's tracks. A playlist
        /// is a human-curated set, so it fits a mood better than raw keyword
        /// song matches.
        case playlist(keyword: String)
        /// The user's own library: favorites + recents, shuffled. Falls back
        /// to the given playlist keyword when the library is too small.
        case localLibrary(fallbackPlaylistKeyword: String)
    }

    let id: String
    let title: String
    let subtitle: String
    /// SF Symbol name. Only long-standing symbols are used here so the
    /// picker never shows a blank glyph on the deployment target.
    let icon: String
    let source: Source
    /// Keywords for the last-resort aggregate song search, tried in order
    /// until the feed has enough tracks. Chosen for search hit rate, not
    /// literal semantics: catalogue search only matches titles/artists, so a
    /// scene word that rarely appears in titles ("学习") is replaced by
    /// musical ones ("轻音乐", "纯音乐").
    let songKeywords: [String]

    /// Minimum tracks that make a feed worth opening.
    static let minimumTracks = 8
    /// Cap on tracks held per feed. The player persists the queue, so the
    /// feed never loads an unbounded list.
    static let maximumTracks = 60
}

extension SwipeCategory {
    /// Base modes: how songs are picked.
    static let baseModes: [SwipeCategory] = [
        SwipeCategory(
            id: "default",
            title: "默认模式",
            subtitle: "热门歌单，随便听听",
            icon: "play.fill",
            source: .playlist(keyword: "热门"),
            songKeywords: ["热门", "流行"]
        ),
        SwipeCategory(
            id: "fresh",
            title: "新鲜模式",
            subtitle: "最新上架的歌单",
            icon: "sparkles",
            source: .playlist(keyword: "最新"),
            songKeywords: ["最新", "新歌"]
        ),
        SwipeCategory(
            id: "familiar",
            title: "熟悉模式",
            subtitle: "收藏和最近常听的歌",
            icon: "heart.fill",
            source: .localLibrary(fallbackPlaylistKeyword: "经典"),
            songKeywords: ["经典", "怀旧"]
        ),
    ]

    /// Scene modes: what is picked.
    static let scenes: [SwipeCategory] = [
        SwipeCategory(
            id: "run",
            title: "跑步",
            subtitle: "跑起来，更有劲",
            icon: "figure.run",
            source: .playlist(keyword: "跑步"),
            songKeywords: ["跑步", "动感", "运动"]
        ),
        SwipeCategory(
            id: "study",
            title: "学习",
            subtitle: "安静下来，好好学习",
            icon: "book.fill",
            source: .playlist(keyword: "学习"),
            songKeywords: ["轻音乐", "纯音乐", "钢琴"]
        ),
        SwipeCategory(
            id: "sleep",
            title: "失眠",
            subtitle: "放轻松，慢慢入睡",
            icon: "moon.zzz.fill",
            source: .playlist(keyword: "助眠"),
            songKeywords: ["助眠", "轻音乐", "摇篮曲"]
        ),
        SwipeCategory(
            id: "workout",
            title: "运动",
            subtitle: "挥汗的时候听这个",
            icon: "bolt.fill",
            source: .playlist(keyword: "运动健身"),
            songKeywords: ["运动", "健身", "动感"]
        ),
        SwipeCategory(
            id: "relax",
            title: "放松",
            subtitle: "深呼吸，解解压",
            icon: "leaf.fill",
            source: .playlist(keyword: "解压"),
            songKeywords: ["轻音乐", "治愈", "舒缓"]
        ),
        SwipeCategory(
            id: "focus",
            title: "专注",
            subtitle: "只做一件事",
            icon: "target",
            source: .playlist(keyword: "专注"),
            songKeywords: ["纯音乐", "钢琴", "轻音乐"]
        ),
    ]

    static let all: [SwipeCategory] = baseModes + scenes
}
#endif
