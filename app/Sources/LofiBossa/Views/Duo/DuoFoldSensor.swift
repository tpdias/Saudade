#if os(iOS)
import SwiftUI

/// Reads the iPhone Duo's fold and hands it to `LayoutModeReader` as a `FoldInfo`
/// (docs/design/HANDOFF.md §6.4). Uses the shipping iOS 27.1 SwiftUI APIs:
///
/// - `onHingeChange(isEnabled:_:)` → `DeviceHingeContext.hinge?.status` (closed, partially open,
///   fully open). The status decides "half folded", not an angle threshold, as Apple advises.
/// - `GeometryProxy.reservedRegions(kind: .division)` → where the fold runs. Its shape gives
///   the axis (taller than wide = vertical, the book posture) and its frame lets the two-page
///   layout centre its gap on the fold.
///
/// On iOS 27.0, or on any device without a hinge, it reports nothing and the size class
/// decides the layout. `--layout twoPage|tabletop` still forces a Duo layout on any simulator,
/// and `--log-fold` prints what was sensed (`DUOFOLD …`) for checking on the Duo simulator.
struct DuoFoldSensor: ViewModifier {
    @Binding var fold: FoldInfo?

    @State private var hinge: FoldInfo.HingeStatus?
    @State private var divisions: [CGRect] = []

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content
                .onHingeChange { _, new in
                    hinge = new.hinge.map(Self.status)
                    if new.hinge != nil { PhoneOrientation.deviceFolds = true }
                    update()
                }
                .onGeometryChange(for: [CGRect].self) { proxy in
                    let origin = proxy.frame(in: .global).origin
                    // Flat, the fold is still there but inactive: asking for it too keeps the
                    // same two pages flat and half folded.
                    return proxy.reservedRegions(kind: .division, options: .includeInactive)
                        // Only a fold that divides this window (in Split View it runs along its edge).
                        .filter { FoldInfo.crosses($0.frame, proxy.size) }
                        .map { $0.frame.offsetBy(dx: origin.x, dy: origin.y) }
                } action: { regions in
                    divisions = regions
                    update()
                }
        } else {
            content
        }
    }

    @available(iOS 27.1, *)
    private static func status(_ hinge: DeviceHinge) -> FoldInfo.HingeStatus {
        switch hinge.status {
        case .closed: .closed
        case .partiallyOpen: .partiallyOpen
        default: .fullyOpen
        }
    }

    private func update() {
        let new = FoldInfo(hinge: hinge, divisions: divisions)
        if CommandLine.arguments.contains("--log-fold") {
            print("DUOFOLD hinge=\(hinge?.rawValue ?? "none") divisions=\(divisions) -> \(String(describing: new))")
        }
        if new != fold { fold = new }
    }
}
#endif
