import MetalKit
import SwiftUI

/// The clay record, `size` wide, playing its opening from the first frame that is seen. Its shadow
/// reaches out of the frame. Decorative: hidden from VoiceOver, never takes a tap.
struct ClayRecordView: View {
    let size: CGFloat
    /// Otherwise it lies still, as on the icon.
    var isMoving = true

    var body: some View {
        let whole = size * CGFloat(ClayRecordRenderer.room) / 2
        Color.clear
            .frame(width: size, height: size)
            .overlay { ClayRecordPicture(isMoving: isMoving).frame(width: whole, height: whole) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ClayRecordPicture {
    let isMoving: Bool

    @MainActor func makeCoordinator() -> ClayRecordPainter { ClayRecordPainter(isMoving: isMoving) }

    @MainActor func make(_ painter: ClayRecordPainter) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = ClayRecordRenderer.pixel
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        // What is behind it shows around it.
        #if os(macOS)
        view.layer?.isOpaque = false
        #else
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        #endif
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.delegate = painter
        painter.view = view
        return view
    }
}

#if os(macOS)
extension ClayRecordPicture: NSViewRepresentable {
    func makeNSView(context: Context) -> MTKView { make(context.coordinator) }
    func updateNSView(_ view: MTKView, context: Context) { context.coordinator.show(isMoving: isMoving) }
}
#else
extension ClayRecordPicture: UIViewRepresentable {
    func makeUIView(context: Context) -> MTKView { make(context.coordinator) }
    func updateUIView(_ view: MTKView, context: Context) { context.coordinator.show(isMoving: isMoving) }
}
#endif

@MainActor private final class ClayRecordPainter: NSObject, MTKViewDelegate {
    weak var view: MTKView?
    private var renderer: ClayRecordRenderer?
    private var isMoving: Bool
    private var time = 0.0
    private var last: CFTimeInterval?
    /// Pixels per point. It is only there for a moment, so it gives way as soon as a frame takes too long.
    private var sharpness = WaxQuality.forThisDevice == .full ? 2.0 : 1.5

    init(isMoving: Bool) {
        self.isMoving = isMoving
        super.init()
        Task { [weak self] in
            let renderer = await ClayRecordRenderer.shared()
            self?.renderer = renderer
            self?.wake()
        }
    }

    func show(isMoving: Bool) {
        self.isMoving = isMoving
        wake()
    }

    private func wake() {
        guard let view, renderer != nil else { return }
        view.preferredFramesPerSecond = WaxQuality.forThisDevice == .full ? 60 : 30
        view.isPaused = false
    }

    private func took(_ milliseconds: Double) {
        if milliseconds > 12 { sharpness = max(sharpness * 0.85, 1) }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        #if os(macOS)
        let screen = view.window?.backingScaleFactor ?? 2
        #else
        let screen = view.traitCollection.displayScale
        #endif
        guard let renderer, view.window != nil, view.bounds.width > 1, view.bounds.height > 1 else { return }
        let scale = isMoving ? min(screen, sharpness) : screen
        let pixels = CGSize(width: (view.bounds.width * scale).rounded(), height: (view.bounds.height * scale).rounded())
        if view.drawableSize != pixels { view.drawableSize = pixels }
        guard let drawable = view.currentDrawable, let buffer = renderer.queue.makeCommandBuffer() else { return }
        // A launch is busy: what it holds up is not skipped.
        let now = CACurrentMediaTime()
        time += min(now - (last ?? now), 0.05)
        last = now
        renderer.draw(isMoving ? .opening(at: time) : .resting, onto: drawable.texture, in: buffer)
        buffer.present(drawable)
        buffer.addCompletedHandler { [weak self] done in
            let took = (done.gpuEndTime - done.gpuStartTime) * 1000
            Task { @MainActor in self?.took(took) }
        }
        buffer.commit()
        if !isMoving { view.isPaused = true }
    }
}
