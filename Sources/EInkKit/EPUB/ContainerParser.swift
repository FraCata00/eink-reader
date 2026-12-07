import Foundation

enum ContainerParser {
    /// The archive path of the package document (the OPF).
    static func packagePath(_ data: Data) throws -> String {
        guard let root = MarkupElement.parse(data),
              let rootfile = root.descendants("rootfile").first,
              let path = rootfile.attributes["full-path"], !path.isEmpty
        else { throw EPUBError.missingContainer }
        return path
    }
}
