// Fork: the "zapdaemon" from Kevyn's Demandas app as a companion style.
// Drawing and poses ported from the owner's own companion app (same author).

import AppKit
import QuartzCore

enum Daemon {
    /// pose da animação (unidades do SVG 24x24)
    struct Pose {
        var dy: CGFloat = 0, sx: CGFloat = 1, sy: CGFloat = 1, rot: CGFloat = 0, horns: CGFloat = 0
        /// carinha: blink 0 aberto…1 fechado, look = olhar pro lado (unidades), grin = tamanho do sorriso
        var blink: CGFloat = 0, look: CGFloat = 0, grin: CGFloat = 1
    }

    static func image(filled: Bool, size: CGFloat = 18, color: NSColor = .black, template: Bool = true,
                      pose: Pose = Pose(), dot: NSColor? = nil) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let s = size / 24
            ctx.scaleBy(x: s, y: s)
            ctx.saveGState()
            // pulo + amasso a partir da base, giro pelo centro do balão
            ctx.translateBy(x: 11.5, y: 21.6 + pose.dy)
            ctx.scaleBy(x: pose.sx, y: pose.sy)
            ctx.translateBy(x: 0, y: -8.2)
            ctx.rotate(by: pose.rot * .pi / 180)
            ctx.translateBy(x: -11.5, y: -13.4)
            color.setFill()
            color.setStroke()

            // chifrinhos
            func horn(_ path: NSBezierPath, pivot: NSPoint, angle: CGFloat) {
                ctx.saveGState()
                ctx.translateBy(x: pivot.x, y: pivot.y); ctx.rotate(by: angle * .pi / 180); ctx.translateBy(x: -pivot.x, y: -pivot.y)
                path.fill()
                ctx.restoreGState()
            }
            let l = NSBezierPath()
            l.move(to: NSPoint(x: 6.6, y: 8.4))
            l.curve(to: NSPoint(x: 5.8, y: 3.1), controlPoint1: NSPoint(x: 5.6, y: 6.8), controlPoint2: NSPoint(x: 5.3, y: 5.0))
            l.curve(to: NSPoint(x: 9.7, y: 6.4), controlPoint1: NSPoint(x: 7.2, y: 4.1), controlPoint2: NSPoint(x: 8.5, y: 5.2))
            l.close(); horn(l, pivot: NSPoint(x: 8.2, y: 7.4), angle: -pose.horns)
            let r = NSBezierPath()
            r.move(to: NSPoint(x: 16.4, y: 8.4))
            r.curve(to: NSPoint(x: 17.2, y: 3.1), controlPoint1: NSPoint(x: 17.4, y: 6.8), controlPoint2: NSPoint(x: 17.7, y: 5.0))
            r.curve(to: NSPoint(x: 13.3, y: 6.4), controlPoint1: NSPoint(x: 15.8, y: 4.1), controlPoint2: NSPoint(x: 14.5, y: 5.2))
            r.close(); horn(r, pivot: NSPoint(x: 14.8, y: 7.4), angle: pose.horns)

