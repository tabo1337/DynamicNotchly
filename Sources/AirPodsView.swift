import SwiftUI

/// iPhone'daki gibi: solda kulaklık, sağda şarj.
struct AirPodsCompact: View {
    var device: AirPods
    var style: BatteryStyle

    var body: some View {
        HStack {
            Image(systemName: device.symbol)
                .font(.system(size: 16))
                .foregroundStyle(.white)
                .frame(width: 24)
            Spacer()
            if device.buds != nil {
                BatteryGauge(level: device.buds, style: style, size: 18)
                    .transition(.blurReplace)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(device.name) bağlandı")
    }
}

struct AirPodsDetailed: View {
    var device: AirPods
    var style: BatteryStyle
    var isVisible: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: device.symbol)
                .font(.system(size: 34))
                .foregroundStyle(.white)
                .frame(width: 48)
                .scaleEffect(isVisible ? 1 : 0.5)
                .rotationEffect(.degrees(isVisible ? 0 : -18))
                .animation(.spring(response: 0.55, dampingFraction: 0.55).delay(isVisible ? 0.1 : 0), value: isVisible)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Bağlandı")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 14) {
                // Şarj bilgisi bağlantıdan bir an sonra gelir; o zamana kadar boş halka gösterilmez.
                if device.buds != nil {
                    battery(device.buds, symbol: device.symbol, label: "Kulaklık")
                        .transition(.blurReplace)
                }
                if device.chargingCase != nil {
                    battery(device.chargingCase, symbol: "airpods.chargingcase.fill", label: "Kutu")
                        .transition(.blurReplace)
                }
            }
        }
        .frame(height: 58)
    }

    private func battery(_ level: Double?, symbol: String, label: String) -> some View {
        VStack(spacing: 3) {
            BatteryGauge(level: level, style: style, size: 32, symbol: symbol)
            Text(style == .ring ? (level.map(BatteryGauge.percent) ?? "–") : label)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) şarjı \(level.map(BatteryGauge.percent) ?? "bilinmiyor")")
    }
}

struct BatteryGauge: View {
    var level: Double?
    var style: BatteryStyle
    var size: CGFloat
    var symbol: String?

    /// iOS ile aynı eşik: %20 ve altı kırmızı.
    static func color(_ level: Double) -> Color { level <= 0.2 ? .red : .green }
    static func percent(_ level: Double) -> String { "%\(Int((level * 100).rounded()))" }

    var body: some View {
        let color = level.map(Self.color) ?? .gray
        switch style {
        case .ring:
            ZStack {
                Circle().stroke(color.opacity(0.28), lineWidth: size * 0.12)
                Circle().trim(from: 0, to: level ?? 0)
                    .stroke(color, style: .init(lineWidth: size * 0.12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if let symbol {
                    Image(systemName: symbol).font(.system(size: size * 0.36)).foregroundStyle(.white)
                }
            }
            .padding(size * 0.06)
            .frame(width: size, height: size)
        case .percent:
            Text(level.map(Self.percent) ?? "–")
                .font(.system(size: max(11, size * 0.5), weight: .semibold).monospacedDigit())
                .foregroundStyle(color)
                .contentTransition(.numericText())
                .lineLimit(1)
                .fixedSize()
                .frame(height: size)
        }
    }
}
