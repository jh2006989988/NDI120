import SwiftUI
import UIKit
import QuartzCore

struct TestPatternScreen: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack(alignment: .topTrailing) {
            TestPatternView().ignoresSafeArea()
            Button("返回") { dismiss() }
                .buttonStyle(.borderedProminent).padding(24)
        }
        .statusBarHidden()
    }
}

private struct TestPatternView: UIViewRepresentable {
    func makeUIView(context: Context) -> PatternCanvas { PatternCanvas() }
    func updateUIView(_ uiView: PatternCanvas, context: Context) {}
    static func dismantleUIView(_ uiView: PatternCanvas, coordinator: ()) { uiView.stop() }
}

private final class LinkTarget: NSObject {
    weak var canvas: PatternCanvas?
    @objc func tick(_ link: CADisplayLink) { canvas?.tick(link) }
}

private final class PatternCanvas: UIView {
    private var link: CADisplayLink?
    private let linkTarget = LinkTarget()
    private var count: UInt64 = 0
    private var timestamp = 0.0
    private var start = 0.0

    init() {
        super.init(frame: .zero)
        backgroundColor = .black
        isOpaque = true
        linkTarget.canvas = self
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        stop()
        guard window != nil else { return }
        let driver = CADisplayLink(target: linkTarget, selector: #selector(LinkTarget.tick(_:)))
        let hz = Float(window?.screen.maximumFramesPerSecond ?? 60)
        driver.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, hz), maximum: hz, preferred: hz)
        driver.add(to: .main, forMode: .common)
        link = driver
    }

    func stop() { link?.invalidate(); link = nil }

    func tick(_ link: CADisplayLink) {
        count += 1
        timestamp = link.timestamp
        if start == 0 { start = timestamp }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(UIColor(white: 0.04, alpha: 1).cgColor)
        ctx.fill(bounds)
        let palette: [UIColor] = [.white, .yellow, .cyan, .green, .magenta, .red, .blue]
        for (i, color) in palette.enumerated() {
            ctx.setFillColor(color.cgColor)
            ctx.fill(CGRect(x: CGFloat(i) * bounds.width / 7, y: 0,
                            width: bounds.width / 7 + 1, height: bounds.height * 0.2))
        }
        let motion = CGFloat((timestamp * 0.4).truncatingRemainder(dividingBy: 1))
        ctx.setFillColor(UIColor.systemMint.cgColor)
        ctx.fill(CGRect(x: motion * max(1, bounds.width - 12), y: bounds.height * 0.25,
                        width: 12, height: bounds.height * 0.42))
        let font = UIFont.monospacedDigitSystemFont(ofSize: min(38, bounds.width / 10), weight: .bold)
        let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
        let elapsed = max(0.001, timestamp - start)
        let text = String(format: "FRAME %08llu\nDISPLAY %.1f Hz\n%.3f s", count,
                          Double(max(0, Int64(count) - 1)) / elapsed, elapsed)
        (text as NSString).draw(in: CGRect(x: 22, y: bounds.height * 0.7,
                                          width: bounds.width - 44, height: bounds.height * 0.25),
                               withAttributes: style)
    }
}
