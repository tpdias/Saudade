import Foundation

/// A folder in the library: songs go in it, and folders go in folders.
struct Folder: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// nil = at the top of the library.
    var parentID: Folder.ID? = nil
    var createdAt = Date()
}
