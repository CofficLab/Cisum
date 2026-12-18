import Foundation

public enum BookStatusPluginInfo {
    public static let title = String(localized: "Book Status", bundle: .module)
    public static let description = String(localized: "Show iCloud loading progress and continue listening for audiobooks", bundle: .module)
    public static let iconName = "book.closed"
    public static let emoji = "📖"
    public static let order = 9
}
