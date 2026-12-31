import SwiftUI
import AppKit

struct PDFStudioView: View {
    @ObservedObject var model: PDFStudioModel
    @ObservedObject private var work: LocalWorkState
    let close: () -> Void
    init(model: PDFStudioModel, close: @escaping () -> Void) { self.model = model; self.work = model.work; self.close = close }
    var body: some View {
        VStack(spacing: 0) {
            UtilityHeader(title: model.mode.title, subtitle: model.source.lastPathComponent, symbol: model.mode.symbol, preparing: model.loading || model.preparing)
            Divider()
            HSplitView {
                sidebar.frame(minWidth: 280, idealWidth: 310, maxWidth: 360)
                    .background(QingYouStyle.surface).disabled(work.isWorking)
                previews.padding(16).frame(minWidth: model.mode == .compress ? 650 : 520)
            }
            Divider()
            UtilityFooter(work: work, directory: model.directory, message: model.message, canExport: model.canExport,
                exportTitle: model.mode == .images ? "导出页面图片" : (model.mode == .text ? "保存 TXT" : "保存 PDF 副本"),
                export: model.export, close: close)
        }.background(QingYouStyle.canvas).tint(QingYouStyle.accent).font(.system(size: 13))
            .frame(minWidth: model.mode == .compress ? 1020 : 880, minHeight: 650)
    }
    @ViewBuilder private var sidebar: some View {
        if model.mode == .organize {
            VStack(spacing: 0) {
                HStack {
                    Text("\(model.pages.count) 页").fontWeight(.medium)
                    Spacer()
                    Button(action: model.undoEdit) { Image(systemName: "arrow.uturn.backward") }
                        .disabled(!model.canUndoEdit).keyboardShortcut("z").help("撤销页面编辑（⌘Z）").accessibilityLabel("撤销页面编辑")
                    Button("插入 PDF…", action: model.insertPDF).disabled(model.preparing || model.loading)
                }.padding(14)
                Text("拖动排序，或使用每行的箭头。修改只影响副本。")
                    .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.bottom, 8)
                UtilityOrderList(items: model.pages.enumerated().map { index, page in
                    UtilityListItem(id: page.id.uuidString, title: "第 \(index + 1) 页", subtitle: page.label, image: page.thumbnail, rotation: page.rotation)
                }, selection: Binding(get: { model.selected?.uuidString }, set: { model.selected = $0.flatMap(UUID.init(uuidString:)) }),
                    busy: work.isWorking || model.inserting, move: { model.move($0, to: $1) },
                    rotate: { if let id = UUID(uuidString: $0) { model.rotate(id) } },
                    remove: { if let id = UUID(uuidString: $0) { model.remove(id) } })
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if model.mode == .compress { compressionControls }
                    else {
                        HStack {
                            Text("页码范围").font(.headline)
                            Spacer()
                            Button("全部页面") { model.range = "1-\(model.pageCount)" }
                                .buttonStyle(.link).disabled(model.pageCount == 0)
                        }
                        TextField("例如 1-3,5", text: $model.range).textFieldStyle(.roundedBorder).accessibilityLabel("导出页码范围")
                        Text("共 \(model.pageCount) 页，支持 1-3、1-3,5，按输入顺序导出。")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        Divider()
                        if model.mode == .images {
                            Picker("图片格式", selection: $model.format) { ForEach(PDFImageFormat.allCases) { Text($0.title).tag($0) } }
                            Picker("分辨率", selection: $model.dpi) {
                                Text("72 DPI · 屏幕").tag(72.0)
                                Text("144 DPI · 清晰").tag(144.0)
                                Text("300 DPI · 打印").tag(300.0)
                            }
                            Text("每页生成一张图片，放进当前目录的新文件夹，原 PDF 保留。")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        } else {
                            Toggle("识别没有文字层的页面", isOn: $model.recognizeScans)
                            Text("先提取已有文字；需要时使用本机 OCR。多栏排版、表格和手写内容可能需要校对。")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    @ViewBuilder private var compressionControls: some View {
        Picker("压缩方式", selection: $model.useLimit) {
            Text("按画质").tag(false)
            Text("按大小").tag(true)
        }.pickerStyle(.segmented).labelsHidden()
        if model.useLimit {
            SizeLimitField(limit: $model.limit, label: "大小上限", presets: [1000, 2000, 5000, 10000])
            Text("优先保留文字和矢量，按整个文件的实际大小检查。1 MB = 1,000,000 字节。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("超限时允许转为图片版", isOn: $model.allowRaster)
            Text("图片版会失去文字搜索、链接和表单交互，适合扫描件。原件保留。")
                .font(.caption).foregroundStyle(model.allowRaster ? Color.orange : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Picker("优化方式", selection: $model.compression) {
                ForEach(PDFCompression.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.radioGroup).labelsHidden()
            Text(model.compression.detail).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Divider()
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("体积对比").font(.headline)
                Spacer()
                if model.originalBytes > 0 && model.compressedBytes > 0 {
                    let saved = 1 - Double(model.compressedBytes) / Double(model.originalBytes)
                    Text(abs(saved) < 0.0005 ? "基本不变" : String(format: "%+.1f%%", -saved * 100))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(saved >= 0 ? QingYouStyle.success : Color.orange)
                }
            }
            sizeRow("原始大小", bytes: model.originalBytes)
            sizeRow("优化后", bytes: Int64(model.compressedBytes))
        }.padding(14).background(QingYouStyle.canvas, in: RoundedRectangle(cornerRadius: 12))
        if model.useLimit && model.compressedBytes > 0 && model.originalBytes > 0 {
            let reference = model.useLimit ? Int64(model.limit.bytes ?? 1) : model.originalBytes
            let ratio = Double(model.compressedBytes) / Double(reference)
            ProgressView(value: min(1, ratio)).tint(ratio <= 1 ? QingYouStyle.success : .orange)
                .accessibilityLabel(model.useLimit ? "已用大小占上限的比例" : "优化后相对原始大小")
        }
        Text(model.sizeNote).font(.system(size: 12)).foregroundStyle(model.rasterized ? Color.orange : Color.secondary).fixedSize(horizontal: false, vertical: true)
        Text("压缩可能使数字签名失效，请保留签署原件。")
            .font(.system(size: 11)).foregroundStyle(.secondary)
    }
    @ViewBuilder private func sizeRow(_ title: String, bytes: Int64) -> some View {
        let maximum = max(1, model.originalBytes, Int64(model.compressedBytes))
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(bytes > 0 ? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) : "—")
                .monospacedDigit().help("\(bytes) 字节")
        }
        GeometryReader { proxy in
            Capsule().fill(QingYouStyle.border)
                .overlay(alignment: .leading) {
                    Capsule().fill(title == "原始大小" ? Color.secondary : QingYouStyle.accent)
                        .frame(width: proxy.size.width * CGFloat(bytes) / CGFloat(maximum))
                }
        }.frame(height: 6)
    }
    @ViewBuilder private var previews: some View {
        if model.mode == .compress {
            HStack(spacing: 12) {
                UtilityPDFPane(title: "原始文档", subtitle: model.source.lastPathComponent, document: model.original)
                UtilityPDFPane(title: model.rasterized ? "图片版副本" : "优化结果", subtitle: "\(model.pageCount) 页", document: model.preview)
            }
        } else if model.mode == .text {
            VStack(spacing: 14) {
                UtilityPDFPane(title: "所选页面", subtitle: "第 \(model.range) 页", document: model.preview)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("已有文字预览").fontWeight(.medium)
                        Spacer()
                        Button("拷贝预览文字") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(model.previewText, forType: .string)
                        }.disabled(model.previewText.isEmpty || model.preparing)
                    }
                    ScrollView {
                        Text(model.loading || model.preparing ? "正在提取文字…" : model.message != nil ? "请检查页码范围。" : model.previewText.isEmpty ? "没有可直接提取的文字。开启左侧识别选项后，导出时会进行本机 OCR。" : model.previewText)
                            .font(.system(size: 12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(14).frame(maxHeight: 180).modifier(Surface())
            }
        } else {
            UtilityPDFPane(title: model.mode == .organize ? "整理结果" : "导出页面预览",
                subtitle: model.mode == .organize ? "\(model.pages.count) 页 · 原文档保留" : "第 \(model.range) 页", document: model.preview,
                selectedPage: model.mode == .organize ? model.selected.flatMap { id in model.pages.firstIndex(where: { $0.id == id }) } : nil)
        }
    }
}
