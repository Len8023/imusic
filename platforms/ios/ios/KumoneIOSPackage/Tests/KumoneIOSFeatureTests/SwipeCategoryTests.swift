import Testing
@testable import KumoneCore

/// Swipe feed: category definitions and the keyword-merge seam.
struct SwipeCategoryTests {
    private func track(_ id: Int, _ source: String, title: String = "Test Song", artist: String = "Artist",
                       album: String = "Test Album", duration: Int = 180_000) -> Track {
        Track(id: id, name: title, artists: [ArtistRef(id: 1, name: artist)],
              album: AlbumRef(id: 1, name: album, picUrl: nil), durationMS: duration, source: source)
    }

    @Test func categoryIDsAreUnique() {
        let ids = SwipeCategory.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func everyCategoryHasASourceAndKeywords() {
        for category in SwipeCategory.all {
            switch category.source {
            case .playlist(let keyword):
                #expect(!keyword.isEmpty)
            case .localLibrary(let fallback):
                #expect(!fallback.isEmpty)
            }
            #expect(!category.songKeywords.isEmpty)
            #expect(category.songKeywords.allSatisfy { !$0.isEmpty })
        }
    }

    @Test func requestedCategoriesExist() {
        let titles = SwipeCategory.all.map(\.title)
        for required in ["跑步", "学习", "失眠", "运动", "放松", "专注"] {
            #expect(titles.contains(required))
        }
    }

    @Test func mergedUniqueDedupesSameRecordingsAndPreservesOrder() {
        let first = track(1, "tx")
        // Same recording on another platform: same title/artist, close duration.
        let alternate = track(3, "kw", title: "test song", duration: 182_000)
        let late = track(4, "kg", title: "Late Song")
        let merged = SwipeFeedViewModel.mergedUnique(
            [[first], [alternate, late, first]], limit: 60
        )
        #expect(merged.map(\.playbackKey) == [first, late].map(\.playbackKey))
    }
}
