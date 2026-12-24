import SwiftUI

enum SectionAction {
    case cut, copy, paste, delete, duplicate, useAsLoop, rewrite, clear
}

/// Makes a track's lane selectable by dragging (components/NoteLane, SectionBar): drag on the
/// lane to pick a stretch, drag inside the picked stretch to move it. Draws the selection (the
/// glow at 14% with 2 pt glow edges top and bottom) and floats the SectionBar 8 pt above it, or
/// below when there is no room, and adds the same actions to the lane's right-click menu.
///
/// Click-to-seek and double-click-to-edit are untouched: the drag only starts after the pointer
/// has moved a few points, so a plain click still reaches the lane's own tap gestures.
struct SectionSelectable: ViewModifier {
    let track: TrackID
    let duration: Double
    /// This track's selected stretch, if the selection is on this track.
    let selection: ClosedRange<Double>?
    let isEnabled: Bool
    let canPaste: Bool
    let grid: Double
    /// The stretch of the song the lane shows, for mapping x to time when zoomed in.
    var window = TimelineWindow()
    /// The SectionBar goes under the lane (the top row, where the ruler leaves no room above).
    var barBelow = false
    var showsBarLabels = false
    /// Why Rewrite is off under the tutorial (nil = it works).
    var writingBlocker: String? = nil
    var onSelect: (Double, Double) -> Void
    var onMove: (Double) -> Void
    var onAction: (SectionAction) -> Void

    @State private var width: CGFloat = 1
    @State private var height: CGFloat = 1
    @State private var dragKind: DragKind?
    @State private var moveOffset: Double = 0
    @State private var barSize: CGSize = CGSize(width: 260, height: 36)
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum DragKind { case select, move }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
                width = max(size.width, 1)
                height = max(size.height, 1)
            }
            .gesture(drag)
            .overlay { selectionOverlay }
            .overlay(alignment: .topLeading) { bar }
            .contextMenu { menu }
            .onChange(of: selection != nil) { _, selected in if selected { StageHaptics.impactMedium() } }
    }

    // MARK: Drag

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { g in
                guard isEnabled else { return }
                let start = window.time(atX: g.startLocation.x, width: width, duration: duration)
                let now = window.time(atX: g.location.x, width: width, duration: duration)
                if dragKind == nil {
                    dragKind = (selection.map { $0.contains(start) } ?? false) ? .move : .select
                }
                switch dragKind {
                case .move: moveOffset = (now - start)
                case .select: onSelect(start, now)
                case nil: break
                }
            }
            .onEnded { _ in
                if dragKind == .move { onMove(moveOffset) }
                dragKind = nil
                moveOffset = 0
            }
    }

    // MARK: Drawing

    private func snapped(_ seconds: Double) -> Double { (seconds / grid).rounded() * grid }

    /// The selection's x and width in the lane, following a move in progress.
    private func frame(_ selection: ClosedRange<Double>, in laneWidth: CGFloat) -> (x: CGFloat, w: CGFloat) {
        let shift = dragKind == .move ? snapped(moveOffset) : 0
        let length = selection.upperBound - selection.lowerBound
        let lo = min(max(selection.lowerBound + shift, 0), max(duration - length, 0))
        return (window.x(for: lo, width: laneWidth, duration: duration),
                max(window.width(of: length, width: laneWidth, duration: duration), 2))
    }

    @ViewBuilder private var selectionOverlay: some View {
        if let selection {
            GeometryReader { geo in
                let f = frame(selection, in: geo.size.width)
                VStack(spacing: 0) {
                    Rectangle().fill(style.stageGlow).frame(height: SaudadeStroke.playhead)
                    Rectangle().fill(style.stageGlow.opacity(0.14))
                    Rectangle().fill(style.stageGlow).frame(height: SaudadeStroke.playhead)
                }
                .frame(width: f.w)
                .offset(x: f.x)
            }
            .clipped()
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var bar: some View {
        if let selection, dragKind == nil, isEnabled {
            let f = frame(selection, in: width)
            let x = min(max(f.x + f.w / 2 - barSize.width / 2, 4), max(width - barSize.width - 4, 4))
            SectionBar(showsLabels: showsBarLabels, canPaste: canPaste, writingBlocker: writingBlocker, onAction: onAction)
                .fixedSize()
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { barSize = $0 }
                .offset(x: x, y: barBelow ? height + SaudadeSpace.s8 : -(barSize.height + SaudadeSpace.s8))
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 4)))
        }
    }

    // MARK: Right-click menu

    @ViewBuilder private var menu: some View {
        if isEnabled {
            Button("Cut Section") { onAction(.cut) }.disabled(selection == nil)
            Button("Copy Section") { onAction(.copy) }.disabled(selection == nil)
            Button("Paste at Playhead") { onAction(.paste) }.disabled(!canPaste)
            Button("Duplicate Section") { onAction(.duplicate) }.disabled(selection == nil)
            Button("Delete Section", role: .destructive) { onAction(.delete) }.disabled(selection == nil)
            Divider()
            Button("Rewrite Section") { onAction(.rewrite) }.disabled(selection == nil || writingBlocker != nil)
            Button("Use as Loop Range") { onAction(.useAsLoop) }.disabled(selection == nil)
            Button("Clear Selection") { onAction(.clear) }.disabled(selection == nil)
        }
    }
}
