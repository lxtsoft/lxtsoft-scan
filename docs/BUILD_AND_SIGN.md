# 构建、运行与签名说明

> 本工程已在 2026-12-22 通过 GitHub Actions 的 macOS 运行器（Xcode 16.4，Intel）编译成功并产出未签名 IPA（见 [TEST_PLAN_AND_REPORT.md](TEST_PLAN_AND_REPORT.md) 与 [CLOUD_BUILD.md](CLOUD_BUILD.md)）；但**尚未在 Xcode 图形界面中打开操作过，也未在真机或模拟器运行过**。以下签名、安装步骤为标准的 Xcode 流程与基于工程配置的推断，首次在 Mac 上操作时可能需要处理签名/设备相关的问题。

## 1. 环境要求

| 项目 | 说明 |
| --- | --- |
| 操作系统 | macOS 12 Monterey 或更高版本 |
| Xcode | Xcode 13 或更高版本（工程格式 `objectVersion 55` / `compatibilityVersion "Xcode 13.0"`；建议 Xcode 14 – 16） |
| 最低部署版本 | iOS 15.0（`IPHONEOS_DEPLOYMENT_TARGET = 15.0`） |
| Swift 版本 | Swift 5（`SWIFT_VERSION = 5.0`） |
| 设备 | 仅 iPhone（`TARGETED_DEVICE_FAMILY = 1`）；真机需要 iOS 15.0 及以上 |
| 依赖 | 无。只用系统框架（SwiftUI、UIKit、Vision、VisionKit、Core Image、PDFKit、PhotosUI、QuickLook、UniformTypeIdentifiers） |
| 签名 | 一个 Apple ID 即可（免费个人 Team 可安装到自己的设备，有效期 7 天）；上架 App Store 需付费开发者账号 |

工程关键配置（可在 `LXTsoftScan.xcodeproj/project.pbxproj` 中核对）：

- `PRODUCT_BUNDLE_IDENTIFIER = com.lxtsoft.scan`（**上真机前请改成你自己账号下唯一的 Bundle ID**）
- `INFOPLIST_FILE = LXTsoftScan/Resources/Info.plist`（`GENERATE_INFOPLIST_FILE = NO`）
- `CODE_SIGN_STYLE = Automatic`，`DEVELOPMENT_TEAM` 为空（需要在 Xcode 中选择你的 Team）
- `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`
- `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor`
- `MARKETING_VERSION = 1.0.0`，`CURRENT_PROJECT_VERSION = 1`
- 不需要任何特殊 Capability（无推送、无 iCloud、无 App Group、无后台模式）

## 2. 第一次在 Xcode 中构建

1. 把整个 `LXTsoftScan` 文件夹（包含 `LXTsoftScan.xcodeproj`、`LXTsoftScan/`、`scripts/`、`docs/`）拷贝到 Mac。
2. 双击或执行 `open LXTsoftScan.xcodeproj`。
3. 左侧选中工程 → TARGETS 下的 `LXTsoftScan` → **Signing & Capabilities**：
   - 勾选 **Automatically manage signing**；
   - **Team** 选择你的 Apple ID（免费个人团队显示为 "你的名字 (Personal Team)"）；
   - **Bundle Identifier** 从 `com.lxtsoft.scan` 改成一个全局唯一的反向域名，例如 `com.yourname.lxtsoftscan`。
4. 顶部工具栏选择一台 **iOS 15.0 或更高版本** 的 iPhone 模拟器或真机，按 `⌘R` 运行。
   - **模拟器没有相机**：`DocumentCameraView.isCameraAvailable` 会返回 `false`，界面会隐藏拍照入口并提示改用"从相册导入"；模拟器相册里可先拖入几张文档照片。
   - 真机首次运行需在 iPhone 上：设置 → 通用 → VPN与设备管理 → 信任你的开发者证书；iOS 16+ 还需在 设置 → 隐私与安全性 → 开发者模式 中打开开发者模式。
5. 若出现编译错误：在 Xcode 的 Issue Navigator 中逐条修正即可；常见原因是 Swift 版本差异或系统 API 在特定 SDK 上的签名变化。修正后建议把改动同步回本目录并重新运行 `python3 scripts/static_check.py`。

命令行构建（模拟器）：

```bash
xcodebuild -project LXTsoftScan.xcodeproj -scheme LXTsoftScan \
  -destination 'platform=iOS Simulator,name=iPhone 15' \
  -configuration Debug build
```

> 模拟器名称请用 `xcrun simctl list devices available` 中的实际名称替换。

## 3. 归档与导出 IPA

### 3.1 Xcode 图形界面（推荐）

