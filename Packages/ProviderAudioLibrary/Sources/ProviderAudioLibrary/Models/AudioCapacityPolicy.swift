import Foundation

/// 仓库容量策略：这一版构建是否保留免费档上限。
///
/// ## 为什么是构建策略
///
/// 上限本身是订阅权益的产物（免费档 100 首，专业版不限）。但开源仓库的用户
/// 没有付费墙：从源码自行构建却只索引到 100 首，只会被读成「扫描坏了」，
/// 因为超出的文件明明还在磁盘上。因此上限的开关必须是一个**构建配置**，
/// 而不是权益链路里一个看不见的常量。
///
/// ## 编译开关
///
/// - 默认：Debug 构建解除上限（自构建的常规路径），发布构建保留免费档上限；
/// - `-D CISUM_UNLIMITED_CAPACITY`：任何构建都解除上限；
/// - `-D CISUM_ENFORCE_CAPACITY`：任何构建都强制保留上限（复现限额行为时使用）。
///
/// SwiftPM：`swift build -Xswiftc -DCISUM_UNLIMITED_CAPACITY`；
/// Xcode：把条件加进 target 的 `SWIFT_ACTIVE_COMPILATION_CONDITIONS`。
public enum AudioCapacityPolicy: Sendable, Equatable {
    /// 保留免费档上限。
    case enforced(limit: Int)

    /// 不限容量。
    case unlimited

    /// 本构建生效的策略。
    public static var buildDefault: AudioCapacityPolicy {
        #if CISUM_ENFORCE_CAPACITY
            return .enforced(limit: AudioPluginInfo.maxAudioCount)
        #elseif CISUM_UNLIMITED_CAPACITY
            return .unlimited
        #elseif DEBUG
            return .unlimited
        #else
            return .enforced(limit: AudioPluginInfo.maxAudioCount)
        #endif
    }

    /// 生效的文件上限；`nil` 表示不限。
    public var fileLimit: Int? {
        switch self {
        case .enforced(let limit): limit
        case .unlimited: nil
        }
    }

    /// 是否保留免费档上限。
    public var isEnforced: Bool {
        fileLimit != nil
    }
}
