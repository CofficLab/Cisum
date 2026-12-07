import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// App 回到前台。
///
/// App 被挂起期间 Darwin 通知不会补发，Widget 按钮写入的命令计数与
/// Widget 数据都要在回到前台时补消费 / 补写一次。
enum AudioWidgetActivation {
    static var notificationName: Notification.Name {
        #if os(macOS)
        NSApplication.didBecomeActiveNotification
        #else
        UIApplication.didBecomeActiveNotification
        #endif
    }
}
