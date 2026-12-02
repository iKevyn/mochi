// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): the resting island while a Claude Code session calls:
// the orange Claude critter jumps and shouts beside the project's name.
// Click → the calling terminal tab (ClaudeCallService.answer).

import SwiftUI

let claudeOrange = Color(red: ClaudeCallSupport.orange.r, green: ClaudeCallSupport.orange.g,
                         blue: ClaudeCallSupport.orange.b)

/// Claude's spark: rounded rays around a centre, with two eyes.
struct ClaudeSparkShape: Shape {
    var rays = 10
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let w = r * 0.34
        for i in 0..<rays {
            let a = Double(i) / Double(rays) * 2 * .pi + (i.isMultiple(of: 2) ? 0 : 0.08)
            let len = i.isMultiple(of: 2) ? r : r * 0.82
            let ray = Path(roundedRect: CGRect(x: -w / 2, y: 0, width: w, height: len), cornerRadius: w / 2)
            path.addPath(ray, transform: CGAffineTransform(translationX: c.x, y: c.y).rotated(by: a))
        }
        path.addEllipse(in: CGRect(x: c.x - r * 0.42, y: c.y - r * 0.42, width: r * 0.84, height: r * 0.84))
        return path
    }
}

/// The critter: hops with a squash on landing, and an exclamation mark
/// that shakes beside it while the session waits for an answer.
struct ClaudeCritter: View {
    static let clawd = [
        "..############..",
        "..##.######.##..",
        "################",
        "..############..",
        "...#.#....#.#...",
    ]
    var size: CGFloat
    var shouting: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let cycle = shouting ? 0.62 : 1.4
            let phase = (t.truncatingRemainder(dividingBy: cycle)) / cycle
            // A hop: up in a sine arc, a quick squash at the bottom.
            let air = max(0, sin(phase * .pi))
            let hop = reduceMotion ? 0 : air * size * (shouting ? 0.32 : 0.14)
            let squash = reduceMotion ? 0 : (air < 0.15 ? (0.15 - air) * 1.4 : 0)
            let shake = reduceMotion ? 0 : sin(t * 38) * 9
            HStack(alignment: .top, spacing: 1) {
                // Clawd, the official Claude Code critter (its terminal
                // block art redrawn pixel for pixel).
                Canvas { ctx, box in
                    let px = box.width / 16
                    let top = (box.height - px * 5) / 2
                    for (y, row) in ClaudeCritter.clawd.enumerated() {
                        for (x, c) in row.enumerated() where c == "#" {
                            ctx.fill(Path(CGRect(x: CGFloat(x) * px, y: top + CGFloat(y) * px,
                                                 width: px + 0.3, height: px + 0.3)),
                                     with: .color(claudeOrange))
                        }
                    }
                }
                .frame(width: size * 1.4, height: size)
                .scaleEffect(x: 1 + squash, y: 1 - squash, anchor: .bottom)
                .offset(y: -hop)
                if shouting {
                    Text("!")
                        .font(.system(size: size * 0.62, weight: .heavy))
                        .foregroundStyle(claudeOrange)
                        .rotationEffect(.degrees(shake))
                        .offset(y: -size * 0.12)
                }
            }
            .frame(height: size, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// Floating capsule (Mac without a notch).
struct NotchCapsuleClaudeStrip: View {
    @ObservedObject var service: NotchService
    let size: CGSize
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var claude = ClaudeCallService.shared

    var body: some View {
        NotchStripHold(claude.current, shows: claude.current != nil) { call in
            if let call { row(call) }
        }
    }

    private func row(_ call: ClaudeCall) -> some View {
        let geometry = displayGeometry ?? service.geometry
        let side = NotchCapsuleLayout.side(geometry)
        return Button { claude.answer() } label: {
            HStack(spacing: NotchCapsuleLayout.spacing) {
                ClaudeCritter(size: NotchCapsuleLayout.symbolSize + 6, shouting: call.kind == .attention)
                Text(ClaudeCallSupport.reading(call, others: claude.calls.count - 1))
                    .font(Font(NotchCapsuleLayout.readingFont as CTFont))
                    .foregroundStyle(claudeOrange)
                    .lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, side + NotchCapsuleLayout.endPadding)
        .padding(.trailing, side + NotchCapsuleLayout.endPadding)
        .frame(width: size.width, height: geometry.stripHeight)
        .help("Abrir o terminal do \(call.project)")
        .accessibilityLabel("Claude: \(ClaudeCallSupport.reading(call, others: 0))")
        .accessibilityIdentifier("notch.claude")
    }
}

/// Strip around the camera (notched display): critter left, project right.
struct NotchClaudeStrip: View {
    @ObservedObject var service: NotchService
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var claude = ClaudeCallService.shared

    var body: some View {
        NotchStripHold(claude.current, shows: claude.current != nil) { call in
            if let call { strip(call) }
        }
    }

    private func strip(_ call: ClaudeCall) -> some View {
        let geometry = displayGeometry ?? service.compactActivityGeometry
        let height = geometry.compactActivityContentHeight
        let wing = geometry.compactActivityWingWidth
        let iconSize = NotchTimerSupport.stripIconSize(height: height)
        let textSize = NotchTimerSupport.stripTextSize(height: height)
        return Button { claude.answer() } label: {
            HStack(spacing: 0) {
                ClaudeCritter(size: iconSize + 4, shouting: call.kind == .attention)
                    .padding(.leading, geometry.compactActivityEdgeInset(boxHeight: iconSize, radius: iconSize / 2))
                    .frame(width: wing, height: height, alignment: .leading)
                Color.clear.frame(width: geometry.compactActivityCameraGap)
                Text("Claude")
                    .font(.system(size: textSize, weight: .medium))
                    .foregroundStyle(claudeOrange)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.trailing, geometry.compactActivityEdgeInset(boxHeight: textSize * 0.72, radius: 0))
                    .frame(width: wing, height: height, alignment: .trailing)
            }
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, geometry.compactActivityHorizontalPadding)
        .padding(.top, geometry.compactActivityTopPadding)
        .accessibilityIdentifier("notch.claude")
    }
}
