// The Mac and iPhone names for the same font and colour types.
#if canImport(AppKit)
import AppKit

typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
#else
import UIKit

typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
#endif

extension CGColor {
    /// For text attributes; black if the colour can't be converted.
    var platform: PlatformColor {
        let converted: PlatformColor? = PlatformColor(cgColor: self)
        return converted ?? .black
    }
}