1. 顶部设备选择 **Any iOS Device (arm64)**。
2. 菜单 **Product → Archive**，等待归档完成后弹出 Organizer。
3. 在 Organizer 中选中本次归档 → **Distribute App**：
   - **Development**：生成可在已注册开发设备上安装的 `.ipa`（使用免费个人 Team 时通常只有这一种可用）；
   - **Ad Hoc**：需要在开发者账号中登记设备 UDID（付费账号）；
   - **App Store Connect**：上传/上架用（需付费账号，并需补充隐私清单，见下文）。
4. 导出后将得到 `LXTsoftScan.ipa` 或一个包含 `Payload/LXTsoftScan.app` 的文件夹。

### 3.2 命令行归档

```bash
xcodebuild -project LXTsoftScan.xcodeproj -scheme LXTsoftScan \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/LXTsoftScan.xcarchive archive
```

随后用 `ExportOptions.plist` 导出：

```bash
xcodebuild -exportArchive \
  -archivePath build/LXTsoftScan.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export
```

`ExportOptions.plist` 最小示例（Development，自动签名）：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>development</string>
    <key>signingStyle</key><string>automatic</string>
    <key>teamID</key><string>你的10位TeamID</string>
    <key>compileBitcode</key><false/>
</dict>
</plist>
```

## 4. 使用自签名 / 侧载工具安装

- iOS 要求安装到非越狱设备的 App 必须具有**有效的代码签名**并包含与设备匹配的描述文件。"未签名 IPA"通常**不能**直接安装，必须先由签名工具用你的 Apple ID 重签。
- 常见做法：
  1. **直接在 Xcode 中用免费 Apple ID 运行到自己的 iPhone**（最简单，7 天后需要重新运行一次）。
  2. **AltStore / Sideloadly 等工具**：需要一个 `.ipa`。可以先按第 3 节导出 Development 签名的 `.ipa` 再交给工具重签；部分工具也接受把 `Payload/LXTsoftScan.app` 打包成的未签名 `.ipa` 后自行重签——请以你所使用工具的说明为准。
  3. 使用工具时同样需要提供**唯一的 Bundle ID** 和正确的 `Info.plist`。本工程的 `Info.plist` 已包含相机与相册用途说明，缺失这些说明会导致真机启动相机/相册时崩溃。
- 免费 Apple ID 签名限制：证书 7 天有效、最多同时安装 3 个自签应用、无法使用 Ad Hoc / App Store 分发。

## 5. App Store 提交前的注意事项（如需要）

- 补充 `PrivacyInfo.xcprivacy` 隐私清单（本工程目前**没有**添加；苹果现已要求多数 App 提供隐私清单，声明所用 API 原因与数据收集情况——本应用不收集数据）。
- 确认 Bundle ID、版本号、App 图标（`Assets.xcassets/AppIcon.appiconset` 已含 1024 等 9 个尺寸）、隐私政策页面。
- 在 App Store Connect 中填写"数据不收集"，并说明相机/相册仅用于本地扫描。

## 6. 修改源码后的维护

- **新增或删除 Swift 文件**后，运行：

  ```bash
  python3 scripts/generate_xcodeproj.py
  ```

  脚本会扫描 `LXTsoftScan/` 下全部 `.swift` 文件并按目录分组重建 `LXTsoftScan.xcodeproj/project.pbxproj` 与共享 Scheme。注意：脚本按目录名（App / Models / Services / Converters / Views/... / Resources）生成可见分组，文件放在 `LXTsoftScan/` 之外不会被收录。
- 重新生成图标：`python3 scripts/generate_app_icon.py`（纯标准库，写入 `LXTsoftScan/Resources/Assets.xcassets/AppIcon.appiconset/`）。
- 静态检查：`python3 scripts/static_check.py`。它检查括号配对、顶层类型重名、文本形式的 iOS 16+ 禁用 API、双参数 `.onChange`、未识别的 PascalCase 标识符等。**它不是编译器**，通过检查不代表可以编译。

## 7. 签名相关常见问题

| 现象 | 原因与处理 |
| --- | --- |
| 真机运行报 "The app ID cannot be registered" | Bundle ID 已被占用，改成更独特的 ID |
| 点击"拍照扫描"没有反应或界面提示无相机 | 模拟器无相机；检查真机是否在 设置 → 隐私与安全性 → 相机 中授权了本应用 |
| 安装后 7 天无法打开 | 免费 Apple ID 描述文件过期，重新用 Xcode 运行安装 |
| 导出 IPA 时没有 Ad Hoc 选项 | 免费个人 Team 不支持，改用 Development 或直接在 Xcode 运行 |
| 首次打开 Xcode 提示升级工程设置 | 选择 "Perform Changes" 即可，不影响功能 |
