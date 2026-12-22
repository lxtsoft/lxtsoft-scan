#!/usr/bin/env python3
"""Lightweight static sanity checks for the LXTsoftScan Swift sources.

This is NOT a compiler. It catches common mistakes that can be detected
without a Swift toolchain:
  1. unbalanced braces / parentheses / brackets (strings and comments skipped)
  2. duplicate top-level type declarations across files
  3. references to custom Project types / static members that do not exist
  4. usage of a few iOS 16+ / iOS 17+ only SwiftUI APIs
  5. two-parameter .onChange(of:) closures (iOS 17+ signature)

Usage:
    python scripts/static_check.py
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "LXTsoftScan")

# Apple / system types that may appear in the sources. Not exhaustive; only
# used to reduce noise when checking project-defined type references.
SYSTEM_TYPES = set("""
SwiftUI UIKit Foundation CoreGraphics CoreImage Vision VisionKit PDFKit QuickLook PhotosUI
UniformTypeIdentifiers Compression AVFoundation Combine ObjectiveC XCTest
View Text Image Button Label VStack HStack ZStack LazyVStack LazyHStack ScrollView
LazyVGrid VStack VGrid GridItem Spacer Divider Group AnyView EmptyView ForEach
NavigationView NavigationLink NavigationStack TabView Section Form List ScrollViewReader
Binding State StateObject ObservedObject EnvironmentObject Environment Published
ObservableObject Identifiable Equatable Hashable Codable Decodable Encodable
CaseIterable Comparable Error LocalizedError Result Optional Array Dictionary Set
String Int Int64 Double Float CGFloat Bool UUID Date URL Data URLRequest
CGPoint CGRect CGSize CGImage CIContext CIImage CIFilter CIFilterBuiltins
UIColor UIImage UIImageView UIViewController UIView UIViewControllerRepresentable
UIViewRepresentable Coordinator Context UIApplication UIActivityViewController
UIGraphicsPDFRenderer UIGraphicsImageRenderer UIImagePickerController
PHPickerViewController PHPickerConfiguration PHPickerResult
VNDocumentCameraViewController VNDocumentCameraScan VNDocumentCameraViewControllerDelegate
VNDetectDocumentSegmentationRequest VNDetectRectanglesRequest VNImageRequestHandler
VNRecognizeTextRequest VNRecognizedTextObservation VNRecognizedText
PDFDocument PDFPage PDFSelection PDFView PDFDocumentWriteOption
QLPreviewController QLPreviewControllerDataSource QLPreviewItem
UTType XMLParser XMLParserDelegate FileManager FileHandle Data
DispatchQueue DispatchGroup DispatchSemaphore
ByteCountFormatter DateFormatter NumberFormatter ISO8601DateFormatter
Locale Calendar TimeZone Bundle ProcessInfo
Formatter JSONEncoder JSONDecoder PropertyListEncoder PropertyListDecoder
CharacterSet IndexSet Range ClosedRange AnyHashable AnyCancellable
Timer NotificationCenter UserDefaults
Binding RoundedRectangle Rectangle Circle Capsule Ellipse Path Shape
Color LinearGradient AngularGradient RadialGradient Gradient
Font EdgeInsets Alignment HorizontalAlignment VerticalAlignment
Animation Transaction Gesture TapGesture DragGesture LongPressGesture
GeometryReader GeometryProxy CoordinateSpace Namespace
ToolbarItem ToolbarItemGroup NavigationBarItem TitleDisplayMode
TextField SecureField TextEditor Toggle Slider Stepper Picker DatePicker
ProgressView ActivityIndicator ShareLink
ImageRenderer
XCTestCase
""".split())

BAD_API_PATTERNS = [
    (r"\bNavigationStack\b", "NavigationStack 需要 iOS 16+，请改用 NavigationView"),
    (r"\bNavigationSplitView\b", "NavigationSplitView 需要 iOS 16+"),
    (r"\bPhotosPicker\b", "PhotosPicker 需要 iOS 16+，请使用项目内 PhotoPicker"),
    (r"\bShareLink\b", "ShareLink 需要 iOS 16+，请使用 ShareSheet"),
    (r"\bLabeledContent\b", "LabeledContent 需要 iOS 16+"),
    (r"\.presentationDetents\b", ".presentationDetents 需要 iOS 16+"),
    (r"\.presentationDragIndicator\b", ".presentationDragIndicator 需要 iOS 16+"),
    (r"\.presentationCornerRadius\b", ".presentationCornerRadius 需要 iOS 16.4+"),
    (r"\.scrollContentBackground\b", ".scrollContentBackground 需要 iOS 16+"),
    (r"\.toolbarBackground\b", ".toolbarBackground 需要 iOS 16+"),
    (r"\.fontWeight\b", ".fontWeight 需要 iOS 16+（改用 .font(.body.weight(.semibold)) 或 .bold()）"),
    (r"\.foregroundStyle\b", ".foregroundStyle 单参数版本需要 iOS 17+ 才完全稳定，建议改用 .foregroundColor"),
    (r"\bContentUnavailableView\b", "ContentUnavailableView 需要 iOS 17+"),
    (r"\bGrid\s*\{", "Grid 需要 iOS 16+（项目使用 LazyVGrid / VStack+HStack）"),
    (r"\bGridRow\b", "GridRow 需要 iOS 16+"),
    (r"\bCharts?\b", "Swift Charts 需要 iOS 16+"),
    (r"\.scrollDismissesKeyboard\b", ".scrollDismissesKeyboard 需要 iOS 16+"),
    (r"\.toolbarRole\b", ".toolbarRole 需要 iOS 16+"),
    (r"\.navigationDestination\b", ".navigationDestination 需要 iOS 16+"),
    (r"\.bold\(\)\s*\.\s*italic\(\)", None),  # always fine
]


def strip_code(text):
    """Remove comments and string literals, keeping newlines and structure."""
    out = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if c == "/" and nxt == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if c == "/" and nxt == "*":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    if text[i] == "\n":
                        out.append("\n")
                    i += 1
            continue
        if c == '"':
            # Multiline string?
            if text[i:i + 3] == '"""':
                end = text.find('"""', i + 3)
                if end == -1:
                    end = n - 3
                out.append('""')
                out.extend("\n" for ch in text[i:end] if ch == "\n")
                i = end + 3
                continue
            i += 1
            while i < n and text[i] != '"':
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == "\n":
                    break
                i += 1
            i += 1
            out.append('""')
            continue
        out.append(c)
        i += 1
    return "".join(out)


