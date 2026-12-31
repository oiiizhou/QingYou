import AppKit
import PDFKit
import Combine

enum PDFStudioMode: String {
    case compress, organize, images, text
    var title: String { switch self { case .compress: return "压缩 PDF"; case .organize: return "整理 PDF 页面"; case .images: return "PDF 导出图片"; case .text: return "提取 PDF 文字" } }
    var symbol: String { switch self { case .compress: return "arrow.down.doc"; case .organize: return "square.grid.2x2"; case .images: return "photo"; case .text: return "text.viewfinder" } }
}

final class PDFStudioModel: ObservableObject, UtilitySession {
    let mode: PDFStudioMode
    let source: URL
    let directory: URL
    let work = LocalWorkState()
    @Published var compression: PDFCompression = .screen { didSet { if !useLimit { refresh() } } }
    @Published var useLimit = false { didSet { if useLimit != oldValue { refresh() } } }
    @Published var limit = SizeLimit(value: "2", unit: .mb) { didSet { if useLimit && limit != oldValue { refresh() } } }
    @Published var allowRaster = false { didSet { if useLimit && allowRaster != oldValue { refresh() } } }
    @Published private(set) var compressionStatus = ""
    @Published private(set) var rasterized = false
    @Published var pages: [PDFPageChoice] = []
    @Published var selected: UUID?
    @Published var range = "" { didSet { if !loading && oldValue != range { refresh() } } }
    @Published var format: PDFImageFormat = .png
    @Published var dpi = 144.0
    @Published var recognizeScans = true
    @Published private(set) var original: PDFDocument?
    @Published private(set) var preview: PDFDocument?
    @Published private(set) var previewText = ""
    @Published private(set) var originalBytes: Int64 = 0
    @Published private(set) var compressedBytes = 0
    @Published private(set) var loading = true
    @Published private(set) var preparing = false
    @Published private(set) var message: String?
    @Published private(set) var pageCount = 0
    @Published private(set) var inserting = false
    private struct PageEdit {
        let pages: [PDFPageChoice]
        let selected: UUID?
    }
    @Published private var edits: [PageEdit] = []
    private var compressedData: Data?
    private let queue = DispatchQueue(label: "io.github.qingyou.pdf-studio", qos: .userInitiated)
    private var cancellation = WorkCancellation()
    private var generation = UUID()

