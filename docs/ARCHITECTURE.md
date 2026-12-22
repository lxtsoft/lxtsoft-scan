# 架构说明

> 本文档描述源代码的设计与数据流。工程已于 2026-12-22 在 GitHub Actions 云端 macOS（Xcode 16.4）上编译通过，但**尚未在 iOS 15 设备或模拟器上运行验证**，也未在真机运行。

## 1. 技术栈与约束

- 语言：Swift 5；界面：SwiftUI（按 iOS 15 可用 API 编写，未使用 `NavigationStack`、`PhotosPicker`、`Grid`、`presentationDetents` 等 iOS 16+ API）。
- 系统框架（全部随 iOS 提供，无第三方依赖、无 Swift Package、无 CocoaPods）：
  - Vision：`VNDetectDocumentSegmentationRequest`（iOS 15+）、`VNDetectRectanglesRequest`（回退）、`VNRecognizeTextRequest`（离线 OCR）。
  - VisionKit：`VNDocumentCameraViewController`。
  - Core Image：`CIPerspectiveCorrection`、`CIGaussianBlur`、`CIColorControls`、`CIVibrance`、`CIGammaAdjust`、`CINoiseReduction`、`CIUnsharpMask`、`CIColorMatrix` 等。
  - PDFKit：预览、合并、拆分、重建、缩略图、加密写出。
  - UIKit / Core Graphics：`UIGraphicsPDFRenderer`、`UIGraphicsImageRenderer`、`PHPickerViewController`、`UIActivityViewController`、`QLPreviewController`。
  - Foundation：`XMLParser`、`FileManager`、`JSONEncoder/Decoder`。
- 工程位置：`LXTsoftScan.xcodeproj`（经典 `project.pbxproj`，由 `scripts/generate_xcodeproj.py` 生成）。
- 部署目标：iOS 15.0；仅 iPhone；仅竖屏。

## 2. 模块划分

```
LXTsoftScan/
├── App/
│   ├── LXTsoftScanApp.swift      @main 入口，注入 DocumentStore
│   └── RootView.swift            TabView：首页 / 文件扫描 / 一键打印增强 / PDF工具 / 我的文件
├── Models/
│   └── Models.swift              全部数据模型与枚举
├── Services/
│   ├── DocumentStore.swift       沙盒存储、index.json、导出/导入/临时文件
│   ├── ImageProcessingService.swift  边缘检测、透视矫正、增强、旋转、缩略图
│   ├── PDFService.swift          PDF 合并/重建/拆分/压缩/加密/缩略图
│   ├── OCRService.swift          Vision 离线文字识别
│   ├── PrintLayoutService.swift  照片 → 按纸张排版的 PDF
│   └── PageImageService.swift    取页面的原图/矫正图/增强图并导出 PDF
├── Converters/
│   ├── ZipArchive.swift          ZIP 读写（Store 写、Deflate 读、CRC32）
│   ├── OfficeModels.swift        文档/表格中间模型与 ConversionReport
│   ├── DOCXReader.swift          .docx → OfficeDocumentModel
│   ├── XLSXReader.swift          .xlsx → WorkbookModel
│   ├── DOCXWriter.swift          OfficeDocumentModel → .docx
│   ├── XLSXWriter.swift          WorkbookModel → .xlsx
│   ├── OfficeToPDFRenderer.swift Office 模型 → PDF（UIKit 排版）
│   └── ConversionService.swift   四种转换的编排、OCR 与版面/表格分析
└── Views/
    ├── Components/Components.swift
    ├── Home/HomeView.swift
    ├── Scan/ScanTabView.swift, EditPageView.swift, CornerEditorView.swift
    ├── Enhance/PrintEnhanceView.swift
    ├── PDF/PDFToolsView.swift + 7 个工具视图
    ├── Files/FilesView.swift, ExportPDFSheet.swift
    └── Convert/ConvertView.swift
```

## 3. 数据流总览

