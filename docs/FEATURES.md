# 功能清单与源代码对照

> 说明：本清单描述的是**已写入源代码工程**的功能。由于当前交付环境为 Windows（无 Xcode / Swift 工具链），所有功能**尚未经过编译与真机运行验证**，详见 [TEST_PLAN_AND_REPORT.md](TEST_PLAN_AND_REPORT.md) 与 [PRIVACY_AND_LIMITATIONS.md](PRIVACY_AND_LIMITATIONS.md)。

应用名称：**LXTsoft全能扫描**　平台：iPhone（仅竖屏）　最低系统：iOS 15.0　界面语言：简体中文

## 1. 主导航（五个主入口）

| 入口 | 根视图 | 源文件 |
| --- | --- | --- |
| 首页 | `HomeView` | `LXTsoftScan/Views/Home/HomeView.swift` |
| 文件扫描 | `ScanTabView` | `LXTsoftScan/Views/Scan/ScanTabView.swift` |
| 一键打印增强 | `PrintEnhanceView` | `LXTsoftScan/Views/Enhance/PrintEnhanceView.swift` |
| PDF工具 | `PDFToolsView` | `LXTsoftScan/Views/PDF/PDFToolsView.swift` |
| 我的文件 | `FilesView` | `LXTsoftScan/Views/Files/FilesView.swift` |

标签栏与根视图装配位于 `LXTsoftScan/App/RootView.swift`，应用入口位于 `LXTsoftScan/App/LXTsoftScanApp.swift`。

---

## 2. 首页（`HomeView`）

- 顶部品牌卡片与“离线本机处理、不上传文件”的隐私说明。
- 快捷入口：文件扫描、一键打印增强、PDF 工具箱、格式转换（`NavigationLink` 进入 `ConvertView`）。
- 最近文档列表：显示最近的扫描文档，点击可进入文档详情；无文档时显示空状态。

## 3. 文件扫描（`ScanTabView` → `EditPageView` / `CornerEditorView`）

### 3.1 采集（`ScanTabView`）
- **拍照扫描**：调用系统 `VNDocumentCameraViewController`（VisionKit）连续拍摄多页；模拟器或无相机设备提示改用相册导入。
- **从相册导入**：基于系统 `PHPickerViewController`（`PhotoPicker`，位于 `Views/Components/Components.swift`），可一次选择多张，无需相册完全访问权限。
- 每张图片处理流程：EXIF 方向规范化 → Vision 自动检测文档四角 → `CIPerspectiveCorrection` 透视矫正 → “专业增强”生成预览。
- 多页连续扫描：同一“当前文档”内可继续拍照 / 继续导入，页面以缩略图网格展示；每页保存后自动写入“我的文件”。

### 3.2 单页编辑与增强（`EditPageView`）
- **原图 / 增强后对比**：支持“拖动分割线”“左右并排”“仅看结果”三种模式，两侧同步缩放与平移查看同一区域。
- **扫描模式**：原图（仅旋转）、专业增强、增强彩色、灰度、高对比黑白。
- **精细调节**：自动白平衡开关；去阴影、背景清理、亮度、对比度、饱和度、伽马、降噪、锐化滑块。
- **操作**：顺时针旋转 90°、裁剪矫正（重新进入四角编辑）、重置参数。
- **保存**：增强结果另存为 `enhanced` 文件；原始文件 `rawOriginalFile` 永不覆盖；“重置”或切换模式只会重新生成增强图。
- 预览渲染带 0.14 秒防抖与令牌校验（`DispatchWorkItem` + `renderToken`），快速拖动滑块时丢弃过期结果。

### 3.3 手动四角校正（`CornerEditorView`）
- 在图片上显示可拖动的四个角点（归一化坐标 `NormalizedPoint`）。
- 支持拖动角点、恢复自动检测结果、确认后按新四角重新透视矫正。
- 确认后更新 `correctedFile`，清除旧的 `enhancedFile` 并删除旧文件，原始文件保持不变。