            let circle = NSBezierPath(ovalIn: NSRect(x: 11.5 - 7.2, y: 13.4 - 7.2, width: 14.4, height: 14.4))
            // carinha de capetinha: olhos bravos inclinados + sorrisão com dentinho
            let face = NSBezierPath()
            func eye(_ m: CGFloat) {   // m = 1 esquerda, -1 direita (espelha em x = 11.5)
                func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                    let top: CGFloat = 12.3
                    let yy = top + (y - top) * (1 - pose.blink * 0.85)
                    return NSPoint(x: 11.5 + (x - 11.5) * m + pose.look, y: yy)
                }
                face.move(to: P(7.7, 11.5))
                face.line(to: P(10.8, 12.8))
                face.curve(to: P(7.7, 11.5), controlPoint1: P(10.6, 14.9), controlPoint2: P(7.4, 14.6))
                face.close()
            }
            eye(1); eye(-1)
            let g = pose.grin
            func M(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: 11.5 + (x - 11.5) * (0.85 + 0.15 * g), y: 15.4 + (y - 15.4) * g) }
            face.move(to: M(7.9, 15.2))
            face.curve(to: M(15.1, 15.2), controlPoint1: M(9.6, 18.9), controlPoint2: M(13.4, 18.9))
            face.curve(to: M(7.9, 15.2), controlPoint1: M(13.2, 16.6), controlPoint2: M(9.8, 16.6))
            face.close()
            let fang = NSBezierPath()
            fang.move(to: M(12.5, 16.3)); fang.line(to: M(13.6, 16.1)); fang.line(to: M(13.1, 17.3)); fang.close()

            if filled {
                circle.fill()
                let tail = NSBezierPath()
                tail.move(to: NSPoint(x: 6.0, y: 18.2)); tail.line(to: NSPoint(x: 4.8, y: 21.6)); tail.line(to: NSPoint(x: 9.0, y: 20.1)); tail.close()
                tail.fill()
                // carinha vazada
                NSGraphicsContext.current?.compositingOperation = .clear
                face.fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                fang.fill()
            } else {
                circle.lineWidth = 1.9
                circle.stroke()
                let tail = NSBezierPath()
                tail.move(to: NSPoint(x: 6.5, y: 18.7)); tail.line(to: NSPoint(x: 4.8, y: 21.6)); tail.line(to: NSPoint(x: 8.5, y: 20.4))
                tail.lineWidth = 1.9; tail.lineJoinStyle = .round; tail.lineCapStyle = .round
                tail.stroke()
                face.fill()
            }
            ctx.restoreGState()
            if let dot {
                // bolinha "tem novidade", com respiro vazado em volta
                let c = NSPoint(x: 21.2, y: 4.4)
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: NSRect(x: c.x - 3.6, y: c.y - 3.6, width: 7.2, height: 7.2)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                dot.setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x - 2.6, y: c.y - 2.6, width: 5.2, height: 5.2)).fill()
            }
            return true
        }
        img.isTemplate = template
        return img
    }
}

enum DaemonWake {
    static let duration: Double = 1.5
    static func pose(_ t: Double) -> Daemon.Pose {
        var p = Daemon.Pose()
        let x = min(max(t / duration, 0), 1)
        func hop(_ u: Double, _ h: Double) {
            p.dy = CGFloat(-h * sin(.pi * u))
            if u < 0.14 { let k = 1 - u / 0.14; p.sy = 1 - 0.16 * k; p.sx = 1 + 0.12 * k }          // agacha
            else if u > 0.88 { let k = (u - 0.88) / 0.12; p.sy = 1 - 0.12 * k; p.sx = 1 + 0.09 * k } // pousa
            else { p.sy = 1 + 0.04 * sin(.pi * u); p.sx = 1 - 0.04 * sin(.pi * u) }                  // estica no ar
        }
        if x < 0.38 { hop(x / 0.38, 1.7) }
        else if x < 0.68 { hop((x - 0.38) / 0.30, 1.0) }
        else { let u = (x - 0.68) / 0.32; let k = 1 - u; p.sy = 1 - 0.10 * k * k; p.sx = 1 + 0.07 * k * k }
        p.rot = CGFloat(9 * sin(x * 3 * 2 * .pi) * (1 - x))
        p.horns = CGFloat(16 * sin(x * 5 * 2 * .pi) * (1 - x * 0.8))
        p.grin = CGFloat(1 + 0.35 * sin(.pi * min(x / 0.7, 1)))   // risadinha enquanto pula
        p.look = CGFloat(0.7 * sin(x * 2 * 2 * .pi) * (1 - x))
        return p
    }
}