```
相机 / PHPicker / fileImporter / 相册
        │
        ▼
ImageProcessingService.normalized   （EXIF 方向 → .up）
        │
        ▼
VNDetectDocumentSegmentationRequest → (回退) VNDetectRectanglesRequest
        │  corners: [NormalizedPoint]（4 点，原点左上，0...1）
        ▼
CIPerspectiveCorrection  ──────────────► correctedFile（可无）
        │
        ▼
ImageProcessingService.enhance(filter, params)
  去阴影 → 自动白平衡 → 背景清理/伽马/对比/饱和 → 降噪 → 锐化 →（黑白：去色 + 高对比）
        │
        ▼
enhancedFile（另存，不覆盖 rawOriginalFile）
        │
        ├──► ExportPDFSheet / PrintLayoutService  ─► 排版 PDF ─► Exports/
        ├──► PrintEnhanceView（可先自动 prepareImage 裁边）─► 排版 PDF 或 JPG ─► Exports/
        ├──► ImagesToPDFView ─► 排版 PDF ─► Exports/
        └──► ConversionService（OCR）─► DOCX / XLSX ─► Exports/
```

PDF 工具直接读取 `fileImporter` 导入到 `Imports/` 的副本，处理后通过 `DocumentStore.addExport` 复制到 `Exports/`。

## 4. 沙盒存储布局（`DocumentStore`）

根目录：`<App Sandbox>/Documents/Library/`

```
Library/
├── index.json                  LibraryIndex { documents, exports }
├── Exports/                    所有导出文件（PDF / DOCX / XLSX / JPG），扁平存放，重名自动追加序号
├── Imports/                    从文件 App 等导入的外部文件副本
├── Temp/                       中间临时文件（启动时 cleanTemporaryFiles 清理）
└── <document-uuid>/
    ├── originals/              rawOriginalFile —— 用户提供的原始图，规范化后立刻写入，永不覆盖
    ├── corrected/              correctedFile   —— 透视矫正结果（手动/自动裁边时重新生成）
    ├── enhanced/               enhancedFile    —— 当前增强结果（按需生成，可被重新生成替换）
    └── exports/                文档内部导出目录（保留给文档级导出）
```

### 非破坏性原图策略
- `ScannedPage.rawOriginalFile` 只在页面创建时写入一次，之后任何编辑（滤镜、参数、旋转、重新裁剪）都不会修改该文件。
- `ScannedPage.baseFile` 计算属性返回 `correctedFile ?? rawOriginalFile`，增强始终从 `baseFile` 重新计算。
- 重新裁剪时从 `rawOriginalFile` 重新做透视矫正，写入新的 `correctedFile`，并清空、删除旧 `enhancedFile`。
- 删除文档时只删除该文档 UUID 目录；`Exports/` 中的导出文件不受影响。
- 创建副本时为每个页面生成新 UUID、复制图片文件并重写相对路径。

### 索引
- `index.json` 以相对路径保存页面与导出文件位置，使用 `JSONEncoder`（日期 ISO8601）。
- `DocumentStore` 为 `ObservableObject`，`@Published var documents` / `@Published var exports`，在 `RootView` 以 `environmentObject` 注入。

## 5. 图像处理管线（`ImageProcessingService`）

1. `normalized(_:)`：重绘为方向 `.up` 的 `UIImage`，统一像素方向。
2. `detectCorners(in:)`：
   - `VNDetectDocumentSegmentationRequest` 返回 `VNRectangleObservation`（`topLeft/topRight/bottomLeft/bottomRight`，Vision 坐标原点左下），转换为左上原点归一化坐标；置信度取 `confidence`。
   - 无法得到合理四边形时尝试 `VNDetectRectanglesRequest`（`minimumConfidence`、`minimumAspectRatio` 等约束）。
   - `isPlausibleQuad` 过滤面积过小（< 3%）或异常的候选。