### 3.4 导出 PDF（`ExportPDFSheet` / `PrintLayoutEditor`）
- 选择纸张（A4 / Letter / A3 / A5 / B5）、方向（纵向 / 横向）、缩放方式（适合页面 / 填满页面）、页边距、JPEG 质量。
- 每页使用当前增强结果（无增强结果时退回矫正图或原图）生成多页 PDF，保存到“我的文件 → 导出文件”。
- 导出完成后 `ExportResultView` 提供预览（PDFKit）与系统分享（`UIActivityViewController`）。

## 4. 一键打印增强（`PrintEnhanceView`）

从相册批量选择文档 / 证件照片后：
1. **识别文档边界**：`VNDetectDocumentSegmentationRequest`（失败时回退 `VNDetectRectanglesRequest`）。
2. **透视矫正与裁切**：置信度 ≥ 0.45 且四边形面积占比在 5%–98.5% 之间时执行 `CIPerspectiveCorrection`；否则保留规范化后的原图，避免误裁。
3. **方向校正**：EXIF 方向规范化；纸张方向可手动选择纵向 / 横向。**当前未实现自动 90°/180° 内容方向检测**，手动旋转请在“文件扫描 → 编辑与增强”中完成。
4. **阴影 / 背景处理、文字与线条可读性增强**：复用 `ImageProcessingService.enhance`，提供原图 / 专业增强 / 增强彩色 / 灰度 / 黑白五种模式，切换模式后实时重建缩略图（先缩到 900px 再做边缘检测与增强，加快预览）。
5. **纸张尺寸与页面适配**：A4（默认）/ Letter / A3 / A5 / B5；纵向 / 横向；适合页面 / 填满页面；页边距；JPEG 质量。
6. **预览后导出**：缩略图为“自动裁边 + 当前增强模式”预览；可导出按纸张排版的 PDF，或仅导出增强后的 JPG 图片（按原始分辨率处理，质量 0.94），均保存到“我的文件 → 导出文件”。

## 5. PDF 工具（`Views/PDF/`）

| 工具 | 源文件 | 功能摘要 |
| --- | --- | --- |
| 图片转 PDF | `ImagesToPDFView.swift` | 多张图片按顺序生成多页 PDF；可选增强滤镜（原图/专业增强/增强彩色/灰度/黑白）；纸张、方向、适合/填满、页边距、JPEG 质量 |
| 合并 PDF | `MergePDFView.swift` | 一次或多次选择多个 PDF，调整顺序后合并 |
| 拆分 PDF | `SplitPDFView.swift` | 每页拆为独立 PDF，或按 `1-3,5,8-10` 页码范围拆分；实时预览将生成的文件名 |
| 页面管理 | `OrganizePDFView.swift` | 调整顺序、每页顺时针旋转 90°、删除页面，按当前顺序与角度另存新 PDF |
| 压缩 PDF | `CompressPDFView.swift` | 小体积 / 均衡 / 高画质三档（整页重渲染 + 重编码）；展示压缩前后体积；体积未减小会提示 |
| PDF 密码保护 | `ProtectPDFView.swift` | 设置打开密码（必填）与所有者密码（可选）；使用 PDFKit 标准加密写出 |
| 格式转换 | 见第 6 节 | 从 PDF 工具箱或首页进入 `ConvertView` |

公共实现：`PDFService.swift`（合并 / 重建 / 拆分 / 范围解析 / 压缩 / 加密）、`PDFToolsView.swift`（`LocalPDFFile`、`PDFImportHelper`、`ExportsResultSheet`、`SelectedPDFCard`、`PrimaryActionButton`）。

各工具处理前的文件选择通过 `.fileImporter` 完成，导入的副本位于应用沙盒 `Library/Imports`，原 PDF 文件不会被修改。

## 6. 格式转换（`ConvertView` + `Converters/`）

`ConversionKind` 定义四种转换，全部在本机离线完成，不依赖第三方库：

