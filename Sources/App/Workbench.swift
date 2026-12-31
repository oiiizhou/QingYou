import SwiftUI
import QuickLook
import UniformTypeIdentifiers

extension ToolCommand {
    var summary: String {
        switch self {
        case .resize: return "像素、裁切与文件大小"
        case .imageInfo: return "拍摄参数与位置"
        case .imagesPDF: return "排列图片，选择纸张"
        case .png: return "保留透明背景"
        case .jpeg: return "白色背景，适合分享"
        case .ocr: return "中英文识别，保存为 TXT"
        case .mergePDF: return "拖动排序，预览合并结果"
        case .splitPDF: return "按页码范围另存"
        case .compressPDF: return "按画质或文件大小压缩"
        case .organizePDF: return "排序、旋转、插入与删除"
        case .pdfImages: return "按页输出 PNG 或 JPEG"
        case .pdfText: return "提取文字或识别扫描页"
        default: return detail
        }
    }
}

extension ToolCommand {
    var tint: Color {
        switch self {
        case .ocr, .pdfText: return .indigo
        case .png, .jpeg: return .blue
        case .imagesPDF, .pdfImages: return .orange
        default: return isImageTool ? QingYouStyle.imageInk : QingYouStyle.pdfInk
        }
    }
}

struct Glyph: View {
    let name: String
    let tint: Color
    var size: CGFloat = 32
    var body: some View {
        Image(systemName: name)
            .font(.system(size: size * 0.51, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.28))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28).strokeBorder(.white.opacity(0.17)))
            .accessibilityHidden(true)
    }
}

private struct ToolTile: View {
    let command: ToolCommand
    let compact: Bool
    let pinned: Bool
    let run: () -> Void
    let pin: () -> Void
    @State private var hover = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var label: String { pinned ? "取消固定" : "固定到侧栏和菜单栏" }
    var body: some View {
        Button(action: run) {
            VStack(spacing: compact ? 7 : 10) {
                Glyph(name: command.symbol, tint: command.tint, size: compact ? 32 : 40)
                    .scaleEffect(hover && !reduce ? 1.08 : 1)
                Text(command.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity).frame(height: compact ? 83 : 106)
            .modifier(Surface()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(command.summary)
        .overlay(RoundedRectangle(cornerRadius: QingYouStyle.radius)
            .strokeBorder(hover ? command.tint.opacity(0.55) : .clear).allowsHitTesting(false))
        .overlay(alignment: .topTrailing) {
            Button(action: pin) {
                Image(systemName: pinned ? "pin.fill" : "pin").font(.system(size: 12))
                    .foregroundStyle(pinned ? QingYouStyle.accent : .secondary)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
                    .opacity(hover || focused ? 1 : 0)
            }.buttonStyle(.plain).focused($focused).help(label).accessibilityLabel(label + command.title)
        }
        .contextMenu { Button(label, action: pin) }
        .onHover { hover = $0 }
        .animation(reduce ? nil : .easeOut(duration: 0.14), value: hover)
    }
}

/// 两张纸只在拖入时展开。用原生矢量图层绘制，不加载照片或启动动画计时器。
private struct PaperStack: View {
    let targeted: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var open: Bool { targeted && !reduceMotion }
    private var paper: some View {
        RoundedRectangle(cornerRadius: 7).fill(.white)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.black.opacity(0.13)))
    }
    var body: some View {
        ZStack {
            paper.frame(width: 58, height: 74)
                .overlay {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("PDF").font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.78, green: 0.22, blue: 0.19))
                        ForEach(0..<4, id: \.self) { line in
                            Capsule().fill(Color.black.opacity(0.16)).frame(width: line == 3 ? 24 : 36, height: 2)
                        }
                    }
                }
                .rotationEffect(.degrees(open ? 21 : 12)).offset(x: open ? 40 : 24, y: -4)
            paper.frame(width: 76, height: 62)
                .overlay {
                    ZStack {
                        Color(red: 0.74, green: 0.89, blue: 0.98)
                        Circle().fill(Color(red: 1, green: 0.79, blue: 0.36)).frame(width: 12, height: 12).offset(x: 16, y: -11)
                        Ellipse().fill(Color(red: 0.22, green: 0.59, blue: 0.56)).frame(width: 90, height: 52).offset(x: -21, y: 20)
                        Ellipse().fill(Color(red: 0.09, green: 0.39, blue: 0.39)).frame(width: 84, height: 40).offset(x: 14, y: 24)
                    }.frame(width: 66, height: 49).clipShape(RoundedRectangle(cornerRadius: 3)).offset(y: -1)
                }
                .rotationEffect(.degrees(open ? -20 : -10)).offset(x: open ? -36 : -17, y: 7)
        }.frame(width: 148, height: 90).accessibilityHidden(true)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: open)
    }
}

