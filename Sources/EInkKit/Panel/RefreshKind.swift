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
    /// holds until the next refresh.
    public var frames: [(frame: RefreshFrame, hold: Duration)] {
        switch self {
        case .partial:
            [(.flickerInverse, .milliseconds(60)), (.approach, .milliseconds(60)), (.settled, .zero)]
        case .full:
            [(.solidBlack, .milliseconds(160)), (.solidWhite, .milliseconds(160)), (.settled, .zero)]
        }
    }
}
