import AppKit
import PDFKit

struct PDFSizeResult {
    let data: Data
    let rasterized: Bool
    let note: String
}

extension PDFStudioOperations {
    /// 每一步都对完整 PDF 计数，最终直接保存此处校验过的数据。
    static func limitedPDF(_ source: URL, limit: Int, allowRaster: Bool, cancellation: WorkCancellation,
                           status: (String) -> Void) throws -> PDFSizeResult {
        try cancellation.check()
        guard limit > 0 else { throw FileOperationError.message("请输入有效的大小上限。") }
        let document = try PDFOperations.read(source)
        let originalSize = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        if originalSize > 0 && originalSize <= limit {
            let data = try Data(contentsOf: source)
            if data.count <= limit {
                return PDFSizeResult(data: data, rasterized: false, note: "原件已符合上限，无需压缩。保存时只复制原件。")
            }
        }
        var smallest: Int?
        if #available(macOS 13.4, *) {
            for mode in [PDFCompression.quality, .screen, .smaller] {
                try cancellation.check()
                status("保留文字 · " + mode.title)
                let candidate = try autoreleasepool {
                    try compressed(source, mode: mode, cancellation: cancellation)
                }
                if candidate.count <= limit {
                    return PDFSizeResult(data: candidate, rasterized: false, note: "已达标 · " + mode.title + "，保留文字和矢量。")
                }
                smallest = min(smallest ?? Int.max, candidate.count)
            }
        } else if !allowRaster {
            throw FileOperationError.message("保留文字的优化需要 macOS 13.4 或以上。")
        }

        guard allowRaster else {
            let best = ByteCountFormatter.string(fromByteCount: Int64(min(smallest ?? originalSize, originalSize)), countStyle: .file)
            throw FileOperationError.message("保留文字时最小约为 \(best)。请提高上限，或允许转为图片版。")
        }
        // 只有明确同意后才将页面转为图片。逐页释放画布，超出上限就结束本轮。
        let levels: [(Double, Double)] = [(200, 0.88), (160, 0.80), (128, 0.72), (108, 0.60),
                                          (90, 0.53), (72, 0.45), (55, 0.37), (40, 0.30), (32, 0.23), (26, 0.18), (22, 0.15)]
        for (dpi, quality) in levels {
            try cancellation.check()
            let data = try autoreleasepool {
                try imageCopy(document, limit: limit, dpi: dpi, quality: quality, cancellation: cancellation, status: status)
            }
            if let data, data.count <= limit, let output = PDFDocument(data: data), output.pageCount == document.pageCount {
                try cancellation.check()
                let warning = dpi < 72 ? "低分辨率，小字可能模糊。建议提高上限。" : "请放大检查小字。"
                return PDFSizeResult(data: data, rasterized: true, note: "已达标 · 图片版，最高 \(Int(dpi)) DPI。" + warning)
            }
        }
        throw FileOperationError.message("图片版仍无法达到上限。请提高上限或先拆分文档。")
    }

    private static func imageCopy(_ document: PDFDocument, limit: Int, dpi: Double, quality: Double,
                                  cancellation: WorkCancellation, status: (String) -> Void) throws -> Data? {
        let buffer = NSMutableData()
        guard let consumer = CGDataConsumer(data: buffer),
              let pdf = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            throw FileOperationError.message("无法创建 PDF 副本。")
        }
        var finished = false
        defer { if !finished { pdf.closePDF() } }
        for index in 0..<document.pageCount {
            try cancellation.check()
            if index % 10 == 0 { status("图片版 · \(Int(dpi)) DPI · 第 \(index + 1) / \(document.pageCount) 页") }
            try autoreleasepool {
                guard let page = document.page(at: index) else { throw FileOperationError.message("无法读取第 \(index + 1) 页。") }
                let box = page.bounds(for: .cropBox)
                let swap = page.rotation % 180 != 0
                var rect = CGRect(x: 0, y: 0, width: swap ? box.height : box.width, height: swap ? box.width : box.height)
                guard rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0,
                      max(rect.width, rect.height) <= 100_000 else { throw FileOperationError.message("页面尺寸无效。") }
                let scale = min(dpi / 72, 4200 / max(rect.width, rect.height))
                let width = max(1, Int((rect.width * scale).rounded()))
                let height = max(1, Int((rect.height * scale).rounded()))
                guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
                    throw FileOperationError.message("页面画布创建失败。")
                }
                ctx.setFillColor(CGColor(gray: 1, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                ctx.scaleBy(x: CGFloat(width) / rect.width, y: CGFloat(height) / rect.height)
                page.draw(with: .cropBox, to: ctx)
                try cancellation.check()
                guard let bitmap = ctx.makeImage() else { throw FileOperationError.message("页面渲染失败。") }
                let jpeg = try ImageProcessing.encode(bitmap, type: .jpeg, quality: quality)
                guard let provider = CGDataProvider(data: jpeg as CFData),
                      let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
                    throw FileOperationError.message("页面编码失败。")
                }
                let media = NSData(bytes: &rect, length: MemoryLayout<CGRect>.size)
                pdf.beginPDFPage([kCGPDFContextMediaBox as String: media] as CFDictionary)
                pdf.draw(image, in: rect)
                pdf.endPDFPage()
            }
            if buffer.length > limit { return nil }
        }
        pdf.closePDF()
        finished = true
        return buffer.length <= limit ? buffer as Data : nil
    }
}
