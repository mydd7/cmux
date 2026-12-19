#if os(iOS) && DEBUG
import CmuxMobileModel
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import CmuxMobileWorkspaces

@MainActor @Suite(.serialized) struct ComposeExploreTests {
    private func frame(_ host: UIViewController) {
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60))
        host.view.layoutIfNeeded()
        CATransaction.flush()
    }

    private func dump(_ layer: CALayer, in window: UIWindow, depth: Int = 0, into out: inout [String]) {
        let p = layer.presentation() ?? layer
        let r = p.convert(p.bounds, to: window.layer.presentation() ?? window.layer)
        let name = String(describing: type(of: layer))
        out.append(String(repeating: " ", count: depth) + "\(name) \(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)) op=\(String(format: "%.2f", p.opacity)) anims=\(layer.animationKeys() ?? [])")
        for sub in layer.sublayers ?? [] { dump(sub, in: window, depth: depth + 1, into: &out) }
    }

    @Test func explore() throws {
        let store = AppStore.mock()
        let creator = WorkspaceCreator(store: store, backend: MockWorkspaceCreationBackend(latency: .zero))
        let mac = MacDevice(id: "studio", name: "Studio", isOnline: true)
        let recents = ["~/artifacts", "~", "~/Development/cmuxterm-hq", "~/Home", "~/Development", "~/code/web"]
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
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        for round in ["open", "close"] {
            WorkspaceComposeDemo.post(.toggleRecent)
            for i in 0 ..< 30 {
                frame(host)
                let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
                Attachment.record(image.pngData()!, named: "\(round)-\(String(format: "%02d", i)).png")
                if i == 3 || i == 29 {
                    var out: [String] = []
                    dump(window.layer, in: window, into: &out)
                    Attachment.record(Data(out.joined(separator: "\n").utf8), named: "\(round)-layers-\(i).txt")
                }
            }
        }
    }
}
#endif
