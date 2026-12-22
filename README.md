# LXTsoft全能扫描（iOS）

面向 iPhone 的原生文档扫描应用：Swift + SwiftUI，最低部署版本 iOS 15.0，全中文界面，扫描 / 增强 / OCR / PDF 生成与处理 / PDF⇄Word/Excel 转换全部在设备本地完成，不依赖任何第三方库、不联网、不上传文档。

> **当前交付状态（请先阅读）**
>
> 本工程是在 **Windows 10** 环境下编写完成的**完整源代码工程**（33 个 Swift 文件、`LXTsoftScan.xcodeproj` 工程文件、共享 Scheme、App 图标、构建辅助脚本与文档）。
>
> - **已于 2026-12-22 通过 GitHub Actions 云端 macOS 首次编译成功**（Xcode 16.4，`macos-15-intel` 运行器）：iOS 模拟器 Debug 构建成功、真机 Release 无签名归档成功，并产出未签名 `LXTsoftScan-unsigned.ipa`（约 0.9 MB，仅含 arm64 真机切片，未签名，不能直接安装）。详见 [docs/TEST_PLAN_AND_REPORT.md](docs/TEST_PLAN_AND_REPORT.md)。
> - **仍未在模拟器或真机上运行**：未做 iOS 15 运行验证、未做真机相机/权限/性能验证、未做离线实测、未做与全能扫描王的对比测试。编译通过只代表代码可构建，不代表功能与效果已验收。
> - 因此本工程**不能被称为"已验证的最终版"**，也**不能无依据地宣称"扫描效果超过全能扫描王"**。是否有优势必须用同一测试集做客观对比，方法见 [docs/TEST_PLAN_AND_REPORT.md](docs/TEST_PLAN_AND_REPORT.md)。

## 功能总览（五个主入口）

| 入口 | 页面 | 主要能力 |
| --- | --- | --- |
| 首页 | `HomeView` | 快捷入口（文件扫描 / 一键打印增强 / PDF 工具箱 / 格式转换）、最近文档、使用提示 |
| 文件扫描 | `ScanTabView` | 系统文档相机连续拍摄（`VNDocumentCameraViewController`）、相册多选导入（`PHPicker`）、自动边缘检测（Vision `VNDetectDocumentSegmentationRequest`，失败回退 `VNDetectRectanglesRequest`）、自动透视矫正、四角手动微调（`CornerEditorView`）、多页管理（排序 / 重拍 / 删除）、专业增强默认滤镜 |
| 打印增强（一键打印增强） | `PrintEnhanceView` | 从相册批量选择照片 → 自动检测边缘 + 透视矫正 + 去阴影/白平衡/清晰度增强 → 切换扫描模式实时预览缩略图 → 选择纸张与页面适配 → 导出打印级 PDF 或图片（A4 / Letter / A3 / A5 / B5，适合页面 / 填满页面） |
| PDF工具 | `PDFToolsView` | 图片转 PDF、合并 PDF、拆分 PDF（逐页 / 页码范围）、页面管理（排序 / 旋转 / 删除）、压缩 PDF（小体积 / 均衡 / 高画质）、PDF 密码保护；以及格式转换入口 |
| 我的文件 | `FilesView` | 扫描文档列表与详情（缩略图网格、重命名、创建副本、导出 PDF、删除）、页面编辑（`EditPageView`：扫描模式、精细参数、旋转、重新裁剪、原图对比）、导出文件列表（预览 / 分享 / 删除） |

**编辑与对比（`EditPageView`）**：滑动分割线对比、左右并排对比、仅看增强；5 种扫描模式（原图 / 专业 / 彩色增强 / 灰度 / 黑白）；去阴影、背景清理、亮度、对比度、饱和度、伽马、降噪、锐化、自动白平衡可调；旋转 90°、重新裁剪、重置；保存生成新的增强文件，**原始图片永不被覆盖**。

**格式转换（`ConvertView` + `ConversionService`）**：零第三方依赖的本地实现。

- PDF → DOCX：原生文本 PDF 用 PDFKit 提取文本、字号与坐标，无文本层的页面回退 Vision 离线 OCR；版面分析重建标题 / 段落 / 表格，写出真正的 OOXML（`.docx`）文本与表格对象，不是整页截图。
- PDF → XLSX：表格线/列对齐聚类识别真实表格，数据写入真实单元格并区分数值与文本；OCR 置信度低于阈值的单元格以黄色标记供用户校对。
- DOCX → PDF、XLSX → PDF：自研 OOXML 解析（ZIP + XMLParser）+ UIKit/Core Graphics 分页排版渲染（XLSX 支持多工作表、打印区域、纸张方向/尺寸与缩放设置）。
- 转换结果提供摘要与警告（例如 OCR 页码、表格数量、需人工校对项），并保留原文件。**不支持** 图片 → DOCX/XLSX、DOCX ↔ XLSX 直接互转（未实现，不宣称支持）。

## 工程结构

