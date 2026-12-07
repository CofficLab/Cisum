# 营销素材

## README 插图

README 顶部的横幅同样用 HTML/CSS 复刻界面，再由无头 Chrome 截图：

- `src/readme/en.html`、`src/readme/zh.html` — 两种语言的页面（左侧文案、Mac 窗口、iPhone）
- `src/shared/readme.css` — 横幅版式与 Mac 窗口样式；iPhone 界面复用 `src/shared/phone.js`
- `ReadmeImages/render.sh` — 渲染脚本，输出到仓库的 `docs/`：

| 文件 | 用于 |
| --- | --- |
| `docs/readme-preview-en.webp` | [README.md](../README.md) |
| `docs/readme-preview-zh.webp` | [README-zh.md](../README-zh.md) |

页面按 1400 × 700 的 CSS 画布排版，渲染时以 2 倍缩放截图为 2800 × 1400 的 PNG，再转码为 WebP（`cwebp -q 90`，缺失时回退 `sips`）。

```sh
cd marketing/ReadmeImages
./render.sh
```

依赖 Google Chrome。

## App Store 截图

海报源文件位于 `src/`（静态 HTML/CSS 复刻应用界面），`AppStoreScreenshots/render.sh` 与 `render-visionos.sh` 用无头 Chrome 将其截图为 App Store 宣传图。支持简体中文、繁体中文、日文、英文、西班牙文、德文、法文、葡萄牙文（巴西）、韩文九种语言。

iPhone 每种语言 4 张：

1. `01-pure-player` 纯粹的播放器（正在播放）
2. `02-library` 资料库管理
3. `03-themes` 精美主题
4. `04-widget` 小组件与设置

Apple Vision Pro 每种语言 4 张，使用竖直应用窗口与整洁背景，按 Apple 空间计算素材规范展示真实功能：

1. `01-player` 本地播放与眼手控制
2. `02-library` 资料库浏览与文件导入
3. `03-scenes` 音乐 / 有声书场景切换
4. `04-appearance` 主题与隐私

### 输出目录与尺寸

| 目录 | 平台 | 尺寸 | App Store Connect 槽位 |
| --- | --- | --- | --- |
| `iphone-<lang>/` | iPhone | 1290 × 2796 | iPhone 6.7″ |
| `visionos-<lang>/` | Apple Vision Pro | 3840 × 2160 | Apple Vision Pro |

`<lang>` 为 `hans`、`hant`、`ja`、`en`、`es`、`de`、`fr`、`pt`、`ko` 之一。

iPhone 页面按 645 × 1398 的 CSS 画布排版，以 2 倍缩放输出 1290 × 2796；visionOS 页面按 1920 × 1080 的 CSS 画布排版，以 2 倍缩放输出 3840 × 2160。所有图片为 8-bit RGB、无 Alpha 通道。输出目录已加入 `.gitignore`，需要时本地渲染。

### 渲染

```sh
cd marketing/AppStoreScreenshots
./render.sh           # iPhone
./render-visionos.sh  # Apple Vision Pro
```

依赖 Google Chrome。

### 源文件（`src/`）

- `src/hans/iphone/` — 简体中文页面
- `src/hant/iphone/` — 繁体中文页面
- `src/ja/iphone/` — 日文页面
- `src/en/iphone/` — 英文页面
- `src/es/iphone/` — 西班牙文页面
- `src/de/iphone/` — 德文页面
- `src/fr/iphone/` — 法文页面
- `src/pt/iphone/` — 葡萄牙文（巴西）页面
- `src/ko/iphone/` — 韩文页面
- `src/visionos/` — Apple Vision Pro 的四张多语言共用页面，通过 `?lang=<lang>` 切换文案
- `src/shared/poster.css` — 各语言共用的 iPhone 海报样式
- `src/shared/visionos.css` — Apple Vision Pro 海报与玻璃窗口样式
- `src/shared/phone.js` — 手机界面的 HTML 模拟器；界面文案按语言存放在 `PACKS`（`zh` / `hant` / `ja` / `en` / `es` / `de` / `fr` / `pt` / `ko`），支持正在播放、资料库、主题、主屏幕小组件四种视图
- `src/shared/visionos.js` — visionOS 九语言文案与播放器、资料库、场景、外观四种窗口界面
- `src/assets/cisum-icon.png` — 应用图标（品牌行）

新增一张 iPhone 海报：在各语言的 `src/<lang>/iphone/` 下添加同名 HTML，并把文件名加进 `render.sh` 的 `posters` 数组。新增一张 visionOS 海报：在 `src/visionos/` 添加 HTML，在 `src/shared/visionos.js` 的 `PACKS` 中补齐九语言文案与对应窗口视图，再把文件名加进 `render-visionos.sh` 的 `posters` 数组。

## App Store 元数据

`AppStoreMetadata/` 存放各语言的商店文案（名称、副标题、关键词、宣传文本、描述），九种语言各一份：[zh-Hans.md](AppStoreMetadata/zh-Hans.md)、[zh-Hant.md](AppStoreMetadata/zh-Hant.md)、[ja.md](AppStoreMetadata/ja.md)、[en.md](AppStoreMetadata/en.md)、[es.md](AppStoreMetadata/es.md)、[de.md](AppStoreMetadata/de.md)、[fr.md](AppStoreMetadata/fr.md)、[pt-BR.md](AppStoreMetadata/pt-BR.md)、[ko.md](AppStoreMetadata/ko.md)。