    init(mode: PDFStudioMode, source: URL, directory: URL) {
        self.mode = mode; self.source = source; self.directory = directory
        let initial = cancellation
        queue.async { [weak self] in
            let result = Result { () throws -> (PDFDocument, [PDFPageChoice], Int64) in
                let document = try PDFOperations.read(source)
                let pages = mode == .organize ? try PDFStudioOperations.pageChoices(source, document: document, cancellation: initial) : []
                let bytes = ((try FileManager.default.attributesOfItem(atPath: source.path))[.size] as? NSNumber)?.int64Value ?? 0
                return (document, pages, bytes)
            }
            DispatchQueue.main.async {
                guard let self, self.cancellation === initial, (try? initial.check()) != nil else { return }
                switch result {
                case .success(let value):
                    self.original = value.0; self.pages = value.1; self.originalBytes = value.2
                    self.pageCount = value.0.pageCount; self.range = "1-\(value.0.pageCount)"; self.selected = value.1.first?.id
                    self.loading = false; self.refresh(immediate: true)
                case .failure(let error): self.loading = false; self.message = error.localizedDescription
                }
            }
        }
    }
    var canExport: Bool {
        guard !loading, !preparing, !work.isWorking, message == nil, preview != nil else { return false }
        guard mode == .compress else { return true }
        guard let compressedData else { return false }
        return !useLimit || compressedData.count <= (limit.bytes ?? 0)
    }
    var sizeNote: String {
        if useLimit && mode == .compress {
            if message != nil { return "尚未达标，不会写入超限文件。" }
            if preparing || loading { return compressionStatus.isEmpty ? "正在检查文件大小…" : compressionStatus }
            return compressionStatus
        }
        guard compressedBytes > 0 else { return message == nil ? "正在计算实际体积…" : "无法计算优化后的大小。" }
        if Int64(compressedBytes) >= originalBytes { return "这份文档没有变小，可以更换优化方式，或保留原件。" }
        let saved = 100 * (1 - Double(compressedBytes) / Double(max(1, originalBytes)))
        return String(format: "体积减少 %.1f%%，原有文字与矢量保留。", saved)
    }
    func refresh(immediate: Bool = false) {
        guard !loading, !inserting, !work.isWorking, original != nil else { return }
        cancellation.cancel(); cancellation = WorkCancellation(); let token = cancellation
        generation = UUID(); let id = generation
        let source = source, mode = mode, compression = compression, choices = pages, range = range
        let target = useLimit && mode == .compress ? limit : nil
        let allowRaster = allowRaster
        preparing = true; message = nil; work.message = nil
        if mode == .compress { preview = nil; compressionStatus = ""; rasterized = false }
        previewText = ""; compressedBytes = 0; compressedData = nil
        queue.asyncAfter(deadline: .now() + (immediate ? 0 : (target == nil ? 0.12 : 0.38))) { [weak self] in
            let result = Result { () throws -> (PDFDocument?, PDFSizeResult?, String) in
                try token.check()
                switch mode {
                case .compress:
                    let output: PDFSizeResult
                    if let target {
                        output = try PDFStudioOperations.limitedPDF(source, limit: target.validated(),
                            allowRaster: allowRaster, cancellation: token) { [weak self] status in
                            DispatchQueue.main.async { [weak self] in
                                guard let self, self.generation == id, self.preparing else { return }
                                self.compressionStatus = status
                            }
                        }
                    } else {
                        let data = try PDFStudioOperations.compressed(source, mode: compression, cancellation: token)
                        output = PDFSizeResult(data: data, rasterized: false, note: "")
                    }
                    try token.check()
                    return (PDFDocument(data: output.data), output, "")
                case .organize: return (try PDFStudioOperations.organized(choices, cancellation: token), nil, "")
                case .images, .text:
                    let document = try PDFOperations.read(source)
                    let indexes = try PDFOperations.pages(range, count: document.pageCount)
                    let extracted = try PDFOperations.extract(document, pages: indexes)
                    var text = ""
                    if mode == .text {
                        // 只在屏幕上展示开头，导出仍处理完整范围。
                        for index in indexes {
                            try token.check()
                            guard let page = document.page(at: index)?.string, !page.isEmpty else { continue }
                            if !text.isEmpty { text += "\n\n" }
                            text += page.prefix(12_000)
                            if text.utf8.count >= 12_000 { text += "\n…（仅预览部分内容）"; break }
                        }
                    }
                    return (extracted, nil, text)
                }
            }
            DispatchQueue.main.async {
                guard let self, self.generation == id else { return }
                self.preparing = false
                switch result {
                case .success(let value):
                    self.preview = value.0
                    self.compressedData = value.1?.data
                    self.compressedBytes = value.1?.data.count ?? 0
                    self.rasterized = value.1?.rasterized ?? false
                    self.compressionStatus = value.1?.note ?? ""
                    self.previewText = value.2
                case .failure(let error) where error is CancellationError: break
                case .failure(let error): self.message = error.localizedDescription; self.preview = nil; self.compressedData = nil
                }
            }
        }
    }
    private var editable: Bool { mode == .organize && !loading && !inserting && !work.isWorking }
    var canUndoEdit: Bool { editable && !edits.isEmpty }

