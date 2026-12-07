import SwiftUI

struct ScopesPanelView: View {
    let bins: [Float]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("LUMA HIST")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                Spacer()
                Text("0–100 IRE")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundColor(.gray.opacity(0.8))
            }

            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 1) {
                    ForEach(Array(bins.enumerated()), id: \.offset) { idx, val in
                        Rectangle()
                            .fill(barColor(index: idx, total: bins.count))
                            .frame(height: max(1, geo.size.height * CGFloat(val)))
                    }
                }
            }
            .frame(width: 132, height: 42)
        }
        .padding(8)
        .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private func barColor(index: Int, total: Int) -> Color {
        let ratio = Double(index) / Double(max(1, total - 1))
        if ratio > 0.92 { return .red }
        if ratio < 0.08 { return .blue }
        return .white.opacity(0.85)
    }
}
