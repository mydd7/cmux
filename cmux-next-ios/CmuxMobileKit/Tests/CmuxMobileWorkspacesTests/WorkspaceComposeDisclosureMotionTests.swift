#if os(iOS) && DEBUG
import CmuxMobileModel
import Foundation
import QuartzCore
import SwiftUI
import Testing
import UIKit
@testable import CmuxMobileWorkspaces

/// Aziz, 2026-12-19, on the compose panel: "See how the rows bounce and separate from their icons
/// unappealingly." Opening or closing Open Recent moved each row's words on one curve and its icon on
/// another, so for several frames a row's title sat far from its icon (178 pt apart on the third
/// frame, read from the drawn layers), and the rows overshot where they stop. A row that opens or
/// closes in place now moves the rows around it as rigid units, icon and words together, on one curve
/// with no overshoot.
///
/// It reads what SwiftUI draws: each frame, every icon layer (a symbol, the agent mark, a folder) and
/// the title layer drawn after it in the same row, in the window's coordinates.
@MainActor @Suite(.serialized) struct WorkspaceComposeDisclosureMotionTests {
    /// One row as drawn: its icon's vertical middle and its title's top.
    struct Row {
        var icon: CGFloat
        var title: CGFloat
        var gap: CGFloat { title - icon }
    }

    private func frame(_ host: UIViewController) {
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60))
        host.view.layoutIfNeeded()
        CATransaction.flush()
    }

    private static func isIcon(_ layer: CALayer) -> Bool {
        let name = String(describing: type(of: layer))
        return name == "ImageLayer" || name == "RBDrawingLayer" || name == "ColorShapeLayer"
    }

    private static func isText(_ layer: CALayer) -> Bool {
        String(describing: type(of: layer)) == "CGDrawingLayer"
    }

    /// Every row the window draws, keyed by its icon layer: each icon is paired with the first text
    /// layer drawn after it, to its right, among the same layer's sublayers (the row's title).
    private func rows(_ window: UIWindow) -> [ObjectIdentifier: Row] {
        var found: [ObjectIdentifier: Row] = [:]
        let root = window.layer.presentation() ?? window.layer
        func drawn(_ layer: CALayer) -> CGRect {
            let shown = layer.presentation() ?? layer
            return shown.convert(shown.bounds, to: root)
        }
        func walk(_ layer: CALayer) {
            var icon: (id: ObjectIdentifier, frame: CGRect)?
            for sub in layer.sublayers ?? [] {
                if Self.isIcon(sub) {
                    let rect = drawn(sub)
                    // Only a row's leading icon: the chevron and the pill's icons sit further right.
                    icon = rect.minX < 80 && rect.width > 0 ? (ObjectIdentifier(sub), rect) : nil
                } else if Self.isText(sub), let current = icon {
                    let rect = drawn(sub)
                    if rect.minX > current.frame.maxX {
                        found[current.id] = Row(icon: current.frame.midY, title: rect.minY)
                        icon = nil
                    }
                }
                walk(sub)
            }
        }
        walk(window.layer)
        return found
    }

    /// One open or close of Open Recent: the rows before, every frame after, and at rest.
    struct Motion {
        var before: [ObjectIdentifier: Row] = [:]
        var frames: [[ObjectIdentifier: Row]] = []
        var rest: [ObjectIdentifier: Row] = [:]
    }

    private func play(_ host: UIViewController, _ window: UIWindow) -> Motion {
        var motion = Motion()
        motion.before = rows(window)
        WorkspaceComposeDemo.post(.toggleRecent)
        for _ in 0 ..< 45 {
            frame(host)
            motion.frames.append(rows(window))
        }
        for _ in 0 ..< 30 { frame(host) }
        motion.rest = rows(window)
        return motion
    }

    @Test func rowsMoveAsOneWithTheirIconsAndNeverOvershoot() throws {
        let store = AppStore.mock()
        let creator = WorkspaceCreator(store: store, backend: MockWorkspaceCreationBackend(latency: .zero))
        let mac = MacDevice(id: "studio", name: "Studio", isOnline: true)
        // As many folders as the report's Mac: Open Recent runs past the panel's tallest and scrolls.
        let recents = ["~/artifacts", "~", "~/Development/cmuxterm-hq", "~/Documents", "~/Development", "~/code/web"]
        let button = WorkspaceComposeButton(
            creator: creator, target: mac, showsMacPicker: false, sameNames: MacNameDisambiguation([mac]),
            recents: recents, tap: nil, options: WorkspaceCreationOptions(directories: true, agents: ["claude"], browser: true),
            macs: [mac], canNewGroup: true, newGroup: {}
        ) { _, _ in }
        let host = UIHostingController(rootView: button)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for _ in 0 ..< 5 { frame(host) }
        WorkspaceComposeDemo.post(.open)
        for _ in 0 ..< 60 { frame(host) }

        for step in ["opening", "closing"] {
            let motion = play(host, window)
            // The rows on screen before and after: the ones that slide.
            let kept = motion.rest.keys.filter { motion.before[$0] != nil }
            #expect(kept.count >= 5, "\(step): only \(kept.count) rows were drawn before and after")
            var moved = 0, worstGap = (gap: CGFloat(0), frame: 0), worstOvershoot = (by: CGFloat(0), frame: 0)
            for id in kept {
                let start = motion.before[id]!, end = motion.rest[id]!
                if abs(end.icon - start.icon) > 4 { moved += 1 }
                for (index, rows) in motion.frames.enumerated() {
                    guard let row = rows[id] else { continue }
                    // Icon and words together: the title keeps its place beside the icon in every frame.
                    let apart = abs(row.gap - end.gap)
                    if apart > worstGap.gap { worstGap = (apart, index) }
                    // No overshoot: a row stays between where it started and where it stops.
                    for (now, from, to) in [(row.icon, start.icon, end.icon), (row.title, start.title, end.title)] {
                        let past = max(min(from, to) - now, now - max(from, to), 0)
                        if past > worstOvershoot.by { worstOvershoot = (past, index) }
                    }
                }
            }
            #expect(moved >= 2, "\(step): Open Recent moved \(moved) rows; the rows under it should slide")
            #expect(worstGap.gap <= 1.5,
                    "\(step): a row's title moved \(worstGap.gap) pt away from its icon (frame \(worstGap.frame))")
            #expect(worstOvershoot.by <= 1,
                    "\(step): a row went \(worstOvershoot.by) pt past where it stops (frame \(worstOvershoot.frame))")
        }
    }
}
#endif
