# 没有 Mac 如何构建与安装（云端 macOS 方案）

> 本文件回答：在只有 Windows 电脑的情况下，如何编译本工程、得到 IPA 并装到 iPhone。
> 关键前提：iOS 应用的**编译**必须使用 macOS + Xcode（或云端 macOS 虚拟机），Windows 本机无法直接编译 Swift/iOS 工程；但**可以**把编译放到免费/付费的云端 macOS 上，再在 Windows 上完成安装。

## 一、先选路线

| 路线 | 需要什么 | 适合谁 | 说明 |
| --- | --- | --- | --- |
| 1. GitHub Actions macOS 虚拟机（推荐先做） | GitHub 账号；工程推到**公开**仓库则免费不限时长，私有仓库每月约 200 分钟 macOS 额度（10 倍计费，以 GitHub 官方为准） | 先验证能否编译、想拿未签名 IPA | 仓库内已提供 `.github/workflows/ios-build.yml`；只做构建与打包，不含签名 |
| 2. 借一台 Mac 用一两天 | 朋友/同事/学校的 Mac + Xcode（App Store 免费下载） | 想最快看到真机效果 | 免费 Apple ID 即可自签安装到自己的 iPhone（7 天有效）；有付费开发者账号可直接传 TestFlight |
| 3. 二手 Mac mini | 约 2000–3500 元的 M1 Mac mini（视成色/内存而定），另需显示器/键鼠或借用 | 长期开发 | 一次性投入，后续无需为构建付费；M1 可运行当前 Xcode |
| 4. 云 Mac 租用 | MacinCloud、MacStadium、Scaleway Mac mini、AWS EC2 Mac 等，按小时/按月计费 | 需要交互式 Xcode、真机调试或上传 App Store | 国内访问速度与网络稳定性需自行评估；**不要把代码交给不明来源的远程代构建服务**，注意代码与 Apple ID 安全 |
| 5. Codemagic / Bitrise 等托管 CI | 注册账号并授权仓库；通常有少量免费月度额度 | 不想用 GitHub Actions | 配置与 GitHub Actions 类似，同样支持无签名构建 |
| 6. Xcode Cloud | 付费 Apple Developer Program（$99/年，中国区约 688 元/年，以官网为准）+ 仍需一台 Mac 在 Xcode 里初始化工作流 | 已付费且后续长期上架 | 不适合“完全没有 Mac”的场景 |

**不建议**：黑苹果、在 Windows 上安装 macOS 虚拟机。这类做法违反 Apple 许可协议，且硬件/驱动极不稳定、新版 Xcode 几乎无法正常运行，排错成本高于借一台 Mac 或使用云 Mac。

**跨平台框架（Flutter/React Native/uni-app）也不能在 Windows 上直接编译 iOS**，仍需 Mac 或云构建；而且要把现有原生 Swift 工程重写，成本远高于上面任一方案。

## 二、路线 1：GitHub Actions 构建（零成本起步）

工程已包含 `.github/workflows/ios-build.yml`，流程：

1. 在 GitHub 新建仓库（**公开仓库**才是免费的 macOS 额度；介意源码公开就用私有仓库并注意额度）。
2. 把 `LXTsoftScan` 目录推送到仓库根目录（`.github/workflows/` 需要在仓库根）。
   ```bash
   cd "I:/Claude Code/LXTsoftScan"
   git init
   git add .
   git commit -m "Initial commit"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
3. 打开仓库的 **Actions** 页面，等待 `iOS Build Check` 运行完成：
   - `Build for iOS Simulator`：用完整 Xcode 编译全部源码，**能暴露静态检查发现不了的编译错误**。
   - `Archive for device (unsigned)` + `Upload unsigned IPA`：生成未签名的 `LXTsoftScan-unsigned.ipa`，在运行记录的 Artifacts 中下载。
4. 如果构建失败：下载日志（或点开失败步骤），把报错贴给我修正后再次推送。

工作流中的关键命令（也可在任意 Mac 上照着运行）：

```bash
# 模拟器构建（不签名）
xcodebuild -project LXTsoftScan.xcodeproj -scheme LXTsoftScan \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO clean build

