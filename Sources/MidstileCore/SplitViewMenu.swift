import Foundation

/// Which side of a macOS Split View (or native tile) a window goes to.
public enum SplitSide: Sendable, CaseIterable {
    case left
    case right
}

/// Finds the menu item that asks macOS itself to tile the frontmost window.
///
/// There is no public API for Split View, but every app built on AppKit gets
/// the system's tiling items in its Window menu, and Accessibility can press
/// them. Their titles changed between releases, so this matches a list of
/// candidate title paths, best first:
///
/// - macOS 15 and later: Window ▸ Full Screen Tile ▸ Left of Screen (Split View)
/// - macOS 13–14: Window ▸ Tile Window to Left of Screen (Split View)
/// - macOS 15 and later: Window ▸ Move & Resize ▸ Left (tiling without
///   entering full screen; used when the Split View item is missing)
///
/// Titles are English only. With another system language nothing matches and
/// the caller falls back to a plain half.
public enum SplitViewMenu {
    /// Candidate paths, best first. A candidate matches a menu item when it is
    /// the tail of that item's title path, so ["Left of Screen"] under
    /// "Full Screen Tile" is told apart from an unrelated "Left" elsewhere.
    public static func candidates(for side: SplitSide) -> [[String]] {
        switch side {
        case .left:
            return [
                ["Full Screen Tile", "Left of Screen"],
                ["Tile Window to Left of Screen"],
                ["Move & Resize", "Left"]
            ]
        case .right:
            return [
                ["Full Screen Tile", "Right of Screen"],
                ["Tile Window to Right of Screen"],
                ["Move & Resize", "Right"]
            ]
        }
    }

    /// Titles compared case-insensitively, with an ellipsis, surrounding
    /// whitespace and repeated spaces ignored.
    public static func normalize(_ title: String) -> String {
        var text = title.replacingOccurrences(of: "\u{2026}", with: "")
        text = text.replacingOccurrences(of: "...", with: "")
        let words = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" })
        return words.joined(separator: " ").lowercased()
    }

    /// The index in `paths` (each the titles from the top-level menu down to a
    /// leaf item) of the item to press, or nil when none of the candidates is
    /// present. A better candidate wins over an earlier path.
    public static func bestMatch(among paths: [[String]], side: SplitSide) -> Int? {
        let normalizedPaths = paths.map { $0.map(normalize) }
        for candidate in candidates(for: side) {
            let wanted = candidate.map(normalize)
            for (index, path) in normalizedPaths.enumerated() where path.count >= wanted.count {
                if Array(path.suffix(wanted.count)) == wanted {
                    return index
                }
            }
        }
        return nil
    }
}
