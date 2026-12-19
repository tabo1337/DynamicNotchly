import SwiftUI

/// iPhone'daki zıplayan ses çubukları. Animasyon Core Animation'da, uygulamanın dışında
/// yürür; bu yüzden ada saatlerce açık kalsa da işlemciyi yormaz.
struct BarsView: NSViewRepresentable {
    var isPlaying: Bool
    var color: Color

    static let size = CGSize(width: 20.5, height: 16)

    func makeNSView(context: Context) -> BarsLayerView { BarsLayerView(frame: CGRect(origin: .zero, size: Self.size)) }
    func updateNSView(_ view: BarsLayerView, context: Context) {
        view.update(isPlaying: isPlaying, color: NSColor(color).cgColor)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarsLayerView, context: Context) -> CGSize? { Self.size }
}

final class BarsLayerView: NSView {
    private let bars: [CALayer]
    private var isPlaying = false
    private let peaks: [CGFloat] = [0.60, 0.88, 1.0, 0.80, 0.55]
    private let rest: CGFloat = 0.18

    override init(frame: NSRect) {
        bars = (0..<5).map { _ in CALayer() }
        super.init(frame: frame)
        wantsLayer = true
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: frame.height)
            bar.position = CGPoint(x: 1.25 + CGFloat(i) * 4.5, y: frame.midY)
            bar.cornerRadius = 1.25
            bar.backgroundColor = .white
            bar.transform = CATransform3DMakeScale(1, rest, 1)
            layer?.addSublayer(bar)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(isPlaying: Bool, color: CGColor) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.45)
        bars.forEach { $0.backgroundColor = color }
        CATransaction.commit()

        guard isPlaying != self.isPlaying else { return }
        self.isPlaying = isPlaying
        for (i, bar) in bars.enumerated() {
            let current = bar.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat ?? rest
            bar.removeAnimation(forKey: "bounce")
            if isPlaying {
                let steps = 14
                var values: [CGFloat] = (0..<steps).map { step in
                    // Bir yüksek bir alçak: rastgele ama gözle görülür bir ritim.
                    let range: ClosedRange<CGFloat> = step.isMultiple(of: 2) ? 0.65...1 : 0.22...0.5
                    return peaks[i] * .random(in: range)
                }
                values.append(values[0])
                let bounce = CAKeyframeAnimation(keyPath: "transform.scale.y")
                bounce.values = values
                bounce.calculationMode = .cubic
                bounce.duration = Double(steps) * .random(in: 0.20...0.25)
                bounce.repeatCount = .infinity
                bounce.isRemovedOnCompletion = false
                bar.add(bounce, forKey: "bounce")
            } else {
                let settle = CABasicAnimation(keyPath: "transform.scale.y")
                settle.fromValue = current
                settle.toValue = rest
                settle.duration = 0.3
                settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
                bar.add(settle, forKey: "bounce")
            }
        }
    }
}