enum DaemonMischief {
    static let duration: Double = 2.2
    static func pose(_ t: Double) -> Daemon.Pose {
        var p = Daemon.Pose()
        let x = min(max(t / duration, 0), 1)
        func bump(_ a: Double, _ b: Double) -> Double {   // 0→1→0 suave entre a e b
            guard x > a, x < b else { return 0 }
            return sin(.pi * (x - a) / (b - a))
        }
        // olha pra esquerda, depois direita, volta
        if x < 0.22 { p.look = CGFloat(-0.9 * sin(.pi / 2 * x / 0.22)) }
        else if x < 0.45 { p.look = CGFloat(-0.9 + 1.8 * (1 - cos(.pi * (x - 0.22) / 0.23)) / 2) }
        else if x < 0.6 { p.look = CGFloat(0.9 * cos(.pi / 2 * (x - 0.45) / 0.15)) }
        // piscadinha
        p.blink = CGFloat(bump(0.62, 0.72))
        // sorrisão + chifrinhos + tremidinha de risada
        let laugh = bump(0.66, 1.0)
        p.grin = CGFloat(1 + 0.4 * laugh)
        p.horns = CGFloat(12 * sin(x * 6 * 2 * .pi) * laugh)
        p.dy = CGFloat(-0.5 * abs(sin(x * 8 * 2 * .pi)) * laugh)
        return p
    }
}

/// Baked frames for the companion's layer: Core Animation swaps them, so
/// nothing redraws in the app while it plays.
enum DaemonFrames {
    nonisolated(unsafe) private static var cache: [String: [CGImage]] = [:]
    static let fps: Double = 24

    static func still(size: CGFloat, scale: CGFloat, color: NSColor) -> CGImage? {
        frames("still", size: size, scale: scale, color: color, duration: 0) { _ in Daemon.Pose() }.first
    }

    static func blink(size: CGFloat, scale: CGFloat, color: NSColor) -> [CGImage] {
        frames("blink", size: size, scale: scale, color: color, duration: 0.2) { t in
            var p = Daemon.Pose(); p.blink = CGFloat(sin(.pi * min(t / 0.2, 1))); return p
        }
    }

    static func mischief(size: CGFloat, scale: CGFloat, color: NSColor) -> [CGImage] {
        frames("mischief", size: size, scale: scale, color: color, duration: DaemonMischief.duration) { DaemonMischief.pose($0) }
    }

    /// The wake hops without the hop itself: the rig's own layers lift it.
    static func wake(size: CGFloat, scale: CGFloat, color: NSColor) -> [CGImage] {
        frames("wake", size: size, scale: scale, color: color, duration: DaemonWake.duration) { t in
            var p = DaemonWake.pose(t); p.dy = 0; p.sx = 1; p.sy = 1; return p
        }
    }

    private static func frames(_ kind: String, size: CGFloat, scale: CGFloat, color: NSColor, duration: Double,
                               pose: (Double) -> Daemon.Pose) -> [CGImage] {
        let key = "\(kind)-\(size)-\(scale)-\(color.description)"
        if let hit = cache[key] { return hit }
        let count = max(1, Int((duration * fps).rounded()) + 1)
        let pixels = Int((size * scale).rounded())
        let images: [CGImage] = (0..<count).compactMap { i in
            let image = Daemon.image(filled: true, size: size, color: color, template: false, pose: pose(Double(i) / fps))
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
            rep.size = NSSize(width: size, height: size)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
            NSGraphicsContext.restoreGraphicsState()
            return rep.cgImage
        }
        cache[key] = images
        return images
    }

    /// A keyframe animation that steps through `frames` on a layer's contents.
    static func animation(_ frames: [CGImage], begin: CFTimeInterval) -> CAKeyframeAnimation {
        let anim = CAKeyframeAnimation(keyPath: "contents")
        anim.values = frames
        anim.calculationMode = .discrete
        anim.duration = Double(frames.count) / fps
        anim.beginTime = begin
        return anim
    }
}
