import Foundation
import UIKit

/// 本地文档库：所有文件都保存在应用沙盒 Documents/Library 下，不联网、不收集数据。
final class DocumentStore: ObservableObject {
    @Published private(set) var documents: [ScanDocument] = []
    @Published private(set) var exports: [ExportFile] = []
    @Published var lastErrorMessage: String?

    let libraryRoot: URL

    private var indexURL: URL { libraryRoot.appendingPathComponent("index.json", isDirectory: false) }
    private let fileManager = FileManager.default

    init() {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        libraryRoot = docs.appendingPathComponent("Library", isDirectory: true)
        ensureDirectories()
        load()
    }

    // MARK: - 目录

    private func ensureDirectories() {
        let dirs = [
            libraryRoot,
            libraryRoot.appendingPathComponent("Exports", isDirectory: true),
            libraryRoot.appendingPathComponent("Imports", isDirectory: true),
            libraryRoot.appendingPathComponent("Temp", isDirectory: true)
        ]
        for dir in dirs {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    func documentDirectory(_ id: UUID) -> URL {
        let dir = libraryRoot.appendingPathComponent(id.uuidString, isDirectory: true)
        for sub in ["originals", "corrected", "enhanced", "exports"] {
            try? fileManager.createDirectory(at: dir.appendingPathComponent(sub, isDirectory: true),
                                             withIntermediateDirectories: true)
        }
        return dir
    }

    // MARK: - 索引

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let index = try? decoder.decode(LibraryIndex.self, from: data) {
            documents = index.documents
            exports = index.exports
        }
    }

    func saveIndex() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let index = LibraryIndex(documents: documents, exports: exports)
        do {
            let data = try encoder.encode(index)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            lastErrorMessage = "保存文件索引失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 路径

    func absoluteURL(for relativePath: String) -> URL {
        libraryRoot.appendingPathComponent(relativePath)
    }

    func relativePath(for absoluteURL: URL) -> String {
        let root = libraryRoot.standardizedFileURL.path
        let path = absoluteURL.standardizedFileURL.path
        if path.hasPrefix(root + "/") {
            return String(path.dropFirst(root.count + 1))
        }
        return absoluteURL.lastPathComponent
    }

    // MARK: - 图片读写

    @discardableResult
    func saveJPEG(_ image: UIImage, docID: UUID, folder: String, fileName: String, quality: CGFloat = 0.95) -> String? {
        let dir = documentDirectory(docID).appendingPathComponent(folder, isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName)
        guard let data = image.jpegData(compressionQuality: quality) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return relativePath(for: url)
        } catch {
            lastErrorMessage = "保存图片失败：\(error.localizedDescription)"
            return nil
        }
    }

    @discardableResult
    func saveData(_ data: Data, relativePath: String) -> Bool {
        let url = absoluteURL(for: relativePath)
        do {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            lastErrorMessage = "保存文件失败：\(error.localizedDescription)"
            return false
        }
    }

    func loadImage(relativePath: String) -> UIImage? {
        let url = absoluteURL(for: relativePath)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func removeFile(relativePath: String) {
        try? fileManager.removeItem(at: absoluteURL(for: relativePath))
    }

    // MARK: - 文档操作

    @discardableResult
    func createDocument(name: String) -> ScanDocument {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let doc = ScanDocument(name: trimmed.isEmpty ? Self.defaultDocumentName() : trimmed)
        _ = documentDirectory(doc.id)
        documents.insert(doc, at: 0)
        saveIndex()
        return doc
    }

    static func defaultDocumentName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return "扫描件 " + formatter.string(from: Date())
    }

    func document(withID id: UUID) -> ScanDocument? {
        documents.first { $0.id == id }
    }

    func updateDocument(_ doc: ScanDocument) {
        guard let idx = documents.firstIndex(where: { $0.id == doc.id }) else { return }
        var updated = doc
        updated.updatedAt = Date()
        documents[idx] = updated
        saveIndex()
    }

    func mutateDocument(id: UUID, _ mutate: (inout ScanDocument) -> Void) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        mutate(&documents[idx])
        documents[idx].updatedAt = Date()
        if documents[idx].pages.isEmpty {
            documents.remove(at: idx)
            try? fileManager.removeItem(at: libraryRoot.appendingPathComponent(id.uuidString))
        }
        saveIndex()
    }

