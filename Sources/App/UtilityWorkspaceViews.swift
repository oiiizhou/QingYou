import SwiftUI
import AppKit
import PDFKit

struct UtilityHeader: View {
    let title: String
    let subtitle: String
    let symbol: String
    var preparing = false
    var ink = QingYouStyle.pdfInk
    var body: some View {
        HStack(spacing: 12) {
            Glyph(name: symbol, tint: ink, size: 31)
            Text(title).font(.system(size: 17, weight: .semibold)).fixedSize()
            Divider().frame(height: 18)
            Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle).help(subtitle)
            Spacer()
            if preparing { ProgressView().controlSize(.small).accessibilityLabel("正在更新预览") }
        }.frame(height: 58).padding(.horizontal, 20).background(.bar)
    }
}

struct OutputFolder: View {
    let directory: URL
    var detail = "另存副本，保留原件"
    var body: some View {
        Button { NSWorkspace.shared.open(directory) } label: {
            HStack(spacing: 10) {
                Image(systemName: "folder").foregroundStyle(QingYouStyle.accent).font(.system(size: 17))
                VStack(alignment: .leading, spacing: 3) {
                    Text(directory.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("在访达中打开 " + directory.path)
    }
}

struct UtilityFooter: View {
    @ObservedObject var work: LocalWorkState
    let directory: URL
    var message: String?
    var canExport: Bool
    var exportTitle: String
    let export: () -> Void
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let text = work.message ?? message {
                Label(text, systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if work.isWorking {
                HStack(spacing: 12) {
                    ProgressView(value: work.progress).frame(maxWidth: 220)
                    Text(work.status).font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                }
            } else if !work.status.isEmpty {
                Text(work.status).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                OutputFolder(directory: directory)
                Spacer(minLength: 16)
                Button(work.isWorking ? "取消处理" : "取消") { if work.isWorking { work.cancel() } else { close() } }
                    .keyboardShortcut(.cancelAction).disabled(work.isCancelling)
                Button(work.isWorking ? "处理中…" : exportTitle, action: export)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!canExport || work.isWorking)
            }
        }.padding(.horizontal, 20).padding(.vertical, 14).background(.bar).controlSize(.large)
    }
}

struct UtilityPDFPane: View {
    let title: String
    let subtitle: String
    let document: PDFDocument?
    var selectedPage: Int? = nil
    var continuous = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            ZStack {
                QingYouStyle.preview
                if let document { NativePDFPreview(document: document, selectedPage: selectedPage, wholePage: !continuous) }
                else { Text("读取文件并设置参数后显示预览").font(.system(size: 12)).foregroundStyle(.secondary) }
            }
        }.clipShape(RoundedRectangle(cornerRadius: QingYouStyle.radius)).modifier(Surface())
    }
}

struct UtilityImagePane: View {
    let title: String
    let subtitle: String
    let image: NSImage?
    var emptyText = "设置参数后显示预览"
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer()
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }.padding(12)
            Divider()
            ZStack {
                QingYouStyle.preview
                if let image { Image(nsImage: image).resizable().scaledToFit().padding(16) }
                else { Text(emptyText).font(.system(size: 12)).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.clipShape(RoundedRectangle(cornerRadius: QingYouStyle.radius)).modifier(Surface())
    }
}

/// 两边共享同一画布，拖动时只修改遮罩，不重新解码或编码图片。
struct ImageWipe: View {
    let original: NSImage
    let output: NSImage
    @State private var fraction = 0.5

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("原图")
                Spacer()
                Text("拖动分隔线对比").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("输出")
            }.padding(14)
            Divider()
            GeometryReader { geo in
                let width = geo.size.width
                let x = width * fraction
                ZStack(alignment: .leading) {
                    layer(output)
                    layer(original).mask(alignment: .leading) { Rectangle().frame(width: x) }
                    Rectangle().fill(.white).frame(width: 2).offset(x: x - 1)
                    Image(systemName: "arrow.left.and.right").foregroundStyle(.primary)
                        .frame(width: 34, height: 34).background(.regularMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.8)))
                        .offset(x: x - 17)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                    fraction = min(0.96, max(0.04, event.location.x / max(1, width)))
                })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("原图显示比例")
                .accessibilityValue("\(Int(fraction * 100))%")
                .accessibilityAdjustableAction { direction in
                    fraction = min(0.96, max(0.04, fraction + (direction == .increment ? 0.1 : -0.1)))
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius: QingYouStyle.radius)).modifier(Surface())
    }

    private func layer(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().scaledToFit().padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(QingYouStyle.preview)
    }
}