3. `perspectiveCorrect(_:corners:)`：`CIPerspectiveCorrection`，根据归一化坐标换算 CI 坐标（y 翻转），输出矫正后 `UIImage`；失败返回 `nil`。
4. `rotated(_:steps:)`：90° 步进旋转。
5. `enhance(_:filter:params:)`：
   - `.original`：仅应用旋转后返回。
   - 去阴影：对大半径高斯模糊估计背景亮度做除法归一化（`CIColorMatrix` / `CIColorControls` 组合），强度由 `shadowRemoval` 控制。
   - 自动白平衡：灰世界算法估计 RGB 增益，`autoWhiteBalance` 控制开启。
   - 背景清理：按 `backgroundCleanup` 提升高光/压白背景。
   - 影调：`CIColorControls`（亮度、对比度、饱和度）、`CIVibrance`、`CIGammaAdjust`。
   - 降噪：`CINoiseReduction`（`denoise`）。
   - 锐化：`CIUnsharpMask`（`sharpness`）。
   - 灰度：`CIColorControls` 饱和度 0 后叠加对比/伽马。
   - 黑白：去色（饱和度 0）后叠加强对比度、提亮、加大去阴影与背景清理，输出接近纯黑白的高对比效果。当前实现是影调上的高对比，而非严格的逐像素二值化（见已知限制）。
   - 所有步骤在 CPU/GPU 上通过 `CIContext` 渲染。
6. `thumbnail(_:maxDimension:)`：`UIGraphicsImageRenderer` 等比缩放，用于列表与网格。

注意：`enhance` **不做**边缘检测与透视矫正；调用方（`ScanTabView`、`EditPageView`、`PrintEnhanceView.prepareImage`、`ImagesToPDFView`）按各自流程决定是否先裁边。`ImagesToPDFView` 当前不对图片自动裁边，只应用所选增强滤镜。

## 6. OCR（`OCRService`）

- `VNRecognizeTextRequest`，`recognitionLevel = .accurate`，`usesLanguageCorrection = true`，语言优先 `zh-Hans`、`zh-Hant`、`en-US`（不支持时回退 `en-US`）。
- 输出 `[OCRLine]`（文本、边界框、置信度），由 `ConversionService` 用于扫描型 PDF → DOCX/XLSX。
- OCR 由系统 Vision 在本机执行，不联网；不涉及生成式 AI，不臆造文字。

## 7. 打印排版（`PrintLayoutService`）

- `pageSize(for:image:)`：按 `PaperSize` 纵向点数（A4 595.28×841.89、Letter 612×792、A3 841.89×1190.55、A5 419.53×595.28、B5 498.90×708.66 pt）+ `PageOrientation` 计算页面尺寸。方向支持自动 / 纵向 / 横向；`auto` 时对每张图判断，宽 > 高 × 1.05 则为横向，否则纵向。
- `generatePDF(images:layout:to:)`：`UIGraphicsPDFRenderer`，每张图一页，每页按该图计算页面尺寸。
- `drawPage(image:pageRect:layout:)`：
  - `.fit`（适合页面）：等比缩放完整放入页边距内，不裁切，可能留白。
  - `.fill`（填满页面）：等比缩放铺满整页，超出部分居中裁切（裁剪到内容区）。
  - 页边距 `margin`（UI 范围 0–64 pt，默认 18）、JPEG 质量 `jpegQuality`（UI 范围 0.5–1.0，默认 0.92）：图片先铺白底展平，再按 `jpegQuality` 用 `jpegData(compressionQuality:)` 重新编码后绘制（质量 1.0 时跳过重编码）。
- `ExportPDFSheet` 的图片来自 `PageImageService`：优先已保存的增强图，否则矫正图，否则原图。

## 8. PDF 处理（`PDFService`）

- `merge`：`PDFDocument.insert` 逐页合并。
- `rebuild(url:pageOrder:rotations:to:)`：按新顺序与旋转角度创建新 `PDFDocument` 并写出（用于页面管理与删除页面）。
- `split` / `splitEveryPage` / `parseRanges`：按范围复制页面到独立 `PDFDocument`。
- `compress`：`PDFCompressionQuality` 三档（小体积 renderScale 0.7 / JPEG 0.4；均衡 1.1 / 0.62；高画质 1.6 / 0.82），逐页按“显示尺寸 × renderScale”调用 `page.thumbnail(of:for:)` 重渲染并 JPEG 重编码，再以 `UIGraphicsPDFRenderer` 逐页重建（保持每页显示尺寸与白底）。**整页重渲染会使文字不可选中、丢失表单与链接**，界面中已明确提示。
- `encrypt`：`PDFDocument.write(to:withOptions:)`，`userPasswordOption` 与 `ownerPasswordOption`，使用 PDFKit 标准加密（实验性，兼容性见已知限制）。
- 全部使用 PDFKit / Core Graphics，本机完成。