    private func snapshot() {
        // 数组使用写时复制，缩略图共享；限定历史长度，关闭窗口即释放。
        if edits.count == 12 { edits.removeFirst() }
        edits.append(PageEdit(pages: pages, selected: selected))
    }
    func undoEdit() {
        guard canUndoEdit, let edit = edits.popLast() else { return }
        pages = edit.pages
        selected = edit.selected
        refresh(immediate: true)
    }
    func move(_ id: UUID, by delta: Int) {
        guard editable, let index = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(index + delta) else { return }
        guard delta != 0 else { return }
        snapshot()
        pages.swapAt(index, index + delta); refresh()
    }
    func move(from source: IndexSet, to destination: Int) {
        guard editable, !source.isEmpty, source.allSatisfy(pages.indices.contains), (0...pages.count).contains(destination) else { return }
        snapshot()
        pages.move(fromOffsets: source, toOffset: destination)
        refresh()
    }
    func move(_ id: String, to insertion: Int) {
        guard editable, let from = pages.firstIndex(where: { $0.id.uuidString == id }), (0...pages.count).contains(insertion) else { return }
        let to = insertion > from ? insertion - 1 : insertion
        guard from != to else { return }
        snapshot()
        pages.insert(pages.remove(at: from), at: to); refresh()
    }
    func rotate(_ id: UUID) {
        guard editable, let index = pages.firstIndex(where: { $0.id == id }) else { return }
        snapshot()
        selected = id
        pages[index].rotation = (pages[index].rotation + 90) % 360; refresh()
    }
    func remove(_ id: UUID) {
        guard editable, pages.count > 1, let index = pages.firstIndex(where: { $0.id == id }) else { return }
        snapshot()
        pages.remove(at: index)
        if selected == id { selected = pages[min(index, pages.count - 1)].id }
        refresh()
    }
    func insertPDF() {
        guard editable, !preparing else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.pdf]; panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true; panel.directoryURL = directory; panel.prompt = "插入页面"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        insert(panel.urls)
    }

    func insert(_ urls: [URL]) {
        guard editable, !preparing, !urls.isEmpty else { return }
        inserting = true; preparing = true; message = nil; work.message = nil
        let insertion = selected.flatMap { id in pages.firstIndex(where: { $0.id == id }) }.map { $0 + 1 } ?? pages.count
        let remaining = 5000 - pages.count
        let token = cancellation
        queue.async { [weak self] in
            let result = Result { () throws -> [PDFPageChoice] in
                var items: [PDFPageChoice] = []
                for url in urls {
                    try token.check()
                    let document = try PDFOperations.read(url)
                    guard document.pageCount <= remaining - items.count else {
                        throw FileOperationError.message("插入后超过 5000 页，请分批整理。")
                    }
                    items += try PDFStudioOperations.pageChoices(url, document: document, cancellation: token)
                }
                return items
            }
            DispatchQueue.main.async {
                guard let self, self.cancellation === token, (try? token.check()) != nil else { return }
                self.inserting = false
                switch result {
                case .success(let items):
                    self.snapshot()
                    self.pages.insert(contentsOf: items, at: insertion)
                    self.selected = items.first?.id
                    self.refresh(immediate: true)
                case .failure(let error):
                    self.preparing = false
                    self.work.message = "未插入页面。" + error.localizedDescription
                }
            }
        }
    }
    func export() {
        guard canExport else { return }
        let mode = mode, source = source, directory = directory, choices = pages, range = range
        let data = compressedData, format = format, dpi = dpi, ocr = recognizeScans
        work.start(mode.title) { token, progress in
            switch mode {
            case .compress, .organize:
                let output: Data
                if mode == .compress, let data { output = data }
                else if let value = try PDFStudioOperations.organized(choices, cancellation: token).dataRepresentation() { output = value }
                else { throw FileOperationError.message("PDF 输出失败。") }
                return try LocalOutputs.staged(in: directory, cancellation: token) { staging in
                    let temp = staging.appendingPathComponent("result.pdf"); try output.write(to: temp)
                    return [(temp, source.deletingPathExtension().lastPathComponent + (mode == .compress ? "-压缩.pdf" : "-整理.pdf"))]
                }
            case .images:
                return try PDFStudioOperations.exportImages(source, range: range, format: format, dpi: dpi, in: directory, cancellation: token, progress: progress)
            case .text:
                let text = try PDFStudioOperations.extractText(source, range: range, recognizeScans: ocr, cancellation: token, progress: progress)
                return try LocalOutputs.staged(in: directory, cancellation: token) { staging in
                    let temp = staging.appendingPathComponent("text.txt"); try Data(text.utf8).write(to: temp)
                    return [(temp, source.deletingPathExtension().lastPathComponent + "-文字.txt")]
                }
            }
        }
    }
    func stopPreview() { cancellation.cancel(); generation = UUID() }
}
