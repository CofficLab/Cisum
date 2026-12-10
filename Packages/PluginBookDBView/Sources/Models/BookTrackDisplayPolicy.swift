import Foundation

/// 章节展示净化与网格信息文案策略。
///
/// 数据库里存的章节是文件 URL，文件名常带集数前缀、下划线与扩展名
/// （如 `152_三体1_惊鲲初现[204年] 睚与百尔地球春运.mp3`）。UI 不直接
/// 展示原始文件名，统一经由此处净化。
enum BookTrackDisplayPolicy {
    /// 把章节文件名净化为可展示文本。
    ///
    /// - 替换下划线为空格、折叠连续空白并去除首尾空白；
    /// - 当文件名开头的集数编号与真实集数对应（集数本身或 0 基编号、
    ///   `000` 表示第 1 集）时剥掉该前缀，避免「第 152 集 · 152_xxx」的重复；
    /// - 与集数无关的前导数字（如 `2001 太空漫游`）一律保留。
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

    /// 网格书块副文案：在听且集数已知时展示「第 X / N 集」，否则「共 N 集」。
    /// 单集书与空书不展示计数。
    static func tileSubtitle(
        episodeIndex: Int?,
        episodeCount: Int?,
        fallbackCount: Int,
        hasPlaybackState: Bool
    ) -> String? {
        if hasPlaybackState,
           let episodeIndex,
           let episodeCount,
           episodeCount > 1,
           (1...episodeCount).contains(episodeIndex) {
            return episodeLabel(index: episodeIndex, count: episodeCount)
        }
        guard fallbackCount > 1 else { return nil }
        return String(localized: String.LocalizationValue("Total \(fallbackCount)"), bundle: .module)
    }

    /// 「第 X / N 集」。
    static func episodeLabel(index: Int, count: Int) -> String {
        String(localized: String.LocalizationValue("Episode \(index) of \(count)"), bundle: .module)
    }

    /// 在听进度占比：第 X 集 / 共 N 集 → X / N。集数未知或单集书返回 `nil`。
    static func progressFraction(episodeIndex: Int?, episodeCount: Int?) -> Double? {
        guard let episodeIndex, let episodeCount, episodeCount > 1,
              (1...episodeCount).contains(episodeIndex) else {
            return nil
        }
        return min(max(Double(episodeIndex) / Double(episodeCount), 0), 1)
    }

    /// 播放位置标签：`mm:ss` 或 `h:mm:ss`；无进度或负值返回 `nil`。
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

    /// 标题是否以 CJK 字符为主：决定生成式封面是否展示竖排书脊题名。
    static func isCJKDominant(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let characters = Array(text)
        let cjkCount = characters.filter(isCJK).count
        return Double(cjkCount) / Double(characters.count) >= 0.5
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x4E00...0x9FFF,      // CJK 统一表意文字
             0x3400...0x4DBF,      // CJK 扩展 A
             0x3040...0x30FF,      // 平假名 / 片假名
             0xAC00...0xD7AF,      // 谚文
             0x3000...0x303F:      // CJK 符号与标点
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

    /// 解析文件名开头的编号前缀（数字 + 紧随的分隔符）。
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
