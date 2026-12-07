import SwiftUI

/// Time series drawn with Unicode Braille cells (U+2800…U+28FF): each character is a 2 × 4 dot grid, so a
/// `cols` × `rows` text block plots `cols * 2` samples at `rows * 4` levels, like terminal dashboards (btop).
enum Braille {
    /// Dot bits per row, top to bottom, for the left and right column of a cell.
    private static let left: [UInt32] = [0x01, 0x02, 0x04, 0x40]
    private static let right: [UInt32] = [0x08, 0x10, 0x20, 0x80]

    /// Area chart, oldest sample left. The newest `cols * 2` values are used and fewer pad the left with blanks,
    /// unless `stretch` spreads them over the full width. Values scale against `top` (nil: the largest value);
    /// anything above 0 lights at least the bottom dot.
    static func chart(_ values: [Double], cols: Int, rows: Int, top: Double? = nil, stretch: Bool = false) -> [String] {
        guard cols > 0, rows > 0 else { return [] }
        let n = cols * 2
        let samples: [Double]
        if stretch, !values.isEmpty, values.count < n {
            samples = (0..<n).map { values[$0 * values.count / n] }
        } else {
            let tail = Array(values.suffix(n))
            samples = Array(repeating: 0, count: n - tail.count) + tail
        }
        let peak = top ?? samples.max() ?? 0
        let levels = rows * 4
        let heights = samples.map { v -> Int in
            guard peak > 0, v > 0, v.isFinite else { return 0 }
            return max(1, min(levels, Int((v / peak * Double(levels)).rounded())))
        }
        return (0..<rows).map { row in
            // Dot rows covered by this text row, counted up from the baseline.
            let base = (rows - 1 - row) * 4
            var line = ""
            for c in 0..<cols {
                var bits: UInt32 = 0
                for (column, h) in [(left, heights[c * 2]), (right, heights[c * 2 + 1])] {
                    for dot in 0..<4 where h > base + (3 - dot) { bits |= column[dot] }
                }
                line.unicodeScalars.append(Unicode.Scalar(0x2800 + bits)!)
            }
            return line
        }
    }
}

/// A Braille chart filling its frame: the font follows the row height, the cell count the width.
struct BrailleChart: View {
    var values: [Double]
    var color: Color
    var top: Double? = nil
    var rows = 2
    var stretch = false

    var body: some View {
        GeometryReader { g in
            let rowHeight = g.size.height / CGFloat(rows)
            // Braille falls back to Apple Braille: a 1.3 em line and ≈ 0.68 em per cell in the monospaced system font.
            let size = max(4, rowHeight / 1.3)
            let cols = max(1, Int(g.size.width / (size * 0.684)))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(Braille.chart(values, cols: cols, rows: rows, top: top, stretch: stretch).enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line)
                        .font(.system(size: size, design: .monospaced))
                        .foregroundStyle(color)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(height: rowHeight)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .trailing)
            .clipped()
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}
