public enum StatusLine {
    /// The right-hand side of the status line: "12 / 30 · 37%" or "47 / 312".
    public static func trailing(_ status: StatusInfo) -> String {
        let pages = "\(status.page) / \(status.pageCount)"
        guard let progress = status.bookProgress else { return pages }
        return "\(pages) · \(Int((progress * 100).rounded(.down)))%"
    }
}