# 真机架构归档（不签名）
xcodebuild -project LXTsoftScan.xcodeproj -scheme LXTsoftScan \
  -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -archivePath build/LXTsoftScan.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO archive
```

注意事项：
- 未签名 IPA **不能直接安装**到未越狱 iPhone，必须再签名（见第四节）。
- 工作流使用 `macos-15-intel`（Intel x86_64 运行器）。原因：`macos-latest`（Apple Silicon arm64）在公开仓库可能因容量不足长时间排队——2026-12-22 实测排队约 15 分钟后因“not acquired by Runner”被取消，随后改用 `macos-15-intel`。若该标签未来下线，可改回 `macos-latest`、`macos-14` 等可用标签。
- 免费额度、运行镜像对应的 Xcode 版本会随时间变化，以 GitHub 官方文档为准。
- 在 GitHub Actions 里做**正式签名并上传 TestFlight** 需要：付费 Apple Developer 账号、分发证书 `.p12` 与描述文件（或 App Store Connect API Key），把它们存为仓库 Secrets，再增加 `-exportArchive`/上传步骤。证书与密码只放 Secrets，不要写进仓库。需要时可按此思路补充工作流。

## 三、路线 2：借 Mac 最短路径

1. 在 Mac 的 App Store 安装 Xcode（约 10+ GB，预留 30 GB 空间）。
2. 把整个 `LXTsoftScan` 文件夹拷到 Mac，双击 `LXTsoftScan.xcodeproj`。
3. Xcode → 左侧选中工程 → Target `LXTsoftScan` → Signing & Capabilities：
   - 勾选 **Automatically manage signing**；
   - Team 选择你的 Apple ID（免费账号即可，需在 Xcode → Settings → Accounts 登录）；
   - 把 Bundle Identifier 改成全局唯一，例如 `com.你的名字.lxtsoftscan`。
4. 用数据线连接自己的 iPhone，在 iPhone 上信任电脑；Xcode 顶部选择该 iPhone，点运行（⌘R）。
5. 首次安装后，在 iPhone **设置 → 通用 → VPN与设备管理** 中信任你的开发者证书。
6. 免费 Apple ID 的限制：签名 **7 天失效**、最多同时 3 个自签 App、需要每 7 天用同一台 Mac 重装一次；付费开发者账号签名 1 年，并可通过 TestFlight 分发（90 天内有效，最多 100 名内部/10000 名外部测试者，需审核外部测试）。

## 四、在 Windows 上安装 IPA（自签名）

拿到 `LXTsoftScan-unsigned.ipa`（或任何 Mac 导出的开发版 IPA）后，可在 Windows 上用免费工具重签并安装：

- **Sideloadly**（Windows 桌面程序）：登录免费 Apple ID → 拖入 IPA → 连接 iPhone → Start。原理是用你的 Apple ID 申请开发证书并重签。
- **AltStore Classic**：Windows 上运行 AltServer（需从 Apple 官网安装 Windows 版 iTunes 与 iCloud），同一 Wi-Fi 下让 iPhone 安装 AltStore 并导入 IPA。
- 共同限制：免费 Apple ID 签名 7 天过期、最多 3 个 App；重签时工具会把 Apple ID 密码发送给 Apple 的签名服务，请只从官方渠道下载工具，不要使用来历不明的 IPA。
- 需要先在 Windows 安装 Apple 的驱动/软件（iTunes 或 Apple Devices），并开启 iPhone 的“开发者模式”（iOS 16+ 在 设置 → 隐私与安全性 中，需连接电脑后出现）。

**更省事的替代**：直接把未签名 IPA 和 Apple ID 交给一位有 Mac 的朋友，用 Xcode 的 Devices and Simulators 窗口添加安装，或让对方用 Xcode 以你的账号签名后导出。

## 五、上传 App Store / TestFlight（需要付费账号）

需要 Apple Developer Program 会员资格（个人 $99/年，中国区价格以 Apple 官网为准），之后有三种方式：

1. **借 Mac**：Xcode → Product → Archive → Distribute App → App Store Connect → Upload，然后到 App Store Connect 的 TestFlight 页面添加测试人员。
2. **云 Mac**：在云 Mac 上完成同样的 Archive/Upload 流程；账号开启双重认证，尽量使用 App Store Connect API Key 而不是明文密码。
3. **CI 云端签名上传**：在 GitHub Actions/Codemagic 中配置证书 `.p12`、描述文件（或自动签名 + API Key），增加导出上传步骤。这需要付费账号和额外配置，属于后续工作。

## 六、已实际执行的结果（2026-12-22）

- 公开仓库：<https://github.com/lxtsoft/lxtsoft-scan>，首次推送即触发 `iOS Build Check`。
- 第 1 次运行（`macos-latest`，arm64）：排队约 15 分钟后因 `The job was not acquired by Runner of type hosted` 取消，未执行任何步骤。于是把 `runs-on` 改为 `macos-15-intel`。
- 第 2 次运行（`macos-15-intel`）：立即分配运行器，**编译失败**，唯一错误为 `ConversionService.swift:234: error: value of type 'PDFSelection' has no member 'selectionsByWord'`，另有 2 条“返回值未使用”警告。
- 修复：改用 `PDFPage.string` + `PDFPage.characterBounds(at:)` 逐字符建立坐标并按空白切词，删除不存在的 `selectionsByWord()` 调用；同时消除 2 条警告。
- 第 3 次运行（run <https://github.com/lxtsoft/lxtsoft-scan/actions/runs/50945264647>，提交 `baa28bd`）：**全部成功**
  - Xcode 16.4；
  - `Build for iOS Simulator`：`** BUILD SUCCEEDED **`（x86_64，Debug，未签名）；
  - `Archive for device (unsigned)`：`** ARCHIVE SUCCEEDED **`（Release，未签名）；
  - 产物 `LXTsoftScan-unsigned-ipa`：936,168 字节 zip，解压出的 IPA 为 936,913 字节，内含 `Payload/LXTsoftScan.app/LXTsoftScan`（1,851,656 字节）、`Assets.car`、`Info.plist` 与 App 图标；
  - 构建日志中没有 Swift 编译警告，仅有 `appintentsmetadataprocessor` 的“No AppIntents.framework dependency found”（无害）与 `actions/checkout@v4` 的 Node.js 20 弃用提示。
- 本次产物已下载到本地 `build/LXTsoftScan-unsigned.ipa`（被 `.gitignore` 忽略，不在仓库中）；也可从该次运行的 Artifacts 下载。
- 该 IPA **未签名**，需按第四节用 Sideloadly / AltStore 自签，或交给有 Mac 的人用 Xcode 签名安装；**尚未在任何模拟器或真机上运行过**。
- 这次编译同时验证了：工程文件/共享 Scheme 可被 `xcodebuild` 正确解析、全部 33 个 Swift 源文件在 iOS 15.0 部署目标下通过编译器的可用性检查（使用高于 iOS 15 的 API 而未加保护会直接报错）、Asset 目录与 `Info.plist` 可正常打包。

## 七、对当前工程的现实影响

- “构建是否通过”已不再未知；但编译通过不等于功能验收。仍需在真机/模拟器上按 [TEST_PLAN_AND_REPORT.md](TEST_PLAN_AND_REPORT.md) 执行运行测试。
- 下一步：用 Sideloadly/AltStore 在 Windows 上给 `build/LXTsoftScan-unsigned.ipa` 自签安装到 iPhone，或借 Mac 用免费 Apple ID 直接运行，优先验证 A（权限）、B1–B4（扫描）、C2–C3（打印增强）、E1–E2（PDF）、F1/F7/F11/F14（转换）。
