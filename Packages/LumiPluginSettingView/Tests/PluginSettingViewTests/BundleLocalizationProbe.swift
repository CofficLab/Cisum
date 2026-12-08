import Foundation

/// 从资源包里按**指定语言**取一条译文，不预设资源被编译成了什么形态。
///
/// `swift test` 的产物随构建后端变化，同一份 `Localizable.xcstrings` 会以两种
/// 互斥的形态落进资源包：
///
/// - Xcode / 新构建后端：编译成 `<locale>.lproj/Localizable.strings`
/// - 旧 llbuild 后端（CI）：原样保留 `Localizable.xcstrings`
///
/// 两者都是合法产物，生产代码（`LumiLocalization`）也正是先查 lproj、再回退
/// catalog。测试必须走同一条链路：只要译文真的随资源进了包，就取得到；取不到
/// 才说明「这个语言的译文没进包」，与工具链无关。
///
/// 反过来，直接断言 `<locale>.lproj` 存在，等于把「工具链的产物形态」当成产品
/// 行为：本机编译出 lproj 就绿，CI 只打包源 catalog 就红，而同一条断言在两台
/// 机器上描述的其实是同一份正确的资源。
///
/// - Note: `LumiPluginSettingView` 与 `PluginBookDBView` 的测试目标各有一份相同的
///   实现（两者属于不同的 SPM 包，没有共享的测试模块）。改动时保持同步。
enum BundleLocalizationProbe {
    /// 用来区分「表里没有这个 key」与「表里存了空串」。
    private static let missing = "\u{FFFF}"

    /// 返回 `key` 在 `locale` 下的译文；两种形态都取不到时返回 `nil`。
    static func string(
        _ key: String,
        in bundle: Bundle,
        locale: String,
        table: String = "Localizable"
    ) -> String? {
        if let lproj = bundle.path(forResource: locale, ofType: "lproj"),
           let languageBundle = Bundle(path: lproj) {
            let value = languageBundle.localizedString(forKey: key, value: missing, table: table)
            if value != missing { return value }
        }
        return catalogValue(key, in: bundle, locale: locale, table: table)
    }

    /// 从 bundle 里的 `Localizable.xcstrings` 解析 `<locale>` 的 `stringUnit.value`。
    ///
    /// 文件位置随构建后端变化（资源目录或包根），所以逐个候选路径探测。
    private static func catalogValue(
        _ key: String,
        in bundle: Bundle,
        locale: String,
        table: String
    ) -> String? {
        let candidates: [URL?] = [
            bundle.url(forResource: table, withExtension: "xcstrings"),
            bundle.url(forResource: table, withExtension: "xcstrings", subdirectory: "Resources"),
            bundle.resourceURL?.appendingPathComponent("\(table).xcstrings"),
            bundle.bundleURL.appendingPathComponent("\(table).xcstrings"),
        ]

        for url in candidates.compactMap({ $0 }) {
            guard let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let strings = json["strings"] as? [String: Any],
                  let entry = strings[key] as? [String: Any],
                  let localizations = entry["localizations"] as? [String: Any],
                  let localization = localizations[locale] as? [String: Any],
                  let unit = localization["stringUnit"] as? [String: Any],
                  let text = unit["value"] as? String
            else { continue }
            return text
        }

        return nil
    }
}