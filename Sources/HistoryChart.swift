import SwiftUI

struct PlotTrace {
    let values: [Double?]
    let color: Color
}

struct MonitorTheme {
    let dark: Bool

    var window: Color { hex(dark ? 0x15191E : 0xF5F7FA) }
    var rail: Color { hex(dark ? 0x1B2128 : 0xECF1F6) }
    var panel: Color { hex(dark ? 0x1E252D : 0xFFFFFF) }
    var plot: Color { hex(dark ? 0x171E26 : 0xF8FBFE) }
    var grid: Color { hex(dark ? 0x303C48 : 0xDEE7F0) }
    var border: Color { hex(dark ? 0x344351 : 0xDCE5ED) }
    var ink: Color { hex(dark ? 0xEAF1F8 : 0x192A3A) }
    var secondary: Color { hex(dark ? 0xA1B3C4 : 0x51677C) }
    var cpu: Color { hex(dark ? 0x75B8FF : 0x236FC2) }
    var memory: Color { hex(dark ? 0xC0A2FF : 0x7645C6) }
    var swap: Color { hex(dark ? 0xE7A8E6 : 0xA549A2) }
    var disk: Color { hex(dark ? 0x60D6A9 : 0x168365) }
    var diskWrite: Color { hex(dark ? 0x9DE27D : 0x537D25) }
    var network: Color { hex(dark ? 0x64D3E5 : 0x007E9B) }
    var networkOut: Color { hex(dark ? 0xF4C77D : 0xA66413) }
    var gpu: Color { hex(dark ? 0xFFA38A : 0xB9472F) }

    private func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255,
              blue: Double(value & 255) / 255)
    }
}

struct HistoryChart: View {
    let traces: [PlotTrace]
    let ceiling: Double
    let theme: MonitorTheme
    var compact = false

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let height = size.height
            guard width > 1, height > 2 else { return }
            var grid = Path()
            let columns = compact ? 4 : 6
            let rows = compact ? 2 : 4
            for column in 1..<columns {
                let x = width * Double(column) / Double(columns)
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: height))
            }
            for row in 1..<rows {
                let y = height * Double(row) / Double(rows)
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: width, y: y))
            }
            context.stroke(grid, with: .color(theme.grid), lineWidth: 0.7)

            for trace in traces {
                let segments = points(trace.values, size: size)
                for segment in segments {
                    guard let first = segment.first, let last = segment.last else { continue }
                    var line = Path()
                    line.move(to: first)
                    line.addLines(Array(segment.dropFirst()))
                    var area = line
                    area.addLine(to: CGPoint(x: last.x, y: height))
                    area.addLine(to: CGPoint(x: first.x, y: height))
                    area.closeSubpath()
                    context.fill(area, with: .linearGradient(
                        Gradient(colors: [trace.color.opacity(0.25), trace.color.opacity(0.045)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: height)
                    ))
                    context.stroke(line, with: .color(trace.color),
                                   style: StrokeStyle(lineWidth: compact ? 1.1 : 1.65,
                                                      lineCap: .round, lineJoin: .round))
                    if segment.count == 1 || (!compact && last.x == width - 2) {
                        let diameter = compact ? 2.5 : 4.0
                        let dot = CGRect(x: last.x - diameter / 2, y: last.y - diameter / 2,
                                         width: diameter, height: diameter)
                        context.fill(Path(ellipseIn: dot), with: .color(trace.color))
                    }
                }
            }
        }
        .background(theme.plot, in: RoundedRectangle(cornerRadius: compact ? 5 : 8))
        .clipShape(RoundedRectangle(cornerRadius: compact ? 5 : 8))
        .overlay {
            RoundedRectangle(cornerRadius: compact ? 5 : 8)
                .strokeBorder(theme.border, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }

    private func points(_ values: [Double?], size: CGSize) -> [[CGPoint]] {
        let visible = values.suffix(61)
        var segments: [[CGPoint]] = []
        var segment: [CGPoint] = []
        for (index, value) in visible.enumerated() {
            guard let value, value.isFinite else {
                if !segment.isEmpty { segments.append(segment) }
                segment = []
                continue
            }
            let fraction = Double(61 - visible.count + index) / 60
            let scaled = min(max(value / max(ceiling, 0.001), 0), 1)
            segment.append(CGPoint(x: 1 + fraction * (size.width - 3),
                                   y: 1 + (1 - scaled) * (size.height - 2)))
        }
        if !segment.isEmpty { segments.append(segment) }
        return segments
    }
}

func rateCeiling(_ traces: [PlotTrace]) -> Double {
    let peak = traces.lazy.compactMap { $0.values.compactMap { $0 }.max() }.max() ?? 0
    return pow(2, ceil(log2(max(1024, peak))))
}