def line_of(text, pos):
    return text.count("\n", 0, pos) + 1


def check_balance(path, raw, code):
    pairs = {"{": "}", "(": ")", "[": "]"}
    closing = {v: k for k, v in pairs.items()}
    stack = []
    errors = []
    for idx, c in enumerate(code):
        if c in pairs:
            stack.append((c, idx))
        elif c in closing:
            if not stack or stack[-1][0] != closing[c]:
                errors.append("{}:{} 多余的 '{}'".format(path, line_of(code, idx), c))
            else:
                stack.pop()
    for c, idx in stack:
        errors.append("{}:{} 未闭合的 '{}'".format(path, line_of(code, idx), c))
    return errors


def main():
    swift_files = []
    for base, _, files in os.walk(SRC):
        for f in sorted(files):
            if f.endswith(".swift"):
                swift_files.append(os.path.join(base, f))
    swift_files.sort()

    contents = {}
    codes = {}
    errors = []
    warnings = []

    decl_re = re.compile(r"\b(?:struct|class|enum|protocol|actor)\s+([A-Z][A-Za-z0-9_]*)")
    toplevel_re = re.compile(
        r"^(?:(?:public|private|fileprivate|internal|final|indirect|@\w+(?:\([^)]*\))?)\s+)*"
        r"(?:struct|class|enum|protocol|actor)\s+([A-Z][A-Za-z0-9_]*)",
        re.MULTILINE,
    )

    toplevel_decls = {}
    all_decls = set()
    for path in swift_files:
        rel = os.path.relpath(path, ROOT)
        with open(path, "r", encoding="utf-8") as f:
            raw = f.read()
        contents[rel] = raw
        code = strip_code(raw)
        codes[rel] = code

        for e in check_balance(rel, raw, code):
            errors.append(e)

        for m in toplevel_re.finditer(code):
            name = m.group(1)
            toplevel_decls.setdefault(name, []).append(rel)
        for m in decl_re.finditer(code):
            all_decls.add(m.group(1))

        for pat, msg in BAD_API_PATTERNS:
            if not msg:
                continue
            for m in re.finditer(pat, code):
                warnings.append("{}:{} {}（代码：{}）".format(
                    rel, line_of(code, m.start()), msg,
                    raw.splitlines()[line_of(code, m.start()) - 1].strip()[:90]))

        # Two-parameter onChange closure detection (iOS 17+ signature)
        for m in re.finditer(r"\.onChange\(of:\s*[^)]*\)\s*\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*,\s*[A-Za-z_][A-Za-z0-9_]*\s+in", code):
            warnings.append("{}:{} .onChange(of:) 使用了 iOS 17 的双参数闭包".format(
                rel, line_of(code, m.start())))

    for name, files in sorted(toplevel_decls.items()):
        if len(files) > 1:
            # private types with the same name in different files are legal in Swift only
            # if they are fileprivate/private; report for manual review.
            errors.append("顶层类型重名: {} -> {}".format(name, ", ".join(files)))

    # Check static member references on project service/helper types
    static_members = {}
    for rel, code in codes.items():
        for m in re.finditer(r"\b(?:enum|struct|final class|class)\s+([A-Z][A-Za-z0-9_]*)[^{]*\{", code):
            type_name = m.group(1)
            # naive brace matching to extract body
            start = m.end() - 1
            depth = 0
            body_start = m.end()
            j = start
            while j < len(code):
                if code[j] == "{":
                    depth += 1
                elif code[j] == "}":
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            body = code[body_start:j]
            # top-level static members in the body (approximate: search all)
            for sm in re.finditer(r"\bstatic\s+(?:var|func|let)\s+([A-Za-z_][A-Za-z0-9_]*)", body):
                static_members.setdefault(type_name, set()).add(sm.group(1))
            # instance members for structs used as namespaces too
            for sm in re.finditer(r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:public |private |fileprivate |internal )?(?:mutating\s+|static\s+)?(?:func|var|let)\s+([A-Za-z_][A-Za-z0-9_]*)", body, re.MULTILINE):
                static_members.setdefault(type_name, set()).add(sm.group(1))

    namespace_types = {
        "ImageProcessingService", "PDFService", "PrintLayoutService", "OCRService",
        "ConversionService", "PDFImportHelper", "PageImageService", "ThumbnailCache",
        "DocumentCameraView", "BackgroundRunner", "DocumentStore", "PrintLayout",
    }
    for rel, code in codes.items():
        for m in re.finditer(r"\b([A-Z][A-Za-z0-9_]*)\.([a-z][A-Za-z0-9_]*)", code):
            tname, member = m.group(1), m.group(2)
            if tname in namespace_types:
                members = static_members.get(tname, set())
                if members and member not in members:
                    # extensions (e.g. DocumentCameraView.isCameraAvailable is static var in body) already covered
                    warnings.append("{}:{} {} . {} 未在声明中找到".format(
                        rel, line_of(code, m.start()), tname, member))

    # Check custom type references: identifiers that look like project types
    project_types = set(toplevel_decls.keys()) | all_decls
    # Build candidate PascalCase identifiers used as types; ignore system types.
    used = {}
    for rel, code in codes.items():
        for m in re.finditer(r"\b([A-Z][A-Za-z0-9_]{2,})\b", code):
            name = m.group(1)
            used.setdefault(name, set()).add(rel)

    unknown = []
    for name, files in sorted(used.items()):
        if name in project_types or name in SYSTEM_TYPES:
            continue
        # skip all-caps constants and common Swift generic/sugar names
        if name.isupper():
            continue
        unknown.append((name, sorted(files)))

    print("Swift 文件数: {}".format(len(swift_files)))
    print("项目内类型数: {}".format(len(project_types)))
    print("")
    if errors:
        print("== 错误 ==")
        for e in errors:
            print("  [E] " + e)
    else:
        print("== 括号配对 / 顶层类型重名: 通过 ==")
    print("")
    if warnings:
        print("== 警告（需人工确认）==")
        for w in warnings:
            print("  [W] " + w)
    else:
        print("== 可用性 / 静态成员检查: 无警告 ==")
    print("")
    if unknown:
        print("== 未识别的 PascalCase 标识符（可能为系统类型，请人工确认）==")
        for name, files in unknown:
            print("  [?] {} <- {}".format(name, ", ".join(files)))
    else:
        print("== 未识别标识符: 无 ==")

    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
