public enum RefreshKind: Sendable {
    case partial
    case full
}

/// One step of a refresh as the panel shows it.
public enum RefreshFrame: Sendable, Equatable {
    /// Changed pixels swing halfway toward the inverse of their new tone.
    case flickerInverse
    /// Changed pixels move most of the way to their new tone.
    case approach
    /// The new page, with whatever ghost it carries.
    case settled
    case solidBlack
    case solidWhite
}

extension RefreshKind {
    /// The frames of a refresh and how long each stays on screen. The last frame
    /// holds until the next refresh. Totals sit inside the spec's ranges: about
    /// 180 ms for a partial refresh (150–250) and 440 ms for a full one (400–600).
    public var frames: [(frame: RefreshFrame, hold: Duration)] {
        switch self {
        case .partial:
            [(.flickerInverse, .milliseconds(90)), (.approach, .milliseconds(90)), (.settled, .zero)]
        case .full:
            [(.solidBlack, .milliseconds(220)), (.solidWhite, .milliseconds(220)), (.settled, .zero)]
        }
    }
}
