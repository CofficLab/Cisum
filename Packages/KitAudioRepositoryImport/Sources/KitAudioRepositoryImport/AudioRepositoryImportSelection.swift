import Foundation

/// 一批输入里「哪些能导入、哪些被跳过」的判定结果。
///
/// 「不受支持」与「重复」是两种不同的跳过：前者要提示用户格式不被支持，
/// 后者只是同一份文件的别名，静默去重即可。把两者混为一谈（用
/// 「输入数 − 导入数」倒推不受支持数）会让受支持的重复项被误报成格式不支持。
public struct AudioRepositoryImportSelection: Sendable, Equatable {
    /// 实际要导入的文件：受支持，且按文件身份去重。
    public let importableURLs: [URL]

    /// 因不受支持（文件夹 / 非音频扩展名）被跳过的输入数量；重复别名不计入。
    public let skippedUnsupported: Int

    public init(importableURLs: [URL], skippedUnsupported: Int) {
        self.importableURLs = importableURLs
        self.skippedUnsupported = skippedUnsupported
    }
}
