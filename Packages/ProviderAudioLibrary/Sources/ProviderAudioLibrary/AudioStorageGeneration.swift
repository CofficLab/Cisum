import Foundation

/// 存储根世代令牌。
///
/// 存储位置每变化一次，世代就推进一次。任何跨越异步挂起的写入 / 发布路径，
/// 都必须在动手之前确认自己捕获的世代仍然有效——否则上一任存储根的扫描
/// 快照、导入结果会落到新根上：新库的索引被旧快照覆盖、用户的文件被拷进
/// 新目录、新库的扫描状态被旧库的「空」结论改写。
///
/// 令牌只有相等性语义：谁捕获、谁复核，别无其它用途。
public struct AudioStorageGeneration: Sendable, Equatable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}
