import Foundation
import SwiftUI

enum SizeUnit: String, CaseIterable, Identifiable {
    case kb = "KB", mb = "MB"
    var id: String { rawValue }
    var multiplier: Int { self == .mb ? 1_000_000 : 1_000 }
}

/// 按上传网站常用的十进制算上限。用整数拼接小数位，避免二进制浮点在边界处少算一个字节。
struct SizeLimit: Equatable {
    var value: String
    var unit: SizeUnit
    var bytes: Int? {
        let parts = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let whole = Int(parts[0]), whole <= 1_000_000 else { return nil }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= 3 else { return nil }
        let milli = Int(fraction + String(repeating: "0", count: 3 - fraction.count)) ?? 0
        let count = whole * unit.multiplier + milli * (unit.multiplier / 1_000)
        return (1...1_000_000_000).contains(count) ? count : nil
    }

    func validated() throws -> Int {
        guard let bytes else { throw FileOperationError.message("请输入大于 0 且不超过 1000 MB 的数值，最多三位小数。") }
        return bytes
    }
}

struct SizeLimitField: View {
    @Binding var limit: SizeLimit
    let label: String
    let presets: [Int]
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Text(label)
                Spacer()
                TextField("大小", text: $limit.value)
                    .textFieldStyle(.roundedBorder).frame(width: 76).multilineTextAlignment(.trailing)
                    .accessibilityLabel(label)
                Picker("单位", selection: $limit.unit) {
                    ForEach(SizeUnit.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().fixedSize()
            }
            HStack(spacing: 5) {
                ForEach(presets, id: \.self) { kb in
                    let size = SizeLimit(value: String(kb >= 1000 ? kb / 1000 : kb), unit: kb >= 1000 ? .mb : .kb)
                    Button { limit = size } label: {
                        Text(size.value + " " + size.unit.rawValue).font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .foregroundStyle(size.bytes == limit.bytes ? QingYouStyle.accent : Color.primary)
                            .background(size.bytes == limit.bytes ? QingYouStyle.selection : QingYouStyle.input,
                                        in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