struct Workbench: View {
    @ObservedObject var store: AppStore
    let create: (FileTemplate) -> Void
    let compact: Bool
    @State private var preview: URL?
    @State private var targeted = false
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var category = 0
    private var staged: Bool { !store.stagedFiles.isEmpty }
    private var tools: [ToolCommand] {
        if staged { return ToolCommand.available.filter { $0.accepts(store.stagedProfile) } }
        switch category {
        case 1: return ToolCommand.available.filter(\.isImageTool)
        case 2: return ToolCommand.available.filter { !$0.isImageTool }
        case 3: return store.recentTools
        default: return ToolCommand.available
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 21) {
            HStack {
                Text("工作台").font(.system(size: 25, weight: .bold))
                Spacer()
                templateMenu.controlSize(.large)
            }
            intake
            if staged { selection.padding(14).modifier(Surface()) }
            HStack {
                Text(staged ? "可用工具" : "工具").font(.system(size: 16, weight: .semibold))
                Spacer()
                if !staged {
                    Picker("筛选工具", selection: $category) {
                        Text("全部").tag(0)
                        Text("图片").tag(1)
                        Text("PDF").tag(2)
                        Text("最近").tag(3)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 258)
                }
            }
            if tools.isEmpty {
                Label(staged ? "请选择图片或 PDF，两类文件请分开处理。" : "使用过的工具会显示在这里。", systemImage: "info.circle")
                    .foregroundStyle(.secondary).padding(.vertical, 16)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(tools) { tool in
                        ToolTile(command: tool, compact: compact, pinned: store.configuration.pinnedTools.contains(tool),
                                 run: { store.execute(tool) }, pin: { store.configuration.togglePin(tool) })
                    }
                }
            }
        }
        .animation(reduce ? nil : .easeOut(duration: 0.17), value: category)
        .contentShape(Rectangle())
        .background(targeted ? QingYouStyle.tray : .clear, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(targeted ? QingYouStyle.accent : .clear, lineWidth: 2).allowsHitTesting(false))
        .onDrop(of: [UTType.fileURL], isTargeted: $targeted, perform: store.receiveDrop)
        .quickLookPreview($preview, in: store.stagedFiles)
        .onChange(of: store.stagedFiles) { files in
            if files.count <= 3 { expanded = false }
            if let preview, !files.contains(preview) { self.preview = nil }
        }
    }

    private var intake: some View {
        HStack(spacing: compact ? 10 : 20) {
            PaperStack(targeted: targeted).scaleEffect(compact ? 0.8 : 1).frame(width: compact ? 100 : 145)
            VStack(alignment: .leading, spacing: 7) {
                Text(store.receivingDrop ? "正在读取文件…" : targeted ? (staged ? "松开以替换当前选择" : "松开以添加文件") :
                        staged ? "已选中 \(store.stagedFiles.count) 个文件" : "把图片或 PDF 拖到这里")
                    .font(.system(size: compact ? 16 : 19, weight: .semibold))
                Text(staged ? "点按眼睛图标快速查看" : "根据文件类型显示可用工具")
                    .foregroundStyle(.secondary).font(.system(size: 12))
            }
            Spacer(minLength: 0)
            VStack(spacing: 9) {
                Button(staged ? "重新选择…" : "选择文件…") { chooseFiles(appending: false) }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut("o")
                if staged {
                    Button("添加文件…") { chooseFiles(appending: true) }
                        .buttonStyle(.link).keyboardShortcut("o", modifiers: [.shift, .command])
                }
            }.disabled(store.receivingDrop)
        }
        .padding(.horizontal, compact ? 16 : 26).frame(height: compact ? 108 : 146)
        .background {
            ZStack {
                if !opaque { Rectangle().fill(.thinMaterial) }
                QingYouStyle.tray.opacity(opaque ? 1 : 0.8)
                if !opaque {
                    Circle().fill(QingYouStyle.accent.opacity(0.065)).frame(width: 246).offset(x: -22, y: 50)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(QingYouStyle.accent.opacity(0.14)))
    }

    private func chooseFiles(appending: Bool) {
        let types: [UTType]
        if appending && store.stagedProfile.allPDFs { types = [.pdf] }
        else if appending && store.stagedProfile.allImages { types = [.image] }
        else { types = [.image, .pdf] }
        let files = store.chooseFiles(message: appending ? "添加到当前选择" : "选择一组图片或 PDF",
                                      folders: false, types: types)
        if !files.isEmpty { store.stageFiles(files, appending: appending) }
    }

    private var templateMenu: some View {
        Menu {
            ForEach(store.configuration.templates.filter(\.enabled)) { template in
                Button { create(template) } label: {
                    Label { Text(template.menuTitle) } icon: { Image(nsImage: DocumentPresentation.icon(for: template.fileExtension)) }
                }
            }
            Divider()
            Button("管理文件模板…") { store.selectedPage = .templates }
        } label: { Label("新建文件", systemImage: "doc.badge.plus") }.fixedSize()
    }

    private var selection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("待处理文件").font(.headline)
                Spacer()
                if store.stagedFiles.count > 3 {
                    Button(expanded ? "收起" : "查看全部") { expanded.toggle() }.buttonStyle(.link)
                }
                Button("清空选择") { store.stagedFiles = [] }.buttonStyle(.link)
            }
            LazyVStack(spacing: 0) {
                ForEach(store.stagedFiles.prefix(expanded ? store.stagedFiles.count : 3), id: \.path) { url in
                    HStack {
                        Image(nsImage: DocumentPresentation.icon(for: url.pathExtension))
                        Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).help(url.path)
                        Spacer()
                        Button { preview = url } label: { Image(systemName: "eye") }
                            .buttonStyle(.borderless).help("快速查看").accessibilityLabel("快速查看 \(url.lastPathComponent)")
                        Button { store.stagedFiles.removeAll { $0 == url } } label: { Image(systemName: "xmark.circle") }
                            .buttonStyle(.borderless).help("移除 \(url.lastPathComponent)").accessibilityLabel("移除 \(url.lastPathComponent)")
                    }.frame(minHeight: 30)
                    .contextMenu {
                        Button("快速查看") { preview = url }
                        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                }
            }
        }
    }
}