| 转换 | 输出 | 实现 |
| --- | --- | --- |
| PDF 转 Word | 可编辑 `.docx` | `ConversionService.convertPDFToDOCX` + `DOCXWriter` |
| PDF 转 Excel | 可编辑 `.xlsx` | `ConversionService.convertPDFToXLSX` + `XLSXWriter` |
| Word 转 PDF | `.pdf` | `ConversionService.convertDOCXToPDF` + `DOCXReader` + `OfficeToPDFRenderer` |
| Excel 转 PDF | `.pdf` | `ConversionService.convertXLSXToPDF` + `XLSXReader` + `OfficeToPDFRenderer` |

要点：
- **PDF → Word**：有文字层的 PDF 直接提取文本对象（字体、字号、坐标），否则调用本地 Vision OCR（简体中文 / 繁体中文 / 英文）；按坐标重建段落、标题与表格结构，写入真正的 Word 段落与表格（`w:tbl`），不是整页图片。
- **PDF → Excel**：每页一个工作表；通过列聚类识别规整表格并按行列写入真实单元格；数字写为数值类型；以 `=` 开头的内容按公式写入；OCR 低置信度（< 0.72）单元格以黄色背景标记，并在结果中报告数量。
- **Word → PDF**：解析 `document.xml` 的段落、标题、加粗/斜体、对齐与表格，内置排版引擎按 A4 纵向自动分页输出。**文档内嵌图片当前不还原到 PDF。**
- **Excel → PDF**：解析 `workbook.xml` / `sharedStrings.xml` / 各工作表，按 A4 横向输出，每个工作表从新页开始，长表格自动分页并重复表头；公式按缓存值显示，不重新计算。
- 转换完成后 `ConversionResultSheet` 展示输出文件、转换摘要、警告列表与注意事项，可预览与分享；原文件保留不动。

**未实现、因此不宣称支持**：图片 → DOCX/XLSX、DOCX ↔ XLSX、XLS/PPT 等旧格式、PDF → PPT。

## 7. 我的文件（`FilesView`）

- 顶部分段切换：**扫描文档** / **导出文件**。
- 扫描文档列表 → 文档详情（`DocumentDetailView`）：
  - 页面缩略图网格，点击进入 `EditPageView`。
  - 文档操作：重命名（最多 120 字符）、创建副本（完整复制页面与图片文件并重映射路径）、导出 PDF / 打印排版、删除文档（二次确认，同时删除该文档的原始图、矫正图、增强图与内部导出）。
- 导出文件列表（PDF / DOCX / XLSX / JPG）：
  - 点击预览：PDF 使用 PDFKit，其余使用 QuickLook（`FilePreviewView`）。
  - 分享（系统分享面板）、删除（二次确认）。

## 8. 通用组件（`Views/Components/Components.swift`）

- `PhotoPicker`：PHPicker 封装；`DocumentCameraView`：VisionKit 文档相机封装。
- `FilePreviewView` / `PDFKitView` / `QuickLookPreview`：预览。
- `ShareSheet`：系统分享。
- `LoadingOverlay` / `.loadingOverlay(_:title:)`：处理中遮罩与进度文案。
- `ErrorBanner`、`EmptyStateView`、`SectionCard`、`TagChip`、`ThumbnailTile`、`ThumbnailLoader`、`ThumbnailCache`。
- `BackgroundRunner.run(_:completion:)`：后台执行并在主线程回调。

## 9. 模型与存储入口

- `Models/Models.swift`：`NormalizedPoint`、`ScanFilter`、`EnhancementParameters`、`ScannedPage`、`ScanDocument`、`ExportKind`、`ExportFile`、`LibraryIndex`、`PaperSize`、`PageFitMode`、`PageOrientation`、`PrintLayout`、`PDFCompressionQuality`。
- `Services/DocumentStore.swift`：沙盒目录管理、索引读写、文件增删、导入与临时文件。