## 9. Office 转换架构（`Converters/`）

### 9.1 ZIP 容器（`ZipArchive.swift`）
- 读：解析中央目录，支持 Store（0）与 Deflate（8），Deflate 由系统 `Compression` 框架 `COMPRESSION_ZLIB` 解压（原始 deflate 流）。
- 写：Store 方式写出本地文件头、中央目录与结束记录，含 CRC32。
- DOCX / XLSX 本质为 ZIP + XML，据此读写而不引入第三方库。

### 9.2 中间模型（`OfficeModels.swift`）
- 文档：`OfficeDocumentModel { blocks: [OfficeBlock] }`，`OfficeBlock` 为 `.paragraph(OfficeParagraph)` 或 `.table(OfficeTable)`。
- 表格：`WorkbookModel { sheets: [SpreadsheetSheet] }`，`SpreadsheetSheet { name, rows: [[SpreadsheetCell]] }`，`SpreadsheetCell { text, numericValue?, isFlagged }`。
- 报告：`ConversionReport { summary, warnings, flaggedCellCount }`。

### 9.3 PDF → DOCX（`ConversionService.convertPDFToDOCX`）
1. 逐页 `extractLines`：优先 `PDFPage.selection(for:)` 获取文字层（文本、边界框、字号）；若页面几乎没有文字则用 `PDFService.renderPageImage` 渲染后调用 `OCRService`。加密 PDF 会直接报错提示先移除密码。
2. `analyze`：按行聚类、按列聚类识别表格区域，其余行归为段落。
3. `headingLevel`：根据字号相对中位数与常见编号格式判定标题级别。
4. `makeCells` / `buildTable`：依据词间横向间距拆分为单元格，数字格式与内容规范化；跨页表格按普通网格输出。
5. `DOCXWriter`：生成 `[Content_Types].xml`、`_rels/.rels`、`word/document.xml`、`word/styles.xml`、`word/_rels/document.xml.rels`，段落写入 `w:p`，表头与单元格写入 `w:tbl/w:tr/w:tc`。

### 9.4 PDF → XLSX（`ConversionService.convertPDFToXLSX`）
- 与上相同的文字/OCR 提取，识别出表格后按行写入工作表；`normalizeCellText` 判断数值（整数、小数、负数、千分位）、公式（`=` 开头）或文本。
- OCR 置信度低于 `flagThreshold`（0.72）的单元格 `isFlagged = true`，`XLSXWriter` 为其写入黄色背景样式（`styles.xml` 的 `fills` / `cellXfs`）。
- `XLSXWriter` 写出 `[Content_Types].xml`、`_rels/.rels`、`xl/workbook.xml`、`xl/_rels/workbook.xml.rels`、`xl/styles.xml`、`xl/worksheets/sheetN.xml`（使用共享字符串或内联字符串、数值单元格、`dimension` 与公式 `<f>`）。

### 9.5 DOCX → PDF（`DOCXReader` + `OfficeToPDFRenderer.render(document:to:)`）
- XMLParser 解析 `word/document.xml`：段落（对齐、加粗、斜体、换行）、标题（依据 `w:pStyle` 的 `Heading1` / `Title` / `Subtitle` / `标题 1` 等命名判断，未读取 `styles.xml` 做样式继承）、表格（`w:tbl`）。统计 `w:drawing` / `w:pict` 并给出“图片未渲染”的警告。
- 渲染器用 `UIGraphicsPDFRenderer` 按 A4 纵向排版：标题字号递减、段落自动换行、中英文混排、表格绘制边框并按列宽换行、跨页时重复表头、内容超出页面自动新建页。
- 图片当前忽略；页眉页脚、分栏、文本框、批注不还原。