    func renameDocument(id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutateDocument(id: id) { $0.name = trimmed }
    }

    func deleteDocument(id: UUID) {
        documents.removeAll { $0.id == id }
        try? fileManager.removeItem(at: libraryRoot.appendingPathComponent(id.uuidString, isDirectory: true))
        saveIndex()
    }

    func duplicateDocument(id: UUID) {
        guard let source = document(withID: id) else { return }
        var copy = source
        copy.id = UUID()
        copy.name = source.name + " 副本"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        let srcDir = libraryRoot.appendingPathComponent(id.uuidString)
        let dstDir = documentDirectory(copy.id)
        try? fileManager.removeItem(at: dstDir)
        try? fileManager.copyItem(at: srcDir, to: dstDir)
        func rebase(_ path: String) -> String {
            return path.replacingOccurrences(of: id.uuidString, with: copy.id.uuidString)
        }
        copy.pages = source.pages.map { page in
            var p = page
            p.rawOriginalFile = rebase(page.rawOriginalFile)
            p.correctedFile = page.correctedFile.map(rebase)
            p.enhancedFile = page.enhancedFile.map(rebase)
            return p
        }
        documents.insert(copy, at: 0)
        saveIndex()
    }

    // MARK: - 导出文件

    @discardableResult
    func addExport(from temporaryURL: URL, name: String, kind: ExportKind) -> ExportFile? {
        let safeName = sanitizeFileName(name)
        let dir = libraryRoot.appendingPathComponent("Exports", isDirectory: true)
        let id = UUID()
        let target = dir.appendingPathComponent(id.uuidString + "_" + safeName)
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: target.path) {
                try fileManager.removeItem(at: target)
            }
            try fileManager.copyItem(at: temporaryURL, to: target)
            let attrs = try fileManager.attributesOfItem(atPath: target.path)
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            let export = ExportFile(id: id, name: safeName, relativePath: relativePath(for: target), kind: kind, byteSize: size)
            exports.insert(export, at: 0)
            saveIndex()
            return export
        } catch {
            lastErrorMessage = "保存导出文件失败：\(error.localizedDescription)"
            return nil
        }
    }

    @discardableResult
    func addExport(relativeSourcePath: String, name: String, kind: ExportKind) -> ExportFile? {
        let source = absoluteURL(for: relativeSourcePath)
        return addExport(from: source, name: name, kind: kind)
    }

    func deleteExport(id: UUID) {
        guard let idx = exports.firstIndex(where: { $0.id == id }) else { return }
        let export = exports[idx]
        try? fileManager.removeItem(at: absoluteURL(for: export.relativePath))
        exports.remove(at: idx)
        saveIndex()
    }

    // MARK: - 外部文件导入

    /// 复制外部文件到本地库，返回本地 URL。自动处理安全作用域资源。
    func importExternalFile(from url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let importsDir = libraryRoot.appendingPathComponent("Imports", isDirectory: true)
        try fileManager.createDirectory(at: importsDir, withIntermediateDirectories: true)
        let safe = sanitizeFileName(url.lastPathComponent)
        let target = importsDir.appendingPathComponent(UUID().uuidString + "_" + safe)
        if fileManager.fileExists(atPath: target.path) {
            try fileManager.removeItem(at: target)
        }
        try fileManager.copyItem(at: url, to: target)
        return target
    }

    func makeTemporaryURL(name: String, ext: String) -> URL {
        let tempDir = libraryRoot.appendingPathComponent("Temp", isDirectory: true)
        try? fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let safe = sanitizeFileName(name)
        let base = safe.isEmpty ? "output" : safe
        return tempDir.appendingPathComponent(UUID().uuidString + "_" + base + "." + ext)
    }

    func cleanTemporaryFiles() {
        let tempDir = libraryRoot.appendingPathComponent("Temp", isDirectory: true)
        if let items = try? fileManager.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil) {
            for item in items {
                try? fileManager.removeItem(at: item)
            }
        }
    }

    func sanitizeFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_")
        return String(cleaned.prefix(120))
    }
}
