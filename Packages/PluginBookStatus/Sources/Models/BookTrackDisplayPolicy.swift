import Foundation

/// 章节展示净化与进度文案策略（继续收听卡共用同一口径）。
enum BookTrackDisplayPolicy {
    static func chapterDisplayName(fromFileName fileName: String, episodeIndex: Int?) -> String {
        var name = fileName
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let episodeIndex, let prefix = leadingNumberPrefix(of: name),
           representsEpisodeNumber(prefix.number, episodeIndex: episodeIndex) {
            name = String(name.dropFirst(prefix.length))
                .trimmingCharacters(in: CharacterSet(charactersIn: " -_."))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        name = collapseWhitespace(in: name)
        return name
    }

    static func episodeLabel(index: Int, count: Int) -> String {
        String(localized: String.LocalizationValue("Episode \(index) of \(count)"), bundle: .module)
    }

    static func progressFraction(episodeIndex: Int?, episodeCount: Int?) -> Double? {
        guard let episodeIndex, let episodeCount, episodeCount > 1,
              (1...episodeCount).contains(episodeIndex) else {
            return nil
        }
        return min(max(Double(episodeIndex) / Double(episodeCount), 0), 1)
    }

    static func timeLabel(_ time: TimeInterval?) -> String? {
        guard let time, time >= 0, time.isFinite else { return nil }
        let total = Int(time.rounded(.down))
        let seconds = total % 60
        let minutes = (total / 60) % 60
        let hours = total / 3600
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    static func isCJKDominant(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let characters = Array(text)
        let cjkCount = characters.filter(isCJK).count
        return Double(cjkCount) / Double(characters.count) >= 0.5
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x4E00...0x9FFF,
             0x3400...0x4DBF,
             0x3040...0x30FF,
             0xAC00...0xD7AF,
             0x3000...0x303F:
            return true
        default:
            return false
        }
    }

    private static func representsEpisodeNumber(_ number: Int, episodeIndex: Int) -> Bool {
        number == episodeIndex
            || number == episodeIndex - 1
            || (number == 0 && episodeIndex == 1)
    }

    private static func leadingNumberPrefix(of name: String) -> (number: Int, length: Int)? {
        guard let firstSpaceIndex = name.firstIndex(where: { $0 == "_" || $0 == "-" || $0 == "." || $0 == " " }) else {
            return nil
        }

        let digits = name[name.startIndex..<firstSpaceIndex]
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), digits.count <= 4,
              let number = Int(digits) else {
            return nil
        }

        return (number, name.distance(from: name.startIndex, to: firstSpaceIndex))
    }

    private static func collapseWhitespace(in text: String) -> String {
        text.split(
            omittingEmptySubsequences: true,
            whereSeparator: { $0.isWhitespace || $0.isNewline }
        ).joined(separator: " ")
    }
}
