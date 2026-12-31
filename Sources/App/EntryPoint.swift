import AppKit
import SwiftUI

@main
struct QingYouMain {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let store = AppStore()
    private var settingsWindow: NSWindow?
    private var renameWindow: NSWindow?
    private var pdfWindows: [NSWindow] = []
    private var pdfModels: [ObjectIdentifier: PDFWorkspaceModel] = [:]
    private var utilityWindows: [NSWindow] = []
    private var utilityModels: [ObjectIdentifier: UtilitySession] = [:]
    private var statusItem: NSStatusItem?
    private let feedback = CompletionFeedback()
    private var receivedRequest = false
    private var processedRequests = Set<UUID>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let showsSettingsOnLaunch = ApplicationLaunch.showsSettings(
            arguments: ProcessInfo.processInfo.arguments,
            event: NSAppleEventManager.shared().currentAppleEvent)
        NSApp.applicationIconImage = QingYouStyle.icon
        createMainMenu()
        store.loginItem.applyDefaultIfNeeded()
        store.showWindow = { [weak self] in self?.showSettings() }
        store.presentRename = { [weak self] urls in self?.showRename(urls) }
        store.presentPDF = { [weak self] mode, urls, directory in self?.showPDF(mode, urls: urls, directory: directory) }
        store.presentImages = { [weak self] mode, urls, directory in self?.showImages(mode, urls: urls, directory: directory) }
        store.presentPDFStudio = { [weak self] mode, url, directory in self?.showPDFStudio(mode, source: url, directory: directory) }
        store.showFeedback = { [weak self] entry in
            guard let self, self.settingsWindow?.isKeyWindow != true else { return }
            let canUndo = ["移动文件", "粘贴并移动", "批量重命名"].contains(entry.title)
                && !self.store.undoMappings.isEmpty && self.store.pendingTasks == 0
            self.feedback.show(entry, undo: canUndo ? { [weak self] in self?.store.undoLastMoveOrRename() } : nil)
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "cursorarrow.click.2", accessibilityDescription: Product.name)
        item.button?.toolTip = "轻右 · 文件工具"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        // 登录项和扩展启动保持安静；用户直接打开应用时才显示设置窗口。
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.receivedRequest, showsSettingsOnLaunch else { return }
            self.showSettings()
        }
    }
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        receivedRequest = true
        for filename in filenames {
            do {
                let request = try ActionRequest.consume(URL(fileURLWithPath: filename))
                guard processedRequests.insert(request.id).inserted else { continue }
                // 操作日志有固定上限，请求去重也不能无限增长。
                if processedRequests.count > 1_000 { processedRequests = [request.id] }
                DispatchQueue.main.async { self.store.perform(request) }
            } catch { DispatchQueue.main.async { self.store.report(error) } }
        }
        sender.reply(toOpenOrPrint: .success)
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        store.refreshExtensionStatus()
        store.refreshAccessibilityStatus()
        store.loginItem.refresh()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if store.pendingTasks > 0 {
            store.report(FileOperationError.message("文件任务还在处理中，请完成后再退出轻右。"))
            return .terminateCancel
        }
        return .terminateNow
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if let model = pdfModels.removeValue(forKey: ObjectIdentifier(window)) {
            model.stopPreview()
            pdfWindows.removeAll { $0 === window }
        }
        if window === renameWindow { renameWindow = nil }
        if let model = utilityModels.removeValue(forKey: ObjectIdentifier(window)) {
            model.stopPreview(); utilityWindows.removeAll { $0 === window }
        }
        // Dock 只跟随用户主动打开的主窗口；工具窗口还开着时也能回到后台身份。
        if window === settingsWindow {
            // 关闭后释放 SwiftUI 树，后台记录操作时不再重绘隐藏的工作台。
            settingsWindow = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let session = utilityModels[ObjectIdentifier(sender)], session.work.isWorking {
            session.work.cancel(closeAfterwards: true); return false
        }
        return pdfModels[ObjectIdentifier(sender)]?.isExporting != true
    }

    private func showImages(_ mode: ImageWorkspaceMode, urls: [URL], directory: URL) {
        let model = ImageWorkspaceModel(mode: mode, urls: urls, directory: directory)
        showUtility(title: mode.title, model: model, size: NSSize(width: 1080, height: 780)) { close in
            ImageWorkspaceView(model: model, close: close)
        }
    }
    private func showPDFStudio(_ mode: PDFStudioMode, source: URL, directory: URL) {
        let model = PDFStudioModel(mode: mode, source: source, directory: directory)
        showUtility(title: mode.title, model: model, size: NSSize(width: mode == .compress ? 1200 : 1080, height: 780)) { close in
            PDFStudioView(model: model, close: close)
        }
    }
    private func showUtility<Content: View>(title: String, model: UtilitySession, size: NSSize,
                                          content: (@escaping () -> Void) -> Content) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = title + " · 轻右"; window.titlebarAppearsTransparent = true; window.toolbarStyle = .unifiedCompact
        window.isReleasedWhenClosed = false; window.delegate = self
        window.contentViewController = NSHostingController(rootView: content { [weak window] in window?.performClose(nil) })
        window.minSize = NSSize(width: title == PDFStudioMode.compress.title ? 1040 : 900, height: 700)
        window.setContentSize(size)
        model.work.closeWindow = { [weak window] in window?.close() }
        model.work.onBusy = { [weak self] busy in
            guard let self else { return }
            self.store.pendingTasks += busy ? 1 : -1
            if busy { self.store.currentTask = title }
            else if self.store.pendingTasks == 0 { self.store.currentTask = "" }
        }
        model.work.onExport = { [weak self, weak window] outputs in
            guard let self, let first = outputs.first else { return }
            self.store.record(title, detail: "已生成 \(outputs.count) 个结果，原文件保留", output: first, notify: false)
            window?.close()
            if outputs.count == 1 { self.store.finishCreation(first, open: false) }
            else { NSWorkspace.shared.activateFileViewerSelecting(outputs) }
        }
        utilityModels[ObjectIdentifier(window)] = model; utilityWindows.append(window)
        window.center()
        presentTaskWindow(window)
    }

    private func showPDF(_ mode: PDFWorkspaceMode, urls: [URL], directory: URL) {
        let model = PDFWorkspaceModel(mode: mode, urls: urls, directory: directory)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = mode.title + " · 轻右"
        window.minSize = NSSize(width: 1040, height: 650)
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: PDFWorkspaceView(model: model, cancel: { [weak window] in window?.close() }))
        model.onBusy = { [weak self] busy in
            guard let self else { return }
            self.store.pendingTasks += busy ? 1 : -1
            if busy { self.store.currentTask = mode.title }
            else if self.store.pendingTasks == 0 { self.store.currentTask = "" }
        }
        model.onExport = { [weak self, weak window] outputs in
            guard let self, let first = outputs.first else { return }
            self.store.record(mode.title, detail: "已生成 \(outputs.count) 份 PDF，原文件保留", output: first, notify: false)
            window?.close()
            if mode == .merge || outputs.count == 1 { self.store.finishCreation(first, open: false, editName: true) }
            else { NSWorkspace.shared.activateFileViewerSelecting(outputs) }
        }
        pdfModels[ObjectIdentifier(window)] = model
        pdfWindows.append(window)
        window.center()
        presentTaskWindow(window)
    }
    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 760),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = Product.name
            // 使用系统交通灯和紧凑工具栏，保留关闭、最小化、全屏与窗口拖动行为。
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.backgroundColor = NSColor(QingYouStyle.surface)
            window.contentViewController = NSHostingController(rootView: SettingsView(store: store))
            window.minSize = NSSize(width: 840, height: 610)
            // HostingController 会先按最小布局测量；挂载后再设定首次打开的内容尺寸。
            window.setContentSize(NSSize(width: 1040, height: 760))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("QingYouSettings")
            settingsWindow = window
        }
        store.refreshExtensionStatus()
        NSApp.setActivationPolicy(.regular)
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    private func showRename(_ urls: [URL]) {
        renameWindow?.close()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 640),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "批量重命名 · 轻右"
        window.minSize = NSSize(width: 800, height: 570)
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: RenameView(urls: urls, apply: { [weak self, weak window] plan in
            self?.store.applyRename(plan)
            window?.close()
        }, cancel: { [weak window] in window?.close() }))
        window.center()
        presentTaskWindow(window)
        renameWindow = window
    }
    private func presentTaskWindow(_ window: NSWindow) {
        // accessory 应用仍可接收输入和显示工具窗口，不必为此加入 Dock。
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    private weak var editMenuItem: NSMenuItem?
    private var activeOrganizer: PDFStudioModel? {
        guard let window = NSApp.keyWindow,
              let model = utilityModels[ObjectIdentifier(window)] as? PDFStudioModel,
              model.mode == .organize else { return nil }
        return model
    }
    @objc private func undoPageEdit() { activeOrganizer?.undoEdit() }
    func menuNeedsUpdate(_ menu: NSMenu) {
        if let undo = editMenuItem, menu === undo.menu {
            // 只在页面整理窗口接管 ⌘Z，文本框保持系统的撤销响应链。
            let editing = activeOrganizer?.canUndoEdit == true
            undo.title = editing ? "撤销页面编辑" : "撤销"
            undo.target = editing ? self : nil
            undo.action = editing ? #selector(undoPageEdit) : Selector(("undo:"))
            return
        }
        menu.removeAllItems()
        menu.autoenablesItems = false
        func item(_ title: String, _ symbol: String, _ action: Selector) -> NSMenuItem {
            let row = NSMenuItem(title: title, action: action, keyEquivalent: "")
            row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            row.target = self
            menu.addItem(row)
            return row
        }
        if store.pendingTasks > 0 {
            menu.addItem(withTitle: "正在处理 \(store.pendingTasks) 项任务…", action: nil, keyEquivalent: "").isEnabled = false
        }
        _ = item("打开工作台", "square.grid.2x2", #selector(openWorkbench))
        if !store.configuration.pinnedTools.isEmpty {
            menu.addItem(.separator())
            for tool in store.configuration.pinnedTools {
                item(tool.title + "…", tool.symbol, #selector(runPinned(_:))).representedObject = tool.rawValue
            }
        }
        menu.addItem(.separator())
        _ = item("操作记录", "clock.arrow.circlepath", #selector(openHistory))
        let undo = NSMenuItem(title: "撤销上次移动 / 重命名", action: #selector(undoLast), keyEquivalent: "")
        undo.target = self
        undo.isEnabled = !store.undoMappings.isEmpty && store.pendingTasks == 0
        if undo.isEnabled { menu.addItem(undo) }
        item("通用设置…", "gearshape", #selector(openPreferences)).keyEquivalent = ","
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出轻右", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
    }
    private func navigate(_ page: SettingsPage) {
        store.selectedPage = page
        showSettings()
        NotificationCenter.default.post(name: .qingYouNavigate, object: nil)
    }
    @objc private func openWorkbench() { navigate(.tools) }
    @objc private func openPreferences() { navigate(.preferences) }
    @objc private func openHistory() { navigate(.history) }
    @objc private func runPinned(_ item: NSMenuItem) {
        guard let name = item.representedObject as? String, let tool = ToolCommand(rawValue: name),
              store.configuration.pinnedTools.contains(tool) else { return }
        store.execute(tool, useSelection: false)
    }
    @objc private func undoLast() { store.undoLastMoveOrRename() }
    @objc private func focusFeatureSearch() {
        showSettings()
        // 从系统菜单响应快捷键，窗口首次创建时也能等视图订阅完成再聚焦。
        DispatchQueue.main.async { NotificationCenter.default.post(name: .qingYouFocusSearch, object: nil) }
    }
    private func createMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settings = NSMenuItem(title: "轻右设置…", action: #selector(openPreferences), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出轻右", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let file = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let close = NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        close.keyEquivalentModifierMask = .command
        // target 留空，沿系统响应链关闭当前窗口，也尊重导出中的关闭保护。
        fileMenu.addItem(close)
        file.submenu = fileMenu
        main.addItem(file)
        let edit = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        let undo = NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(undo)
        editMenu.delegate = self
        editMenuItem = undo
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let search = NSMenuItem(title: "搜索轻右功能", action: #selector(focusFeatureSearch), keyEquivalent: "f")
        search.target = self
        editMenu.addItem(search)
        edit.submenu = editMenu
        main.addItem(edit)
        NSApp.mainMenu = main
    }
}
