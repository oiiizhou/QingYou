import AppKit
import PDFKit
import ImageIO
import UniformTypeIdentifiers
import CoreText

private struct WorkspaceFailure: Error { let message: String }
private func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
    if !value() { throw WorkspaceFailure(message: message) }
}
private func rejected(_ body: () throws -> Void) throws {
    do { try body() } catch { return }
    throw WorkspaceFailure(message: "应拒绝的输入被接受")
}
private func spin(_ condition: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(20)
    while !condition(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    try check(condition(), "后台处理超时")
}

@main struct WorkspaceTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("QingYou-workspaces-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        var passed = 0
        func test(_ title: String, _ body: () throws -> Void) throws {
            try body(); passed += 1; print("✓ \(title)"); fflush(stdout)
        }
        func fixture(_ name: String, width: Int = 800, height: Int = 600,
                     color: NSColor = .red, properties: [String: Any] = [:], transparent: Bool = false) throws -> URL {
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            if !transparent { context.setFillColor(color.cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: height)) }
            let image = context.makeImage()!
            let url = root.appendingPathComponent(name)
            // 独立夹具保留指定方向，测试读取和重编码时是否正确归一化。
            let data = NSMutableData()
            let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw WorkspaceFailure(message: "夹具生成失败") }
            try (data as Data).write(to: url)
            return url
        }
        let red = try fixture("红色.jpg")
        let blue = try fixture("蓝色.jpg", color: .blue)
        let metadata = try fixture("有方向与位置.jpg", properties: [
            kCGImagePropertyOrientation as String: 6,
            kCGImagePropertyGPSDictionary as String: ["Latitude": 37.3, "LatitudeRef": "N", "Longitude": 122.0, "LongitudeRef": "W"],
            kCGImagePropertyExifDictionary as String: ["DateTimeOriginal": "2026:10:25 12:00:00", "FNumber": 2.8],
            kCGImagePropertyTIFFDictionary as String: ["Model": "QingYou Test Camera"],
            kCGImagePropertyIPTCDictionary as String: ["City": "示例地点", "CopyrightNotice": "QingYou Test Rights"]
        ])
        let pdfURL = root.appendingPathComponent("原始文档.pdf")
        let pdfData = NSMutableData()
        let consumer = CGDataConsumer(data: pdfData)!
        let pdfContext = CGContext(consumer: consumer, mediaBox: nil, nil)!
        for index in 1...3 {
            pdfContext.beginPDFPage(nil)
            let attributed = NSAttributedString(string: "LOCAL PAGE \(index)", attributes: [.font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.black])
            let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
            pdfContext.textPosition = CGPoint(x: 30, y: 300); CTLineDraw(line, pdfContext)
            pdfContext.endPDFPage()
        }
        pdfContext.closePDF(); try (pdfData as Data).write(to: pdfURL)

        try test("固定工具兼容旧设置，忽略未知项、重复项与已下架工具") {
            let url = root.appendingPathComponent("pins.json")
            var config = Configuration()
            try ConfigurationStore.save(config, to: url)
            config = try ConfigurationStore.load(from: url)
            try check(config.pinnedTools == [.resize, .mergePDF, .pdfText], "新用户默认值出错")
            config.pinnedToolIDs = ["future", "ocr", "ocr", "rename"]
            config.togglePin(.compressPDF)
            try ConfigurationStore.save(config, to: url)
            config = try ConfigurationStore.load(from: url)
            try check(config.pinnedTools == [.ocr, .compressPDF], "固定顺序或去重出错")
            for tool in config.pinnedTools { config.togglePin(tool) }
            try ConfigurationStore.save(config, to: url)
            let restored = try ConfigurationStore.load(from: url)
            try check(restored.pinnedTools.isEmpty, "清空固定后意外恢复默认")
        }
        try test("选区去重保留顺序，同名前缀和符号链接不误吞子项") {
            let folder = root.appendingPathComponent("作品")
            let neighbor = root.appendingPathComponent("作品集/图.png")
            let link = root.appendingPathComponent("别名")
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.createSymbolicLink(at: link, withDestinationURL: folder)
            let child = folder.appendingPathComponent("子目录/图.png")
            let throughLink = link.appendingPathComponent("图.png")
            let urls = [child, neighbor, folder, red, red, link, throughLink]
            try check(FileOperations.normalizedSelection(urls) == [neighbor, folder, red, link, throughLink], "选区层级处理错误")
        }
        try test("工作台替换选择和清空历史不会删除原件或重写已有配置") {
            let config = root.appendingPathComponent("workbench.json")
            let history = root.appendingPathComponent("records.json")
            try ConfigurationStore.save(Configuration(), to: config)
            let identity = try FileIdentity.read(config)
            let store = AppStore(configurationURL: config, historyURL: history, integratesWithFinder: false)
            let current = try FileIdentity.read(config)
            try check(identity == current, "启动时改写了设置")
            store.stageFiles([red, blue])
            try check(store.stagedProfile.allImages, "选区类型错误")
            store.stagedFiles = [pdfURL]
            try check(store.stagedProfile.allPDFs && !store.stagedProfile.allImages, "选区类型未更新")
            store.record("测试", detail: "副本", output: red)
            store.clearHistory()
            let entries = try JSONDecoder().decode([ActivityEntry].self, from: Data(contentsOf: history))
            try check(entries.isEmpty && store.activities.isEmpty && store.latestFeedback == nil && fm.fileExists(atPath: red.path), "清空行为异常")
        }
        try test("最近工具按成功时间去重，忽略失败项并随记录清空") {
            let store = AppStore(configurationURL: root.appendingPathComponent("recent.json"),
                                 historyURL: root.appendingPathComponent("recents.json"), integratesWithFinder: false)
            store.record("调整图片", detail: "", notify: false)
            store.record("合并 PDF", detail: "", notify: false)
            store.record("调整图片", detail: "", notify: false)
            store.record("压缩 PDF", detail: "", failed: true, notify: false)
            try check(store.recentTools == [.resize, .mergePDF], "最近工具顺序或去重异常")
            store.clearHistory()
            try check(store.recentTools.isEmpty, "清空记录后残留使用信息")
        }
        try test("分批添加文件时保留原顺序并去重，选择数量决定 PDF 工具") {
            let store = AppStore(configurationURL: root.appendingPathComponent("append.json"),
                                 historyURL: root.appendingPathComponent("append-records.json"), integratesWithFinder: false)
            let extra = root.appendingPathComponent("追加样本.pdf")
            try fm.copyItem(at: pdfURL, to: extra)
            store.stageFiles([pdfURL])
            try check(ToolCommand.splitPDF.accepts(store.stagedProfile), "单个 PDF 不能拆分")
            store.stageFiles([extra, pdfURL], appending: true)
            try check(store.stagedFiles == [pdfURL, extra] && ToolCommand.mergePDF.accepts(store.stagedProfile), "追加后顺序或工具错误")
            try check(!ToolCommand.splitPDF.accepts(store.stagedProfile), "多选时仍可拆分")
            store.stageFiles([red, blue])
            try check(store.stagedFiles == [red, blue] && store.stagedProfile.allImages, "重新选择应完整替换")
        }
        try test("长边预设保持比例、小图不放大且保留格式选择") {
            let model = ImageWorkspaceModel(mode: .resize, urls: [red], directory: root)
            model.options.output = .png
            model.fit(longEdge: 640)
            try spin { !model.preparing }
            try check(model.resultDimensions == "640 × 480" && model.options.output == .png, "长边预设失效")
            model.fit(longEdge: 1920)
            try spin { !model.preparing }
            try check(model.resultDimensions == "800 × 600", "预设放大了小图")
        }
        try test("图片 PDF 选中跳页不重建，删除当前图片才重建") {
            let model = ImageWorkspaceModel(mode: .pdf, urls: [red, blue], directory: root)
            try spin { !model.preparing }
            let first = model.pdf
            model.selected = blue
            try check(first != nil && first === model.pdf && !model.preparing && model.selectedPage == 1, "预览被重新生成")
            model.remove(blue)
            try spin { !model.preparing }
            try check(model.selected == red && model.pdf?.pageCount == 1, "删除后仍显示旧页面")
        }
        try test("原尺寸纸张预览与导出一致，不受隐藏页边距影响") {
            let large = try fixture("大图.jpg", width: 2400, height: 1600)
            var paper = ImagePDFOptions(); paper.paper = .original; paper.margin = -1
            let sizes = try [true, false].map { preview in
                try PDFStudioOperations.imageDocument([large], options: paper, preview: preview, cancellation: WorkCancellation(),
                    progress: { _, _ in }).page(at: 0)?.bounds(for: .mediaBox).size
            }
            try check(sizes[0] == CGSize(width: 2400, height: 1600) && sizes[0] == sizes[1], "预览改变纸张尺寸")
        }
        try test("页面编辑可以逐步撤销旋转、删除、移动、插入") {
            let model = PDFStudioModel(mode: .organize, source: pdfURL, directory: root)
            try spin { !model.loading && !model.preparing }
            let ids = model.pages.map(\.id)
            model.rotate(ids[1]); model.remove(ids[0]); model.move(ids[1], by: 1)
            try spin { !model.preparing }
            model.insert([pdfURL])
            try spin { !model.preparing }
            try check(model.pages.count == 5 && model.canUndoEdit, "插入失败")
            for _ in 0..<4 { model.undoEdit() }
            try spin { !model.preparing }
            try check(model.pages.map(\.id) == ids && model.selected == ids[0] && !model.canUndoEdit &&
                      model.pages[1].rotation == 0 && model.canExport, "页面或选区未完整还原")
            model.insert([root.appendingPathComponent("不存在.pdf")])
            try spin { !model.preparing }
            try check(model.work.message != nil && model.canExport && model.pages.count == 3, "插入失败锁住保存")
        }
        try test("页码失效立即清空旧文字，修复后可再次导出") {
            let model = PDFStudioModel(mode: .text, source: pdfURL, directory: root)
            try spin { !model.loading && !model.preparing }
            try check(model.previewText.contains("LOCAL PAGE 3"), "文字预览缺失")
            model.range = "10"
            try check(model.previewText.isEmpty && !model.canExport, "输入期间残留文字")
            try spin { !model.preparing }
            try check(model.previewText.isEmpty && model.message != nil && !model.canExport, "无效范围仍可导出")
            model.range = "2"
            try spin { !model.preparing }
            try check(model.canExport && model.previewText.contains("LOCAL PAGE 2"), "修正范围后未恢复")
        }
        try test("合并窗口切换原件复用结果，调整顺序后重建") {
            let second = root.appendingPathComponent("附录.pdf")
            try fm.copyItem(at: pdfURL, to: second)
            let model = PDFWorkspaceModel(mode: .merge, urls: [pdfURL, second], directory: root)
            try spin { model.canExport }
            let preview = model.resultPreview
            model.selectedInput = model.files[1].id; model.schedulePreview()
            try spin { model.canExport }
            try check(model.resultPreview === preview, "切换原件重建了合并结果")
            model.move(model.files[0].id, by: 1)
            try spin { model.canExport }
            try check(model.resultPreview !== preview && model.files[0].url == second, "顺序更新未生效")
        }
        try test("上传上限支持十进制 MB、KB 和三位小数，拒绝非法输入") {
            try check(SizeLimit(value: "1.025", unit: .mb).bytes == 1_025_000, "MB 边界错误")
            try check(SizeLimit(value: "0.5", unit: .kb).bytes == 500, "KB 边界错误")
            for value in ["", "0", "-1", "nan", "2..1", "1.0011", "1e6", "1001", String(repeating: "9", count: 50)] {
                try rejected { _ = try SizeLimit(value: value, unit: .mb).validated() }
            }
        }
        try test("固定宽高和长边按旋转后的比例计算，不暗中放大") {
            var opts = ImageAdjustment()
            opts.width = 320; opts.height = 240
            opts.sizing = .fixedWidth
            let landscape = try opts.dimensions(width: 800, height: 600)
            try check(landscape == (320, 240), "固定宽度错误")
            opts.quarterTurns = 1
            opts.sizing = .fixedHeight
            let portrait = try opts.dimensions(width: 800, height: 600)
            try check(portrait == (180, 240), "固定高度错误")
            opts.sizing = .longEdge
            let edge = try opts.dimensions(width: 800, height: 600)
            try check(edge == (240, 320), "长边方向错误")
            opts.sizing = .crop
            try rejected { _ = try opts.dimensions(width: 80, height: 60) }
            opts.allowUpscale = true
            let large = try opts.dimensions(width: 80, height: 60)
            try check(large == (320, 240), "裁切尺寸错误")
        }
        try test("居中裁切不拉伸并实际写出目标像素") {
            let canvas = CGContext(data: nil, width: 600, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            canvas.setFillColor(NSColor.red.cgColor); canvas.fill(CGRect(x: 0, y: 0, width: 600, height: 200))
            canvas.setFillColor(NSColor.blue.cgColor); canvas.fill(CGRect(x: 200, y: 0, width: 200, height: 200))
            let url = root.appendingPathComponent("三色.png")
            try ImageProcessing.encode(canvas.makeImage()!, type: .png, quality: 1).write(to: url)
            var opts = ImageAdjustment(); opts.sizing = .crop; opts.width = 120; opts.height = 120
            let result = try ImageProcessing.export([url], options: opts, in: root, cancellation: WorkCancellation()) { _, _ in }
            let image = NSBitmapImageRep(cgImage: try ImageProcessing.decoded(result[0]))
            try check(image.pixelsWide == 120 && image.pixelsHigh == 120, "目标像素未写入")
            try check((image.colorAt(x: 6, y: 55)?.blueComponent ?? 0) > 0.9, "边缘被拉伸到画布内")
        }
        // 高频纹理让固定质量编码超限，触发质量搜索和图片版 PDF 路径。
        let grid = CGContext(data: nil, width: 960, height: 720, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        var seed: UInt32 = 113
        for y in stride(from: 0, to: 720, by: 3) {
            for x in stride(from: 0, to: 960, by: 3) {
                seed = seed &* 1664525 &+ 1013904223
                grid.setFillColor(CGColor(gray: CGFloat(seed >> 24) / 255, alpha: 1))
                grid.fill(CGRect(x: x, y: y, width: 3, height: 3))
            }
        }
        let textured = root.appendingPathComponent("纹理.png")
        try ImageProcessing.encode(grid.makeImage()!, type: .png, quality: 1).write(to: textured)
        try test("图片按每张体积限制导出，质量自动降低且保留像素") {
            var opts = ImageAdjustment(); opts.output = .jpeg; opts.limitSize = true
            opts.limit = SizeLimit(value: "250", unit: .kb)
            let out = try ImageProcessing.export([textured, red], options: opts, in: root, cancellation: WorkCancellation()) { _, _ in }
            let info = try out.map { try ImageProcessing.details($0) }
            print("JPEG bytes:", info.map { $0.bytes })
            try check(info.count == 2 && info.allSatisfy { $0.bytes <= 250_000 }, "图片超限")
            try check(info[0].width == 960 && info[0].height == 720, "自动压缩改变了像素")
        }
        try test("第二张图无法满足上限时不留下第一张副本") {
            var opts = ImageAdjustment(); opts.output = .png; opts.limitSize = true
            opts.limit = SizeLimit(value: "50", unit: .kb)
            let folder = root.appendingPathComponent("超限测试")
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try rejected { _ = try ImageProcessing.export([red, textured], options: opts, in: folder, cancellation: WorkCancellation()) { _, _ in } }
            let files = try fm.contentsOfDirectory(atPath: folder.path)
            try check(files.isEmpty, "残留输出")
        }
        try test("PDF 已达标时保留原始字节，修改上限后旧预览失效") {
            let data = try Data(contentsOf: pdfURL)
            let output = try PDFStudioOperations.limitedPDF(pdfURL, limit: data.count, allowRaster: false, cancellation: WorkCancellation()) { _ in }
            try check(!output.rasterized && output.data == data, "已达标的原件发生变化")
            let model = PDFStudioModel(mode: .compress, source: pdfURL, directory: root)
            model.useLimit = true
            try spin { model.canExport }
            model.limit.value = "0"
            try check(!model.canExport && model.preview == nil, "沿用上一次达标结果")
            try spin { !model.preparing }
            try check(model.message != nil && !model.canExport, "无效上限仍然允许输出")
        }
        try test("扫描 PDF 需要明确许可才生成图片版，页数、旋转方向和文件上限正确") {
            let url = root.appendingPathComponent("扫描.pdf")
            let doc = PDFDocument()
            let page = PDFPage(image: NSImage(cgImage: grid.makeImage()!, size: NSSize(width: 960, height: 720)))!
            page.rotation = 90; doc.insert(page, at: 0)
            doc.insert(PDFPage(image: NSImage(cgImage: grid.makeImage()!, size: NSSize(width: 960, height: 720)))!, at: 1)
            try doc.dataRepresentation()!.write(to: url)
            let source = try Data(contentsOf: url)
            let limit = 80_000
            try rejected { _ = try PDFStudioOperations.limitedPDF(url, limit: limit, allowRaster: false, cancellation: WorkCancellation()) { _ in } }
            let output = try PDFStudioOperations.limitedPDF(url, limit: limit, allowRaster: true, cancellation: WorkCancellation()) { _ in }
            print("PDF bytes:", source.count, "->", output.data.count)
            let copy = PDFDocument(data: output.data)!
            try check(output.rasterized && output.data.count <= limit && copy.pageCount == 2, "图片版输出有误")
            let box = copy.page(at: 0)!.bounds(for: .cropBox)
            try check(box.height > box.width, "旋转方向丢失")
            let outputImage = NSBitmapImageRep(cgImage: try PDFStudioOperations.render(copy.page(at: 0)!, dpi: 72))
            let pixel = outputImage.colorAt(x: 100, y: 100)?.usingColorSpace(.deviceRGB)
            try check((pixel?.redComponent ?? 1) < 0.98, "图片版页面空白")
            let unchanged = try Data(contentsOf: url)
            try check(unchanged == source, "原 PDF 被改变")
            let cancelled = WorkCancellation(); cancelled.cancel()
            try rejected { _ = try PDFStudioOperations.limitedPDF(url, limit: limit, allowRaster: true, cancellation: cancelled) { _ in } }
        }
        try test("图片尺寸支持范围、百分比、自定义拉伸与不放大") {
            var options = ImageAdjustment(); options.width = 300; options.height = 300
            let fit = try options.dimensions(width: 800, height: 600)
            try check(fit.0 == 300 && fit.1 == 225, "范围缩放失真")
            options.sizing = .percent; options.percent = 50
            let percentage = try options.dimensions(width: 800, height: 600)
            try check(percentage.0 == 400 && percentage.1 == 300, "百分比错误")
            options.percent = 200
            let noUpscale = try options.dimensions(width: 800, height: 600)
            try check(noUpscale.0 == 800 && noUpscale.1 == 600, "未经允许放大")
            options.sizing = .custom; options.keepRatio = false
            let custom = try options.dimensions(width: 800, height: 600)
            try check(custom.0 == 300 && custom.1 == 300, "自定义尺寸未独立设置")
            options.keepRatio = true; options.height = 10
            let linked = try options.dimensions(width: 800, height: 600)
            try check(linked.0 == 300 && linked.1 == 225, "锁定比例的自定义尺寸未按宽度缩放")
        }
        try test("无效或过大像素在创建画布之前拒绝") {
            var options = ImageAdjustment(); options.width = 0
            try rejected { _ = try options.dimensions(width: 800, height: 600) }
            options.width = 30_000; options.height = 30_000; options.allowUpscale = true
            try rejected { _ = try options.dimensions(width: 800, height: 600) }
        }
        try test("图片信息区分 EXIF 方向、拍摄时间与 GPS 符号") {
            let info = try ImageProcessing.details(metadata)
            try check(info.width == 600 && info.height == 800, "方向未反映在显示像素中")
            try check(info.latitude == 37.3 && info.longitude == -122, "GPS 经度符号错误")
            try check(info.rows.contains { $0.0 == "拍摄时间" && $0.1.contains("未记录时区") }, "拍摄时区被推测")
            let missing = try ImageProcessing.details(red)
            try check(missing.mapURL == nil, "无 GPS 图片产生了地图位置")
        }
        try test("方向归一化后实际输出像素正确，位置删除不影响原件") {
            var options = ImageAdjustment(); options.sizing = .percent; options.percent = 100; options.removeLocation = true
            let original = try Data(contentsOf: metadata)
            let outputs = try ImageProcessing.export([metadata], options: options, in: root, cancellation: WorkCancellation(), progress: { _, _ in })
            let info = try ImageProcessing.details(outputs[0])
            try check(info.width == 600 && info.height == 800 && info.latitude == nil && info.longitude == nil, "副本像素或位置不正确")
            let destination = CGImageSourceCreateWithURL(outputs[0] as CFURL, nil)!
            let properties = CGImageSourceCopyPropertiesAtIndex(destination, 0, nil) as! [String: Any]
            let iptc = properties[kCGImagePropertyIPTCDictionary as String] as? [String: Any] ?? [:]
            try check(iptc["City"] == nil && iptc["CopyrightNotice"] as? String == "QingYou Test Rights", "位置删除误删了版权或仍保留地点")
            let unchanged = try Data(contentsOf: metadata)
            try check(original == unchanged, "原始照片被修改")
        }
        try test("JPEG 将透明像素铺白，PNG 保留透明通道") {
            let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let image = ctx.makeImage()!
            let jpeg = try ImageProcessing.encode(image, type: .jpeg, quality: 0.9)
            let rep = NSBitmapImageRep(data: jpeg)!
            let color = rep.colorAt(x: 8, y: 8)!.usingColorSpace(.deviceRGB)!
            try check(color.redComponent > 0.95 && color.greenComponent > 0.95 && color.blueComponent > 0.95, "透明 JPEG 变黑")
            let png = NSBitmapImageRep(data: try ImageProcessing.encode(image, type: .png, quality: 1))!
            try check(png.colorAt(x: 8, y: 8)!.alphaComponent < 0.01, "PNG 失去透明通道")
        }
        try test("混合图片原格式不静默转换，明确选择 PNG 后可导出") {
            let bmp = root.appendingPathComponent("不同格式.bmp")
            try ImageProcessing.encode(ImageProcessing.decoded(red), type: .bmp, quality: 1).write(to: bmp)
            let bmpDetails = try ImageProcessing.details(bmp)
            try check(bmpDetails.type == .bmp, "未按实际文件内容识别格式")
            let before = Set(try fm.contentsOfDirectory(atPath: root.path))
            try rejected { _ = try ImageProcessing.export([red, bmp], options: ImageAdjustment(), in: root, cancellation: WorkCancellation(), progress: { _, _ in }) }
            let after = Set(try fm.contentsOfDirectory(atPath: root.path))
            try check(after == before, "格式被静默转换或留下半套输出")
            let model = ImageWorkspaceModel(mode: .resize, urls: [red, bmp], directory: root)
            try spin { !model.preparing }
            try check(model.message?.contains("不同格式.bmp") == true && model.preview == nil, "未在确认前告知混合图片格式限制")
            model.options.output = .png; try spin { !model.preparing }
            try check(model.message == nil && model.preview != nil, "明确选择格式后未恢复")
            let outputs = try ImageProcessing.export([bmp], options: model.options, in: root, cancellation: WorkCancellation(), progress: { _, _ in })
            let pngDetails = try ImageProcessing.details(outputs[0])
            try check(pngDetails.type == .png, "实际输出格式不符")
            model.stopPreview()
        }
        try test("图片批处理取消不留下半套文件，同名结果保留两份") {
            var options = ImageAdjustment(); options.width = 100; options.height = 100
            let before = Set(try fm.contentsOfDirectory(atPath: root.path))
            let token = WorkCancellation()
            try rejected { _ = try ImageProcessing.export([red, blue], options: options, in: root, cancellation: token, progress: { _, _ in token.cancel() }) }
            let after = Set(try fm.contentsOfDirectory(atPath: root.path))
            try check(before == after, "取消后残留输出或暂存目录")
            let a = try ImageProcessing.export([red], options: options, in: root, cancellation: WorkCancellation(), progress: { _, _ in })
            let b = try ImageProcessing.export([red], options: options, in: root, cancellation: WorkCancellation(), progress: { _, _ in })
            try check(a[0] != b[0], "同名图片被覆盖")
        }
        try test("剪贴板文字和图片保存为真实文件，不改变剪贴板") {
            let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
            board.setString("中文与 emoji 📝\n第二行", forType: .string)
            let count = board.changeCount
            let textURL = try ClipboardFile.read(board).save(in: root)
            let string = try String(contentsOf: textURL, encoding: .utf8)
            try check(string == "中文与 emoji 📝\n第二行" && board.changeCount == count, "文字或剪贴板被修改")
            board.clearContents(); board.setData(try Data(contentsOf: red), forType: .tiff)
            let imageURL = try ClipboardFile.read(board).save(in: root)
            let image = try ImageProcessing.details(imageURL)
            try check(imageURL.pathExtension == "png" && image.width == 800 && image.height == 600, "未生成有效 PNG")
            board.setString("# Markdown 标题", forType: .string)
            let markdown = try ClipboardFile.read(board, textOnly: true).save(in: root, markdown: true)
            let markdownText = try String(contentsOf: markdown, encoding: .utf8)
            try check(markdown.pathExtension == "md" && markdownText == "# Markdown 标题", "显式 Markdown 选择仍保存了图片")
            board.clearContents(); board.writeObjects([red as NSURL])
            try check(!ClipboardFile.canRead(board), "已有文件不应走粘贴为文件")
            try rejected { _ = try ClipboardFile.read(board) }
        }
        try test("图片生成 PDF 保留顺序、纸张和图片比例") {
            let doc = try PDFStudioOperations.imageDocument([red, blue], options: ImagePDFOptions(), cancellation: WorkCancellation(), progress: { _, _ in })
            try check(doc.pageCount == 2, "图片 PDF 页数错误")
            let box = doc.page(at: 0)!.bounds(for: .mediaBox)
            try check(abs(box.width - 595.28) < 1 && abs(box.height - 841.89) < 1, "A4 纸张错误")
            for (index, redExpected) in [(0, true), (1, false)] {
                let cgImage = try PDFStudioOperations.render(doc.page(at: index)!, dpi: 72)
                let rep = NSBitmapImageRep(cgImage: cgImage)
                let color = rep.colorAt(x: cgImage.width / 2, y: cgImage.height / 2)!.usingColorSpace(.deviceRGB)!
                try check(redExpected ? color.redComponent > 0.8 : color.blueComponent > 0.8, "PDF 图片顺序被更改")
            }
        }
        try test("PDF 页面重排、删除和旋转保留文字与原件") {
            let originalData = try Data(contentsOf: pdfURL)
            var choices = try PDFStudioOperations.pageChoices(pdfURL)
            choices[2].rotation = 90
            let document = try PDFStudioOperations.organized([choices[2], choices[0]], cancellation: WorkCancellation())
            try check(document.pageCount == 2 && document.page(at: 0)!.rotation == 90, "顺序、删除或旋转未生效")
            try check(document.page(at: 0)!.string?.contains("LOCAL PAGE 3") == true && document.page(at: 1)!.string?.contains("LOCAL PAGE 1") == true, "文字或页序丢失")
            let dataAfter = try Data(contentsOf: pdfURL)
            try check(dataAfter == originalData, "原 PDF 被修改")
        }
        try test("系统压缩保留页数与可选择的文字") {
            if #available(macOS 13.4, *) {
                let data = try PDFStudioOperations.compressed(pdfURL, mode: .smaller, cancellation: WorkCancellation())
                let document = PDFDocument(data: data)!
                try check(document.pageCount == 3 && document.page(at: 1)!.string?.contains("LOCAL PAGE 2") == true, "压缩将文字栅格化或丢页")
            }
        }
        try test("PDF 按范围导出页面图片，分辨率和文件夹命名有效") {
            let outputs = try PDFStudioOperations.exportImages(pdfURL, range: "3,1", format: .png, dpi: 144, in: root, cancellation: WorkCancellation(), progress: { _, _ in })
            let names = Set(try fm.contentsOfDirectory(atPath: outputs[0].path))
            try check(names == ["0001-原第3页.png", "0002-原第1页.png"], "导出范围或文件排序错误")
            let info = try ImageProcessing.details(outputs[0].appendingPathComponent("0002-原第1页.png"))
            let page = try PDFOperations.read(pdfURL).page(at: 0)!.bounds(for: .cropBox)
            try check(abs(Double(info.width) - page.width * 2) < 2, "导出 DPI 不正确")
            let source = try PDFOperations.read(pdfURL)
            for (name, index) in [("0001-原第3页.png", 2), ("0002-原第1页.png", 0)] {
                let actual = NSBitmapImageRep(cgImage: try ImageProcessing.decoded(outputs[0].appendingPathComponent(name)))
                let expected = NSBitmapImageRep(cgImage: try PDFStudioOperations.render(source.page(at: index)!, dpi: 144))
                // 对比文字所在区域的像素，确保文件名与实际页面对应。
                for y in stride(from: 950, to: 1000, by: 3) {
                    for x in stride(from: 60, to: 450, by: 3) {
                        let a = actual.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                        let b = expected.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                        try check(abs(a.redComponent - b.redComponent) < 0.02, "导出文件内容与页码不对应")
                    }
                }
            }
        }
        try test("PDF 文字范围与顺序正确，不选择 OCR 时不调用识别") {
            let text = try PDFStudioOperations.extractText(pdfURL, range: "3,1", recognizeScans: false, cancellation: WorkCancellation(), progress: { _, _ in })
            try check(text.contains("LOCAL PAGE 3") && text.contains("LOCAL PAGE 1") && !text.contains("LOCAL PAGE 2"), "文字范围错误")
            try check(text.range(of: "LOCAL PAGE 3")!.lowerBound < text.range(of: "LOCAL PAGE 1")!.lowerBound, "文字顺序错误")
        }
        try test("工作台过期预览不能覆盖新参数，错误参数可修正") {
            let model = ImageWorkspaceModel(mode: .resize, urls: [red], directory: root)
            model.options.width = 600; model.options.height = 600
            model.options.width = 200; model.options.height = 200
            try spin { !model.preparing }
            try check(model.resultDimensions == "200 × 150", "旧预览覆盖最新参数")
            model.options.width = 0; try spin { !model.preparing }
            try check(model.message != nil, "无效尺寸没有行内错误")
            model.options.width = 400; try spin { !model.preparing }
            try check(model.message == nil && model.resultDimensions == "267 × 200", "修正后没有恢复预览")
            model.stopPreview()
        }
        try test("长任务取消平衡忙碌状态，且不会提交输出") {
            let state = LocalWorkState(); var busy: [Bool] = []; var exported = false
            state.onBusy = { busy.append($0) }; state.onExport = { _ in exported = true }
            state.start("取消测试") { token, progress in
                for index in 0..<100 { try token.check(); progress(index, 100); Thread.sleep(forTimeInterval: 0.001) }
                return [red]
            }
            state.cancel(); try spin { !state.isWorking }
            try check(busy == [true, false] && !exported && state.status.contains("已取消"), "取消状态或回调不正确")
        }
        try test("原生插入位置正确映射页面与图片的导出顺序") {
            let pdf = PDFStudioModel(mode: .organize, source: pdfURL, directory: root)
            try spin { !pdf.loading && !pdf.preparing }
            let id = pdf.pages[0].id.uuidString
            pdf.move(id, to: 3); try spin { !pdf.preparing }
            try check(pdf.pages.map(\.index) == [1, 2, 0] && pdf.preview?.page(at: 0)?.string?.contains("LOCAL PAGE 2") == true, "页面拖动位置未反映到预览")
            pdf.move(id, to: 0); try spin { !pdf.preparing }
            try check(pdf.pages.map(\.index) == [0, 1, 2], "向上移动位置错误")
            let images = ImageWorkspaceModel(mode: .pdf, urls: [red, blue], directory: root)
            try spin { !images.preparing }
            images.move(red.absoluteString, to: 2); try spin { !images.preparing }
            try check(images.files == [blue, red] && images.pdf?.pageCount == 2, "图片拖动位置未反映到 PDF")
            pdf.stopPreview(); images.stopPreview()
        }
        try test("右键请求进入独立工具窗口，不提前处理文件") {
            let store = AppStore(configurationURL: root.appendingPathComponent("settings.json"), historyURL: root.appendingPathComponent("history.json"), integratesWithFinder: false, pasteboard: NSPasteboard.withUniqueName())
            var images: [ImageWorkspaceMode] = []; var pdfs: [PDFStudioMode] = []
            store.presentImages = { mode, _, _ in images.append(mode) }
            store.presentPDFStudio = { mode, _, _ in pdfs.append(mode) }
            for action in [ActionKind.imageResize, .imageInfo, .imagesPDF] { store.perform(.init(action: action, paths: [red.path], directory: root.path)) }
            for action in [ActionKind.pdfCompress, .pdfOrganize, .pdfImages, .pdfText] { store.perform(.init(action: action, paths: [pdfURL.path], directory: root.path)) }
            try check(images == [.resize, .information, .pdf] && pdfs == [.compress, .organize, .images, .text] && store.pendingTasks == 0, "请求没有正确进入工具窗口")
            store.pasteboard.releaseGlobally()
        }
        print("\n工作台测试：\(passed) 项通过，0 项失败。")
    }
}
