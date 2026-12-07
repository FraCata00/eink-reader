import EInkKit

/// Interface drawn into the page itself, so it goes through the panel like
/// everything else on an e-reader.
public enum OverlayContent: Sendable, Hashable {
    case controls(title: String)
    case contents(entries: [FlatTOCEntry], page: Int, selected: Int?, current: Int?)
    case message(title: String, detail: String)
}