```
LXTsoftScan/
├── README.md                        本文件
├── LXTsoftScan.xcodeproj/           Xcode 工程（objectVersion 55，Xcode 13+）
│   └── xcshareddata/xcschemes/LXTsoftScan.xcscheme
├── LXTsoftScan/                     源码目录（INFOPLIST_FILE 指向其中的 Resources/Info.plist）
│   ├── App/                         LXTsoftScanApp.swift、RootView.swift（TabView 五入口）
│   ├── Models/Models.swift          数据模型与枚举（扫描滤镜、增强参数、打印排版、压缩档位等）
│   ├── Services/
│   │   ├── DocumentStore.swift      本地沙盒文档库（Documents/Library/index.json）
│   │   ├── ImageProcessingService.swift  边缘检测、透视矫正、旋转、增强滤镜（Vision + Core Image）
│   │   ├── OCRService.swift         Vision 离线文字识别
│   │   ├── PDFService.swift         PDFKit 合并/拆分/重建/压缩/加密/渲染
│   │   ├── PrintLayoutService.swift 打印排版 PDF 生成（UIGraphicsPDFRenderer）
│   │   └── PageImageService.swift   页面渲染辅助
│   ├── Converters/                  ZIP 读写、OOXML 读写、版面分析、Office→PDF 渲染
│   ├── Views/
│   │   ├── Components/Components.swift  通用组件（PHPicker、文档相机、分享、预览、缩略图缓存、后台任务）
│   │   ├── Home/  Scan/  Enhance/  PDF/  Convert/  Files/
│   └── Resources/
│       ├── Info.plist
│       └── Assets.xcassets/         AppIcon（9 个尺寸 PNG）、AccentColor
├── scripts/
│   ├── generate_xcodeproj.py        扫描源码并确定性重建 .xcodeproj 与共享 Scheme
│   ├── generate_app_icon.py         纯标准库生成全部 App 图标 PNG
│   └── static_check.py              非编译器的启发式静态检查
└── docs/
    ├── BUILD_AND_SIGN.md            构建、真机运行、归档、IPA 与自签名说明
    ├── CLOUD_BUILD.md               没有 Mac 时用云端 macOS/GitHub Actions 构建与 Windows 自签安装
    ├── FEATURES.md                  功能与代码位置对照
    ├── ARCHITECTURE.md              架构、数据流、存储布局、离线边界
    ├── PRIVACY_AND_LIMITATIONS.md   隐私说明与已知限制
    └── TEST_PLAN_AND_REPORT.md      完整测试计划、实测报告（当前仅静态检查）、与竞品的客观对比方案
```

## 在 macOS 上构建（摘要）

需要 macOS + Xcode 13 或更高版本（建议 Xcode 14/15/16）以及 iPhone 或 iOS 15+ 模拟器。

```bash
# 1. 把整个 LXTsoftScan 目录拷贝到 Mac
# 2. 打开工程
open LXTsoftScan.xcodeproj
# 3. 在 Xcode 中：Targets → LXTsoftScan → Signing & Capabilities
#    - 勾选 Automatically manage signing，选择你的 Team
#    - 把 Bundle Identifier 从 com.lxtsoft.scan 改成你账号下唯一的 ID
# 4. 选择真机运行（模拟器没有相机，可用“从相册导入”测试扫描流程）
# 命令行构建（模拟器）：
xcodebuild -project LXTsoftScan.xcodeproj -scheme LXTsoftScan \
  -destination 'platform=iOS Simulator,name=iPhone 15' build
```

详细步骤、Archive/Export IPA、免费 Apple ID 自签名与第三方签名工具注意事项见 [docs/BUILD_AND_SIGN.md](docs/BUILD_AND_SIGN.md)。**没有 Mac** 时可使用工程内置的 GitHub Actions 工作流（`.github/workflows/ios-build.yml`）在云端 macOS 上编译，步骤见 [docs/CLOUD_BUILD.md](docs/CLOUD_BUILD.md)。

## 维护脚本

```bash
python3 scripts/generate_xcodeproj.py   # 新增/删除 Swift 文件后重建工程文件与 Scheme
python3 scripts/generate_app_icon.py    # 重新生成 AppIcon 全部尺寸 PNG 与 Contents.json
python3 scripts/static_check.py         # 启发式静态检查（非编译器）
```

## 离线与隐私（摘要）

- 应用**不包含任何网络请求代码**，没有账号、广告、统计 SDK 或第三方依赖。
- 相机拍摄与相册选择使用系统组件；相册读取使用 `PHPicker`（无需相册权限）。`Info.plist` 中声明了相机、相册读取与相册写入用途说明，但目前应用**没有**写入系统相册的功能。
- 所有文件保存在应用沙盒 `Documents/Library/` 下，卸载应用即清除；本应用未提供"仅删除 App 保留文稿"的排除设置，如需更强控制请在系统设置中管理。
- Vision 文字识别与文档检测使用系统自带离线能力，不保证在每一台设备/每一个系统版本上行为完全一致（详见隐私与限制文档）。

## 已知限制（摘要）

- 已通过云端编译并产出**未签名** IPA；但未运行、未做 iOS 15 运行回归、未真机验证（见顶部状态说明）。
- 处理任务没有"中途取消"按钮；仅编辑页的延迟预览渲染会被后续操作取代。
- Office 复杂版式（多栏、合并单元格、跨页表格、浮动图片、图表、公式、手写/印章）无法保证准确还原；PDF→XLSX 对非表格页面可能误判或漏识。
- 旋转过的 PDF 做 PDF→Office 时文字坐标还原可能不准确。
- PDF 压缩为整页重渲染，压缩后文字不可选中/搜索，且对已高度压缩的文件可能无法变小（界面会如实提示）。
- PDF 加密使用系统 PDFKit 标准加密，第三方阅读器兼容性取决于其实现；忘记密码无法恢复。
- 扫描质量相关的核心结论（包括是否优于同类产品）尚未经过真实设备与统一测试集的验证。

完整列表与说明见 [docs/PRIVACY_AND_LIMITATIONS.md](docs/PRIVACY_AND_LIMITATIONS.md)。