### 9.6 XLSX → PDF（`XLSXReader` + `OfficeToPDFRenderer.render(workbook:to:)`）
- 解析 `xl/workbook.xml` 与 `xl/_rels/workbook.xml.rels`（工作表列表与目标路径）、`xl/sharedStrings.xml`、各 `sheetN.xml`（`<c>` 的 `r`、`t`、`v`、`<f>` 公式及其缓存值、`inlineStr`），按行列位置构建 `WorkbookModel`。
- **不解析** `<mergeCells>`：合并单元格按各自 `<c>` 引用读入（仅左上角有值，其余为空）；日期按 Excel 序列数值读取，不转换为日期类型。
- 渲染器按 A4 横向为每个工作表输出，绘制表名表头、网格线、`isFlagged` 浅黄色底色，长表格自动分页并重复表头。
- 公式按缓存值显示，不重新计算；图表、图片、条件格式不保留。

### 9.7 错误与进度
- `OfficeConversionError` / `PDFExportError` / `PDFServiceError` / `ZipError` 均为 `LocalizedError`，在界面 `ErrorBanner` 或弹窗中显示中文说明。
- 转换在 `BackgroundRunner.run` 后台线程执行，主线程回调结果；界面显示 `LoadingOverlay`。
- 转换前通过 `fileImporter` 选择文件，`store.importExternalFile` 复制到 `Imports/` 后使用副本，原文件不变。

## 10. 线程模型

- 所有重计算（边缘检测、透视矫正、增强、PDF 生成、PDF 合并/压缩/加密、OCR、Office 转换）在后台队列执行：
  - `BackgroundRunner.run(_:completion:)`：`DispatchQueue.global(qos: .userInitiated).async` 执行，主线程 `DispatchQueue.main.async` 回调 `Result<T, Error>`。
  - 部分视图直接使用 `DispatchQueue.global(qos: .userInitiated).async` + `DispatchQueue.main.async`。
- 所有 `@State` / `@EnvironmentObject` 的可变状态、`DocumentStore` 的索引写入与 `addExport` 都在主线程完成；后台闭包只处理图像数据与临时文件。
- `EditPageView` 的实时预览使用 `DispatchWorkItem` 防抖 + `renderToken` 校验丢弃过期渲染。
- **限制**：除编辑页防抖外，长任务（批量增强、压缩、转换、OCR）没有用户可见的“取消”按钮；任务会执行到完成，页面关闭后回调仍可能触发但不会崩溃（引用已捕获对象）。

## 11. 离线边界

- 无网络代码：工程源代码中不含 `URLSession`、`Network`、`WKWebView`、`SFSafariViewController` 或任何 `http(s)` 请求（仅 OOXML 命名空间字符串与 plist DTD 声明包含 URL 文本）。
- Vision / VisionKit / PDFKit / Core Image 均为系统框架，模型随系统提供，运行时不下载模型。
- PDF 密码保护、Office 转换、ZIP 编解码均为本机实现。
- **待验证**：应用首次运行时系统 Vision 模型是否需额外下载、低端设备上的处理时间与内存占用，需要在真机飞行模式下实际验证（详见测试报告）。

## 12. 关键设计决策与取舍

| 决策 | 原因 | 代价 |
| --- | --- | --- |
| 手写 ZIP + OOXML 读写 | 零第三方依赖、可控许可、离线 | 复杂 Office 特性（样式继承、图片、批注、公式重算）支持有限 |
| PDF 压缩采用整页重渲染 | 实现简单、体积下降明显、离线 | 文字不可选中、丢表单与链接（界面已提示） |
| 原图 / 矫正图 / 增强图分开存储 | 可撤销、可重新处理、不丢信息 | 占用存储更多，删除文档时需一并清理 |
| 打印增强不自动旋转内容 | 缺乏可靠方向检测时避免错误旋转 | 方向校正仅 EXIF + 手动 |
| Vision 文档分割优先、矩形检测回退 | iOS 15 系统能力，精度较好 | 低对比度、弯曲纸张仍可能检测失败，需手动四角 |
