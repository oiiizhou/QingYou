import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Notification.Name {
    static let qingYouNavigate = Notification.Name("QingYou.navigate")
    static let qingYouFocusSearch = Notification.Name("QingYou.focusSearch")
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case tools, history, menu, templates, preferences
    var id: String { rawValue }
    var title: String {
        switch self {
        case .menu: return "右键菜单"
        case .templates: return "文件模板"
        case .tools: return "工作台"
        case .history: return "操作记录"
        case .preferences: return "通用设置"
        }
    }
    var symbol: String {
        switch self {
        case .menu: return "cursorarrow.click.2"
        case .templates: return "doc.on.doc"
        case .tools: return "square.grid.2x2"
        case .history: return "clock.arrow.circlepath"
        case .preferences: return "slider.horizontal.3"
        }
    }
    var ink: Color {
        switch self {
        case .tools: return QingYouStyle.accent
        case .history: return .orange
        case .templates: return .indigo
        case .preferences: return .gray
        case .menu: return .teal
        }
    }
    var subtitle: String {
        switch self {
        case .menu: return "选择需要的功能，按自己的习惯调整顺序。"
        case .templates: return "用有效的空白文档或自己的文件，一键开始。"
        case .tools: return "工具箱、图片处理与 PDF 处理"
        case .history: return "最近 100 条操作，仅保存在这台 Mac 上。"
        case .preferences: return "登录启动、辅助功能、命名、重名文件、操作提示与生效目录。"
        }
    }
}

private let brand = QingYouStyle.accent

