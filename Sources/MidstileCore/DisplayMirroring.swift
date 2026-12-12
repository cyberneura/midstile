/// Decides what toggling "Mirror All Displays to Main" does.
public enum DisplayMirroring {
    public struct Display: Equatable, Sendable {
        public var id: UInt32
        /// The display this one shows a copy of, if any.
        public var mirrorSource: UInt32?

        public init(id: UInt32, mirrorSource: UInt32? = nil) {
            self.id = id
            self.mirrorSource = mirrorSource
        }
    }

    public enum Change: Equatable, Sendable {
        /// Make these displays copies of the main display.
        case mirror([UInt32])
        /// Stop these displays from being copies.
        case unmirror([UInt32])
    }

    public static func isMirroring(_ displays: [Display]) -> Bool {
        displays.contains { $0.mirrorSource != nil }
    }

    /// Any mirroring at all is turned off rather than completed, so one toggle
    /// always leads back to separate displays, also after a display was
    /// connected while mirroring.
    ///
    /// - Returns: nil when there is only one display.
    public static func toggle(_ displays: [Display], main: UInt32) -> Change? {
        if isMirroring(displays) {
            return .unmirror(displays.filter { $0.mirrorSource != nil }.map(\.id))
        }
        let others = displays.map(\.id).filter { $0 != main }
        return others.isEmpty ? nil : .mirror(others)
    }
}
