import UIKit

/// Temporary. Lists what still animates, and open transitions, every 3 seconds.
enum Probe {
    static func start() {
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { record() }
        }
    }

    @MainActor private static func record() {
        var lines: [String] = []
        func visitLayer(_ layer: CALayer, _ path: [String]) {
            let owner = layer.delegate.map { String(describing: type(of: $0)) } ?? String(describing: type(of: layer))
            let here = path + [String(owner.prefix(60))]
            for key in layer.animationKeys() ?? [] {
                guard let animation = layer.animation(forKey: key) else { continue }
                let age = layer.convertTime(CACurrentMediaTime(), from: nil) - animation.beginTime
                lines.append("ANIMATION \(key) for \(animation.duration) s x\(animation.repeatCount) age \(Int(age)) on \(here.suffix(6).joined(separator: "/"))")
            }
            layer.sublayers?.forEach { visitLayer($0, here) }
        }
        func visitController(_ controller: UIViewController) {
            let name = String(String(describing: type(of: controller)).prefix(60))
            if controller.transitionCoordinator != nil { lines.append("TRANSITION in \(name)") }
            if !controller.view.isUserInteractionEnabled { lines.append("IGNORES TOUCHES \(name)") }
            if let bar = (controller as? UINavigationController)?.navigationBar, !bar.isUserInteractionEnabled {
                lines.append("BAR IGNORES TOUCHES")
            }
            controller.children.forEach { visitController($0) }
            if let presented = controller.presentedViewController {
                lines.append("PRESENTS \(String(String(describing: type(of: presented)).prefix(60)))")
            }
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                visitLayer(window.layer, [])
                if let root = window.rootViewController { visitController(root) }
            }
        }
        let entry = "\(Date().formatted(date: .omitted, time: .standard))\n" + lines.map { "  \($0)\n" }.joined()
        let url = URL(fileURLWithPath: "/tmp/animations.txt")
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + entry).write(to: url, atomically: true, encoding: .utf8)
    }
}