struct SettingsView: View {
    @ObservedObject var store: AppStore
    @ObservedObject private var loginItem: LoginItemController
    init(store: AppStore) {
        self.store = store
        self.loginItem = store.loginItem
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var confirmingReset = false
    @State private var confirmingClear = false
    @State private var historyText = ""
    @State private var historyFilter = 0
    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.13) }
    private var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: QingYouStyle.sidebarWidth)
            Divider()
            detail
        }
        .frame(minWidth: 820, minHeight: 560)
        .background(WorkspaceBackground().ignoresSafeArea())
        .tint(brand)
        .toggleStyle(.switch)
        .font(.system(size: 13))
        .onChange(of: store.selectedPage) { _ in query = ""; searchFocused = false }
        .onReceive(NotificationCenter.default.publisher(for: .qingYouNavigate)) { _ in query = ""; searchFocused = false }
        .onReceive(NotificationCenter.default.publisher(for: .qingYouFocusSearch)) { _ in searchFocused = true }
    }

    private var detail: some View {
        VStack(spacing: 0) {
            GeometryReader { viewport in
                content(compact: viewport.size.height < 692 || viewport.size.width < 694)
            }
            .animation(motion, value: store.selectedPage)
            activityBar
        }
        .background(WorkspaceBackground())
        .alert("清空操作记录？", isPresented: $confirmingClear) {
            Button("取消", role: .cancel) {}
            Button("清空记录", role: .destructive) { store.clearHistory() }
        } message: { Text("只删除轻右的本地记录，已生成的文件会保留。") }
        .alert("备份设置并恢复默认？", isPresented: $confirmingReset) {
            Button("取消", role: .cancel) {}
            Button("恢复默认", role: .destructive) { store.resetConfiguration() }
        } message: { Text("菜单、固定工具、文件模板和偏好将重置。当前设置会备份到数据目录。") }
    }

    private func content(compact: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let error = store.configurationError {
                    card {
                        Label("设置需要检查", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        Text(error).font(.callout).textSelection(.enabled)
                        HStack {
                            Button("打开配置目录") { NSWorkspace.shared.open(Product.supportDirectory) }
                            Button("备份设置并恢复默认…") { confirmingReset = true }
                        }
                    }
                }
                if searchText.isEmpty {
                    if store.selectedPage != .tools { heading }
                    page(compact: compact)
                } else { searchResults }
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(.horizontal, 32).padding(.vertical, store.selectedPage == .tools && searchText.isEmpty ? 10 : 24).frame(maxWidth: .infinity)
        }
        .transition(.opacity)
        .id(searchText.isEmpty ? store.selectedPage.rawValue : "search")
        .background(QingYouStyle.canvas)
    }

    private var heading: some View {
        HStack(alignment: .center, spacing: 12) {
            Glyph(name: store.selectedPage.symbol, tint: store.selectedPage.ink, size: 35)
            Text(store.selectedPage.title).font(.system(size: 23, weight: .bold))
            Spacer()
            switch store.selectedPage {
            case .tools: EmptyView()
            case .menu:
                Menu("应用预设") {
                    ForEach(MenuPreset.allCases) { preset in
                        Button(preset.title) { withAnimation(motion) { preset.apply(to: &store.configuration) } }
                    }
                }.fixedSize().help("替换当前菜单开关和顺序")
            case .templates:
                Button("导入模板…") { store.importTemplate() }.buttonStyle(.borderedProminent)
            case .history:
                Button("清空记录…") { confirmingClear = true }.disabled(store.activities.isEmpty)
            case .preferences:
                if store.configurationError == nil { Text("更改自动保存").foregroundStyle(.secondary).font(.caption) }
            }
        }
    }

    private func create(_ template: FileTemplate) {
        guard let directory = store.chooseDirectory(message: "在哪里创建文件？") else { return }
        store.perform(.init(action: .createFile, directory: directory.path, argument: template.id))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: QingYouStyle.icon).resizable().frame(width: 34, height: 34)
                Text("轻右").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { NSWorkspace.shared.open(Product.userHome) } label: { Image(systemName: "folder") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("打开访达").accessibilityLabel("打开访达")
            }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 16)
            searchField.padding(.horizontal, 14).padding(.bottom, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    navigationRow(.tools)
                    navigationRow(.history)
                    sidebarSection("访达").padding(.top, 16)
                    navigationRow(.menu, note: String(store.configuration.menuItems.filter(\.enabled).count))
                    navigationRow(.templates, note: String(store.configuration.templates.filter(\.enabled).count))

                    sidebarSection("已固定").padding(.top, 16)
                    if store.configuration.pinnedTools.isEmpty {
                        Text("在工具上点右键，即可固定到这里。")
                            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12)
                    }
                    ForEach(store.configuration.pinnedTools) { tool in
                        let visibleSelection = store.selectedPage == .tools && searchText.isEmpty && tool.accepts(store.stagedProfile)
                        SidebarNavigationItem(title: tool.title, symbol: tool.symbol, selected: false, ink: tool.tint) {
                            store.execute(tool, useSelection: visibleSelection)
                        }
                        .draggable("qingyou.pin." + tool.rawValue)
                        .dropDestination(for: String.self) { values, location in
                            guard let value = values.first, value.hasPrefix("qingyou.pin."),
                                  let source = ToolCommand(rawValue: String(value.dropFirst("qingyou.pin.".count))) else { return false }
                            return movePin(source, to: tool)
                        }
                        .contextMenu {
                            Button("移到最上方") {
                                if let first = store.configuration.pinnedTools.first { _ = movePin(tool, to: first) }
                            }
                            Button("取消固定") { store.configuration.togglePin(tool) }
                        }
                            .help(visibleSelection ? "用已选文件运行" + tool.title : "选择文件并打开" + tool.title)
                    }
                }.padding(.horizontal, 10)
            }
            if !store.undoMappings.isEmpty {
                Button("撤销文件操作") { store.undoLastMoveOrRename() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(store.pendingTasks > 0).padding(.horizontal, 18).padding(.bottom, 10)
            }
            navigationRow(.preferences, note: Product.version).padding(.horizontal, 10).padding(.bottom, 8)
            Divider()
            HStack(spacing: 8) {
                Circle().fill(store.extensionEnabled ? QingYouStyle.success : Color.orange).frame(width: 7, height: 7)
                Button(store.extensionEnabled ? "访达扩展已启用" : "启用访达扩展…") { store.manageExtension() }
                    .buttonStyle(.plain).help("管理访达扩展")
                Spacer(minLength: 0)
                Button { store.refreshExtensionStatus() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("刷新扩展状态").accessibilityLabel("刷新扩展状态")
            }.font(.system(size: 12)).padding(16)
        }.background(SidebarBackground().ignoresSafeArea())
    }

    private func movePin(_ source: ToolCommand, to target: ToolCommand) -> Bool {
        var order = store.configuration.pinnedTools
        guard let start = order.firstIndex(of: source), let end = order.firstIndex(of: target), start != end else { return false }
        order.insert(order.remove(at: start), at: end)
        withAnimation(motion) { store.configuration.pinnedToolIDs = order.map(\.rawValue) }
        return true
    }

    private func sidebarSection(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.bottom, 6)
    }

    private func navigationRow(_ page: SettingsPage, note: String? = nil) -> some View {
        SidebarNavigationItem(title: page.title, symbol: page.symbol, selected: searchText.isEmpty && store.selectedPage == page, note: note, ink: page.ink) {
            query = ""; searchFocused = false; store.selectedPage = page
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(searchInk.opacity(0.55))
            TextField("", text: $query, prompt: Text("搜索").foregroundColor(searchInk.opacity(0.55)))
                .textFieldStyle(.plain).font(.system(size: 12))
                .foregroundColor(searchInk.opacity(0.85))
                .focused($searchFocused).accessibilityLabel("搜索功能与设置")
                .onSubmit {
                    guard !searchText.isEmpty else { return }
                    let matches = ToolCommand.available.filter { $0.matches(searchText) }
                    if matches.count == 1, let tool = matches.first { store.execute(tool, useSelection: false) }
                }
                .onExitCommand { query = ""; searchFocused = false }
            if !query.isEmpty {
                Button { query = ""; searchFocused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(searchInk.opacity(0.55))
                }.buttonStyle(.plain).accessibilityLabel("清除搜索")
            } else if !searchFocused {
                Text("⌘F").font(.system(size: 11)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 9).frame(height: 30)
        .background(QingYouStyle.surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .strokeBorder(searchFocused ? brand.opacity(0.7) : QingYouStyle.border, lineWidth: 1).allowsHitTesting(false))
    }

    // 搜索框的文字与底色一起随外观切换。
    private var searchInk: Color { scheme == .dark ? .white : .black }

    @ViewBuilder private var activityBar: some View {
        if store.pendingTasks > 0 {
            Divider()
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text(store.currentTask.isEmpty ? "准备处理…" : store.currentTask).font(.callout)
                Spacer()
                Text(store.pendingTasks > 1 ? "另有 \(store.pendingTasks - 1) 项等待" : "可继续使用 Finder")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(12).background(QingYouStyle.surface)
        } else if let entry = store.latestFeedback {
            Divider()
            HStack(spacing: 12) {
                Image(systemName: entry.failed ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(entry.failed ? Color.orange : QingYouStyle.success)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title).font(.callout.weight(.medium))
                    Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if let path = entry.outputPath {
                    Button("显示结果") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                }
                Button { withAnimation(motion) { store.latestFeedback = nil } } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).help("收起完成提示")
            }.padding(12).background(QingYouStyle.surface).transition(.opacity)
        }
    }

    private var searchResults: some View {
        let pages = SettingsPage.allCases.filter { ($0.title + $0.subtitle).localizedStandardContains(searchText) }
        let commands = ToolCommand.available.filter { $0.matches(searchText) }
        let features = MenuFeature.available.filter { ($0.title + $0.detail).localizedStandardContains(searchText) }
        let templates = store.configuration.templates.filter { $0.enabled && ($0.name + $0.fileExtension).localizedStandardContains(searchText) }
        return VStack(alignment: .leading, spacing: 18) {
            Text("搜索结果").font(.system(size: 22, weight: .semibold))
            Text("共 \(pages.count + commands.count + features.count + templates.count) 个匹配项").font(.callout).foregroundStyle(.secondary)
            if pages.isEmpty && commands.isEmpty && templates.isEmpty && features.isEmpty {
                empty("没有找到相关功能", "试试「PDF」「文字」「路径」或「模板」。", "magnifyingglass")
            }
            if !commands.isEmpty {
                card {
                    Text(commands.count == 1 ? "工具 · 按回车选择文件" : "工具").font(.headline)
                    ForEach(commands) { command in
                        Button { store.execute(command, useSelection: false) } label: {
                            searchRow(command.title, command.detail, command.symbol)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !features.isEmpty {
                card {
                    Text("Finder 菜单功能").font(.headline)
                    ForEach(features) { feature in
                        Button { query = ""; store.selectedPage = .menu } label: {
                            searchRow(feature.title, feature.detail, feature.symbol)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !pages.isEmpty {
                card {
                    Text("设置与页面").font(.headline)
                    ForEach(pages) { page in
                        Button { query = ""; store.selectedPage = page } label: {
                            searchRow(page.title, page.subtitle, page.symbol)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !templates.isEmpty {
                card {
                    Text("新建文件").font(.headline)
                    ForEach(templates) { template in
                        Button {
                            create(template)
                        } label: { searchRow(template.name, "." + template.fileExtension, "doc.badge.plus") }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func searchRow(_ title: String, _ detail: String, _ symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(brand).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }.padding(.vertical, 8).contentShape(Rectangle())
    }
    @ViewBuilder private func page(compact: Bool) -> some View {
        switch store.selectedPage {
        case .menu: menuSettings
        case .templates: templates
        case .tools: Workbench(store: store, create: create, compact: compact)
        case .history: history
        case .preferences: preferences
        }
    }
    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .modifier(Surface())
    }
    private var menuSettings: some View {
        VStack(alignment: .leading, spacing: 16) {
            card {
                HStack {
                    Label(store.extensionEnabled ? "访达扩展已启用" : "需要启用访达扩展", systemImage: "macwindow")
                        .font(.headline)
                    Spacer()
                    Button(store.extensionEnabled ? "管理扩展…" : "前往启用…") { store.manageExtension() }
                }
                Divider()
                switchRow("将功能收纳到「轻右」子菜单", isOn: $store.configuration.useSubmenu)
                Text("关闭后，常用操作直接显示；图片与 PDF 功能按分类展开。").font(.caption).foregroundStyle(.secondary)
            }
            Text("显示与排序").font(.headline).padding(.top, 4)
            card {
                ForEach(Array(store.configuration.menuItems.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 14) {
                        Glyph(name: item.feature.symbol, tint: item.feature == .image ? QingYouStyle.imageInk : item.feature == .pdf ? QingYouStyle.pdfInk : brand, size: 29)
                            .opacity(item.enabled ? 1 : 0.4)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.feature.title).font(.system(size: 13, weight: .medium))
                            Text(item.feature.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { withAnimation(motion) { store.moveFeature(index, by: -1) } } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless).accessibilityLabel("上移" + item.feature.title).help("上移").disabled(index == 0)
                        Button { withAnimation(motion) { store.moveFeature(index, by: 1) } } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless).accessibilityLabel("下移" + item.feature.title).help("下移").disabled(index == store.configuration.menuItems.count - 1)
                        Toggle(item.feature.title, isOn: $store.configuration.menuItems[index].enabled)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }.padding(.vertical, 2)
                    if index < store.configuration.menuItems.count - 1 { Divider() }
                }
            }
        }
    }
    private var templates: some View {
        VStack(alignment: .leading, spacing: 16) {
            card {
                switchRow("新建办公文档优先使用 WPS", isOn: Binding(
                    get: { store.configuration.prefersWPS }, set: { store.configuration.preferWPS = $0 }))
                switchRow("创建后自动打开文件", isOn: $store.configuration.openAfterCreation)
            }
            HStack { Text("我的模板").font(.headline); Spacer(); Text("点按名称编辑").foregroundStyle(.secondary) }
            card {
                ForEach($store.configuration.templates) { $template in
                    HStack(spacing: 12) {
                        Image(nsImage: DocumentPresentation.icon(for: template.fileExtension)).frame(width: 30, height: 30).background(QingYouStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                        Text(template.fileExtension.uppercased()).font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                        TemplateName(name: $template.name)
                        if template.importedFilename != nil {
                            let id = template.id
                            Button { store.configuration.templates.removeAll { $0.id == id } } label: {
                                Image(systemName: "minus.circle")
                            }.buttonStyle(.borderless).help("移除模板").accessibilityLabel("移除" + template.name)
                        }
                        Button { create(template) } label: { Image(systemName: "doc.badge.plus") }
                            .buttonStyle(.borderless).disabled(!template.enabled).help("用此模板新建文件").accessibilityLabel("新建" + template.name)
                        Toggle(template.name, isOn: $template.enabled).labelsHidden().controlSize(.small)
                    }.frame(minHeight: 24)
                    if template.id != store.configuration.templates.last?.id { Divider() }
                }
            }
            Text("文字模板支持 {{name}} 和 {{date}} 占位符。").font(.caption).foregroundStyle(.secondary)
        }
    }
    private var history: some View {
        let entries = store.activities.filter { entry in
            (historyFilter == 0 || (historyFilter == 1 ? !entry.failed : entry.failed)) &&
            (historyText.isEmpty || (entry.title + entry.detail + (entry.outputPath ?? "")).localizedStandardContains(historyText))
        }
        return VStack(spacing: 18) {
            HStack {
                TextField("搜索操作、文件名或路径", text: $historyText).textFieldStyle(.roundedBorder)
                Picker("筛选操作记录", selection: $historyFilter) {
                    Text("全部").tag(0)
                    Text("已完成").tag(1)
                    Text("需要处理").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 260)
            }
            HStack {
                Text("最近 100 条记录仅保存在这台 Mac 上。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !store.undoMappings.isEmpty {
                    Button("撤销上次移动或重命名") { store.undoLastMoveOrRename() }
                        .disabled(store.pendingTasks > 0)
                }
            }
            if entries.isEmpty {
                empty(store.activities.isEmpty ? "还没有操作记录" : "没有匹配的记录",
                      store.activities.isEmpty ? "最近 100 条操作会保存在这台 Mac 上。" : "换个关键词或切换筛选条件。", "clock")
            } else {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: 12) {
                            Glyph(name: entry.failed ? "exclamationmark" : "checkmark", tint: entry.failed ? .orange : QingYouStyle.success, size: 24)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(entry.title).font(.system(size: 13, weight: .medium))
                                    Spacer()
                                    Text(entry.date, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(entry.detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                if let path = entry.outputPath {
                                    Button {
                                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                    } label: {
                                        Label(URL(fileURLWithPath: path, isDirectory: false).lastPathComponent, systemImage: "folder")
                                            .lineLimit(1).truncationMode(.middle)
                                    }.buttonStyle(.link).font(.caption).help("在访达中显示 " + path)
                                }
                            }
                        }.padding(.vertical, 6)
                        if entry.id != entries.last?.id { Divider() }
                    }
                }.padding(16).modifier(Surface())
            }
        }
    }
    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden().controlSize(.small)
        }
    }
    private var preferences: some View {
        VStack(spacing: 18) {
            card {
                Label("启动", systemImage: "power").font(.headline)
                switchRow("登录时自动启动", isOn: Binding(
                    get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) }))
                Text(loginItem.detail).font(.caption).foregroundStyle(.secondary)
                if let error = loginItem.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                }
                HStack {
                    Button("打开系统登录项设置") { loginItem.openSystemSettings() }
                    if loginItem.needsApproval {
                        Spacer()
                        Button("取消自动启动申请") { loginItem.setEnabled(false) }
                    }
                }
            }
            card {
                Label("文件操作", systemImage: "doc.on.doc").font(.headline).foregroundStyle(.primary, brand)
                HStack {
                    Text("遇到重名文件")
                    Spacer()
                    Picker("遇到重名文件", selection: $store.configuration.collisionPolicy) {
                        ForEach(CollisionPolicy.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().fixedSize()
                }
                switchRow("新建文件后自动打开", isOn: $store.configuration.openAfterCreation)
                Text("轻右不会自动覆盖同名文件。撤销记录保留到退出软件，操作日志保留最近 100 条。")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                switchRow("新建后直接编辑文件名", isOn: Binding(
                    get: { store.configuration.editsNameAfterCreation },
                    set: { store.configuration.renameAfterCreation = $0 }))
                    .disabled(store.configuration.openAfterCreation)
                Text(store.configuration.openAfterCreation
                    ? "已选择直接打开文件，暂不进入名称编辑。"
                    : "授权后尝试在 Finder 中直接编辑名称；无法确认选中文件时，保留选中状态，按回车即可改名。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Label(store.accessibilityTrusted ? "辅助功能已授权" : "需要辅助功能授权",
                          systemImage: store.accessibilityTrusted ? "checkmark.circle" : "hand.raised")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(store.accessibilityTrusted ? "管理授权" : "前往授权…") { store.openAccessibilitySettings() }
                }
            }
            card {
                HStack { Label("右键菜单生效目录", systemImage: "folder").font(.headline).foregroundStyle(.primary, brand); Spacer(); Button("添加目录…") { store.addMonitoredDirectory() } }
                Text("包含所选目录的子目录。这里只决定菜单出现的位置，不会扫描文件，也不会自动授予磁盘访问权限。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(Array(store.configuration.monitoredPaths.enumerated()), id: \.offset) { index, path in
                    HStack {
                        Image(systemName: "folder").foregroundStyle(brand)
                        Text(path).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { store.configuration.monitoredPaths.remove(at: index) } label: { Image(systemName: "minus.circle") }
                    }
                }
            }
            card {
                Label("完成提示", systemImage: "bell").font(.headline).foregroundStyle(.primary, brand)
                switchRow("批量处理完成时显示轻量提示", isOn: Binding(
                    get: { store.configuration.showsCompletionFeedback },
                    set: { store.configuration.completionFeedback = $0 }))
                Text("新建文件、复制信息和标记剪切始终静默完成。其他任务的提示可关闭，结果仍在操作记录中。").font(.caption).foregroundStyle(.secondary)
            }
            card {
                Label("本地数据", systemImage: "internaldrive").font(.headline).foregroundStyle(.primary, brand)
                Text("设置、模板与操作记录保存在用户的 Application Support/QingYou 目录。没有账号、遥测或云端上传。")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("打开数据目录") { NSWorkspace.shared.open(Product.supportDirectory) }
                    Spacer()
                    Button("备份设置并恢复默认…") { confirmingReset = true }
                }
            }
        }
        .onAppear { loginItem.refresh(); store.refreshAccessibilityStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }
    private func empty(_ title: String, _ detail: String, _ symbol: String) -> some View {
        card {
            Image(systemName: symbol).font(.system(size: 30)).foregroundStyle(.secondary).padding(.top, 25)
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).padding(.bottom, 25)
        }
    }
}

/// 编辑中只更新草稿，提交或失焦时再通知访达，避免每次输入都写入设置。
private struct TemplateName: View {
    @Binding var name: String
    @State private var draft = ""
    @FocusState private var editing: Bool
    var body: some View {
        TextField("显示名称", text: $draft).textFieldStyle(.plain).focused($editing)
            .onAppear { draft = name }
            .onChange(of: name) { draft = $0 }
            .onSubmit { commit(); editing = false }
            .onChange(of: editing) { if !$0 { commit() } }
            .onExitCommand { draft = name; editing = false }
    }
    private func commit() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty && value != name { name = value }
        draft = name
    }
}
