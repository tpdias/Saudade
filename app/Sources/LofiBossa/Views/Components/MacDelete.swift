import SwiftUI

extension KeyEquivalent {
    /// What the Delete (⌫) key of a Mac really sends to `onKeyPress`; `.delete` is another
    /// character (backspace), so on its own it never matches there.
    static let macDelete = KeyEquivalent("\u{7F}")
}
