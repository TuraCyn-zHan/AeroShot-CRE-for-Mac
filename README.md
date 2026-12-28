# AeroShot CRE for Mac

<p align="center">
  <img src="AppIcon_1024.png" width="148" alt="AeroShot CRE for Mac">
</p>

**AeroShot CRE for Mac** is the native macOS port of the open-source Windows screenshot utility
[AeroShot](https://github.com/Cvolton/AeroShotCRE) (AeroShotCRE 1.9.5) — built for **Crazy Error**
creators who make macOS Crazy Error videos and had no AeroShot on the Mac to grab window assets.

It does one thing extremely well: **capture a single window together with its real shadow, on a
transparent background, as a clean PNG.** Drop that PNG onto any document, slide, design mockup or
dark-mode screenshot and it looks like the window is floating there — no background, no hand-cropping,
no "Edit in Preview" busywork.

> Windows users have had [AeroShot](https://github.com/Cvolton/AeroShotCRE) since 2011.
> Now your Mac has it too. 🪟→🍎

<p align="center">
  <img src="icon_compare.png" width="680" alt="Original Windows icon (left) vs new macOS icon (right)">
</p>
<p align="center"><sub>Left: original Windows icon · Right: new macOS-native icon</sub></p>

**GitHub:** [github.com/TuraCyn-zHan/AeroShot-CRE-for-Mac](https://github.com/TuraCyn-zHan/AeroShot-CRE-for-Mac)
· **Download:** [AeroShot CRE for Mac.dmg](https://github.com/TuraCyn-zHan/AeroShot-CRE-for-Mac/releases/latest)

---

## ✨ English

**Capture a single window — with its shadow, on a transparent background — with one hotkey.**

macOS's built-in ⌘⇧4 only gives you a flattened rectangle of screen pixels. AeroShot gives you the
*actual* window: rounded corners, soft shadow, fully transparent outside — a drop-in PNG that looks
perfect on any background.

- **One hotkey.** Press **⌥⌘S** (customizable) and the frontmost window is captured and saved.
- **Native and pixel-perfect.** One hotkey, 1:1 pixels, Retina-ready. Runs on **macOS 10.13**
  and newer (Intel 10.13+ / Apple Silicon 11+).
- **Not just one style.** Window + shadow, content only (no shadow), or a pure black window mask.
- **Dock & menu bar capture.** Capture the Dock or the menu bar directly from the menu bar menu.
  On macOS 26, the liquid-glass Dock exports with real semi-transparent alpha — app icons stay
  opaque, and the glass shadow and rounded corners are preserved. Every Dock capture also writes a
  black mask (`Dock_mask.png`) matching the Dock bar body (its soft outer shadow is excluded) to the
  save directory, even when the global mask option is off.
- **Fits your workflow.** Copy straight to the clipboard or save into a folder.
- **Small extras that matter.** Resize, custom canvas, capture the mouse cursor, capture delay.
- **Invisible until needed.** Lives in the menu bar — no Dock icon, no window clutter.
- **Speaks your language.** English, 简体中文, 繁體中文, 日本語, 한국어.
- **Free and open source.** GPLv3, same as upstream.

### Install

1. Download **`AeroShot CRE for Mac.dmg`** and drag the app to **Applications**.
2. The first time you capture, macOS asks for **Screen Recording** permission
   (`System Settings → Privacy & Security → Screen Recording`). No other permission is needed.
3. Press **⌥⌘S**, or click the camera icon in the menu bar.

### Build from source

```bash
# requires Xcode Command Line Tools (xcode-select --install)
./build.sh      # compiles "AeroShot CRE for Mac.app"
./make_dmg.sh   # packages "AeroShot CRE for Mac.dmg"
```

### Technical notes

- Swift + AppKit + CoreGraphics, Carbon `RegisterEventHotKey` global hotkey, pure CoreGraphics
  post-processing. Universal binary: arm64 (macOS 11+) + x86_64 (macOS 10.13+), Swift runtime
  embedded for 10.13–10.14.3.
- Ordinary window capture uses `CGWindowListCreateImage` (resolved at runtime), which returns the
  window with a real transparent shadow, so no backdrop reconstruction is needed.
- The macOS 26 liquid-glass Dock is the exception: its blur and translucency exist only in the live
  Window Server composite. A temporary full-screen window at level 19 (just below the Dock) shows
  pure white and then pure black behind it, and the original Windows `DifferentiateAlpha`
  black/white difference formula reconstructs the glass alpha. The Dock exports with transparent
  glass, opaque icons, shadow and rounded corners.
- Saves both the **active** (`_b1.png`) and **inactive** (`_b2.png`, greyed traffic lights / dimmed
  title bar) variants of a window, matching the original's two default outputs; optional `_mask.png`.
- Not ported (Windows-only concepts): Aero glass color, ClearType toggle, fully-transparent titlebar
  variants, light-background variants, resizing the target window itself.

---

## ✨ 中文

**AeroShot for Mac** 是一个从 Windows 平台移植的截图软件，解决了 **Crazy Error 创作者**在制作
**macOS Crazy Error** 时没有 AeroShot 截素材、不方便的痛点。

**一个快捷键，把「那个窗口」连阴影一起抠出来——透明底 PNG。**

macOS 自带的 ⌘⇧4 只能截一块矩形屏幕像素；AeroShot 截的是**窗口本身**：圆角、柔和阴影、窗口之外
完全透明。贴到任何文档、PPT、设计稿或深色背景上，都像是窗口「悬浮」在上面，干净利落。

- **一个热键。** 按 **⌥⌘S**（可自定义），最前面的窗口立刻截下并保存。
- **原生、像素级**。真实窗口阴影，1:1 像素，Retina 清晰。**macOS 10.13 及以上**均支持
  （Intel 10.13+ / Apple Silicon 11+）。
- **不止一种输出。** 窗口+阴影 / 仅内容（无阴影）/ 纯黑遮罩，任选。
- **Dock 与菜单栏也能截。** 菜单栏可直接「截取 Dock」/「截取菜单栏」。macOS 26 的液态玻璃 Dock
  会导出真实的半透明 alpha：App 图标保持不透明，玻璃的阴影与圆角保留。每次截取 Dock 还会在保存
  目录自动生成黑色遮罩 `Dock_mask.png`，它只覆盖 Dock 栏主体（不含外缘柔和阴影），无需打开全局遮罩选项。
- **贴合工作流。** 直接进剪贴板，或保存到指定文件夹。
- **小而实用的附加项。** 缩放、画布、截取鼠标指针、延迟截取。
- **平时隐身。** 常驻顶部菜单栏，无 Dock 图标，不占窗口。
- **说你的语言。** English · 简体中文 · 繁體中文 · 日本語 · 한국어。
- **免费开源。** GPLv3，与上游一致。

### 安装

1. 下载 **`AeroShot CRE for Mac.dmg`**，把 App 拖进「应用程序」。
2. 首次截取时，macOS 会要求**屏幕录制权限**（`系统设置 → 隐私与安全性 → 屏幕录制`），仅此一项。
3. 按 **⌥⌘S**，或点击菜单栏的相机图标。

### 从源码构建

```bash
# 需要 Xcode 命令行工具（xcode-select --install）
./build.sh      # 编译 "AeroShot CRE for Mac.app"
./make_dmg.sh   # 打包 "AeroShot CRE for Mac.dmg"
```

### 与 Windows 原版的差异

普通窗口的捕获 API 原生返回「窗口 + 阴影 + 透明背景」，不需要原版的黑白底抠图
（DifferentiateAlpha）技巧。但 macOS 26 的液态玻璃 Dock 例外——它的模糊与半透明只存在于
Window Server 的实时合成中。此时会在 Dock 下方（窗口层级 19，Dock 为 20）临时显示全屏纯白、
纯黑背景，再用原版 `DifferentiateAlpha` 差值公式恢复玻璃 alpha，同时保留不透明图标、阴影和圆角。

会同时输出**活动窗口**（`_b1.png`）和**非活动窗口**（`_b2.png`，红绿灯变灰、标题栏变暗）两个版本，
与原版默认的两个输出一致；可选 `_mask.png` 遮罩。

未移植的 Windows 专属概念：Aero 玻璃色、ClearType 开关、标题栏全透明变体（t1/t2）、
浅色背景变体（w1/w2）、缩放目标窗口本身（macOS 无法缩放其他 App 的窗口，改为缩放输出图片）。

---

## Credits & License

- Upstream project: **[Cvolton/AeroShotCRE](https://github.com/Cvolton/AeroShotCRE)** — AeroShotCRE
  is a fork of the original AeroShot by Caleb Joseph (2011), licensed under GPLv3.
- This macOS port: native Swift/AppKit implementation of the same feature set.
- License: **GNU General Public License v3.0** (see [LICENSE](LICENSE)).

## 系统要求 / Requirements

- macOS 10.13 or later
- Intel (x86_64) on macOS 10.13+ · Apple Silicon (arm64) on macOS 11+
- Universal binary, Swift runtime embedded for macOS 10.13–10.14.3
