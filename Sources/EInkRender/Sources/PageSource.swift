import CoreGraphics
import EInkKit

/// A book as a sequence of page images under the current layout.
@MainActor
public protocol PageSource: AnyObject {
    var title: String { get }
    var tableOfContents: [FlatTOCEntry] { get }
    /// Re-lays out the book; locations from before the call are no longer valid.
    func layout(geometry: PageGeometry, typography: Typography) async throws
    /// The page's content, sized to the geometry's content rectangle.
    func content(at location: PageLocation) async throws -> CGImage
    func location(after location: PageLocation) async throws -> PageLocation?
    func location(before location: PageLocation) async throws -> PageLocation?
    func location(for position: ReadingPosition) async throws -> PageLocation
    func position(for location: PageLocation) async throws -> ReadingPosition
    func location(for target: TOCTarget) async throws -> PageLocation
    func status(for location: PageLocation) -> StatusInfo
}
