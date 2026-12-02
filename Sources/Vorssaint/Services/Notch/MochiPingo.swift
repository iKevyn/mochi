// Fork (Mochi): "pingo". A notification drips out of the resting island (or
// rises out of the Dock) as a drop still joined by a neck, opens sideways into
// a pill with the app icon and the message, hangs a moment and is pulled back.
// It lives in its own borderless window, so the island's own layout and
// springs are untouched.

import AppKit
import SwiftUI

enum MochiPingoOrigin: String, CaseIterable {
    /// The notice grows inside the island, as upstream draws it.
    case off
    /// A drop out of the bottom of the island.
    case ilha
    /// A drop rising out of the top of the Dock.
    case dock

    static let defaultsKey = "forkNoticePingo"

    static var current: MochiPingoOrigin {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(MochiPingoOrigin.init(rawValue:)) ?? .off
    }

    var title: String {
        switch self {
        case .off: "Na ilha"
        case .ilha: "Pingo"
        case .dock: "Pela Dock"
        }
    }
}

struct MochiPingoContent: Equatable {
    var app: String
    var title: String
    var detail: String
    /// Symbol shown when there is no app icon (demands, tests).
    var symbol: String = "bell.badge.fill"
    /// Fork (Mochi): a picture in place of the app icon (album art for lyrics).
    var image: NSImage? = nil
}

/// The timing of one drip, in seconds, and the shape it gives at a moment.
struct MochiPingoMotion {
    static let out: TimeInterval = 0.55
    static let retract: TimeInterval = 0.34
    static let dropSize: CGFloat = 34
    /// How far below the island's edge the drop's top hangs.
    static let reach: CGFloat = 16
    /// How far the panel's top sits behind the island's drawn edge.
    static let tuck: CGFloat = 2

    /// Same spring as the island's (perceptual duration + bounce).
    static func spring(_ t: Double, duration: Double, bounce: Double) -> Double {
        guard t > 0 else { return 0 }
        let w = 2 * Double.pi / duration, z = 1 - bounce
        if z >= 1 { return 1 - exp(-w * t) * (1 + w * t) }
        let wd = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * t) * (cos(wd * t) + z * w / wd * sin(wd * t))
    }

    struct Frame {
        /// Gap between the island edge and the drop's near edge (negative = still inside).
        var gap: CGFloat
        var width: CGFloat
        var stretch: CGFloat
        var iconAlpha: Double
        var textAlpha: Double
        /// 0 = the pill, 1 = the card a hover opens to show the whole message.
        var expand: CGFloat = 0
        var cardHeight: CGFloat = MochiPingoMotion.dropSize
    }

    /// Hover open/close: from one progress to another on a soft spring.
    static let expandDuration: Double = 0.42

    static func frame(sinceStart t: Double, sinceRetract r: Double?, pillWidth: CGFloat) -> Frame {
        let hidden = -dropSize
        if let r, r >= 0 {
            // Closes into a drop first, then is sucked back, speeding up.
            let p = min(r / retract, 1)
            let accel = p * p * p
            let close = min(p * 2.2, 1)
            let width = pillWidth + (dropSize - pillWidth) * CGFloat(1 - pow(1 - close, 3))
            return Frame(gap: reach + (hidden - reach) * CGFloat(accel), width: width,
                         stretch: 1 + 0.35 * CGFloat(accel), iconAlpha: max(0, 1 - p * 1.6),
                         textAlpha: max(0, 1 - p * 4))
        }
        let p = spring(t, duration: out, bounce: 0.42)
        let v = (spring(t + 0.01, duration: out, bounce: 0.42) - p) / 0.01
        let open = max(0, spring(t - 0.22, duration: 0.5, bounce: 0.25))
        return Frame(gap: hidden + (reach - hidden) * CGFloat(p),
                     width: dropSize + (pillWidth - dropSize) * CGFloat(open),
                     stretch: 1 + min(CGFloat(abs(v)) * 0.025, 0.18),
                     iconAlpha: min(max((t - 0.18) / 0.15, 0), 1),
                     textAlpha: min(max((t - 0.42) / 0.2, 0), 1))
    }
}

/// The drop, its neck and the pill as one outline. `flipped` hangs it upward
/// from the bottom edge (the Dock) instead of down from the top (the island).
struct MochiPingoShape: Shape {
    var frame: MochiPingoMotion.Frame
    var flipped: Bool

    func path(in rect: CGRect) -> Path {
        let size = MochiPingoMotion.dropSize
        let e = frame.expand
        let h = (size + (frame.cardHeight - size) * e) * frame.stretch
        let w = frame.width / max(1, sqrt(frame.stretch))
        let cx = rect.midX
        let top = frame.gap
        let pillRadius = min(size * frame.stretch, w) / 2
        let radius = pillRadius + (18 - pillRadius) * e
        var body = Path(roundedRect: CGRect(x: cx - w / 2, y: top, width: w, height: h),
                        cornerRadius: radius, style: .continuous)
        if top > 2 {
            // Hanging: a liquid bridge. It flares out of the island's edge
            // (y = 0, the window's edge) and into the pill's top with concave
            // fillets, narrowest in the middle, so it reads as one drop of tinta.
            let narrow = max(8, 20 - top * 0.55)
            let flareTop = min(17, top * 0.95)
            let flareBottom = min(10, top * 0.6)
            let mid = top * 0.5
            // Where the bottom fillet lands on the pill's outline (it may be
            // on the round end while the drop is still a circle).
            let straight = max(0, w / 2 - radius)
            let dx = narrow / 2 + flareBottom
            let over = max(0, dx - straight)
            let land = top + (over > 0 ? radius - sqrt(max(0, radius * radius - min(over, radius) * min(over, radius))) : 0) + 1
            // The panel's top is tucked `tuck` points behind the island, so
            // the fillet lies flat out of sight and leaves the island's edge
            // already curving: no flat shelf with pointed ends.
            let edge: CGFloat = -4
            var neck = Path()
            neck.move(to: CGPoint(x: cx - narrow / 2 - flareTop, y: edge))
            neck.addLine(to: CGPoint(x: cx - narrow / 2 - flareTop, y: 0))
            neck.addQuadCurve(to: CGPoint(x: cx - narrow / 2, y: mid), control: CGPoint(x: cx - narrow / 2, y: 0))
            neck.addQuadCurve(to: CGPoint(x: cx - dx, y: land), control: CGPoint(x: cx - narrow / 2, y: land))
            neck.addLine(to: CGPoint(x: cx - dx, y: land + 4))
            neck.addLine(to: CGPoint(x: cx + dx, y: land + 4))
            neck.addLine(to: CGPoint(x: cx + dx, y: land))
            neck.addQuadCurve(to: CGPoint(x: cx + narrow / 2, y: mid), control: CGPoint(x: cx + narrow / 2, y: land))
            neck.addQuadCurve(to: CGPoint(x: cx + narrow / 2 + flareTop, y: 0), control: CGPoint(x: cx + narrow / 2, y: 0))
            neck.addLine(to: CGPoint(x: cx + narrow / 2 + flareTop, y: edge))
            neck.closeSubpath()
            body = body.union(neck)
        } else if top > -h * 0.6 {
            // Still coming out: the neck from behind the edge down into the drop.
            let g = max(top, 0)
            let narrow = max(7, 20 - g * 0.55)
            let wide = narrow + 18
            let edge: CGFloat = -12
            let join = top + size * frame.stretch * 0.45
            let mid = (edge + join) / 2
            var neck = Path()
            neck.move(to: CGPoint(x: cx - wide / 2, y: edge))
            neck.addQuadCurve(to: CGPoint(x: cx - narrow / 2, y: mid), control: CGPoint(x: cx - narrow / 2, y: edge + 2))
            neck.addQuadCurve(to: CGPoint(x: cx - narrow / 2 - 4, y: join), control: CGPoint(x: cx - narrow / 2, y: join - 2))
            neck.addLine(to: CGPoint(x: cx + narrow / 2 + 4, y: join))
            neck.addQuadCurve(to: CGPoint(x: cx + narrow / 2, y: mid), control: CGPoint(x: cx + narrow / 2, y: join - 2))
            neck.addQuadCurve(to: CGPoint(x: cx + wide / 2, y: edge), control: CGPoint(x: cx + narrow / 2, y: edge + 2))
            neck.closeSubpath()
            body = body.union(neck)
        }
        guard flipped else { return body }
        return body.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.height))
    }
}

final class MochiPingoModel: ObservableObject {
    @Published var content = MochiPingoContent(app: "", title: "", detail: "") {
        didSet {
            // The pill glides from one message's width to the next.
            guard oldValue.title != content.title || oldValue.detail != content.detail else { return }
            widthFrom = displayedWidth(at: Date(), target: Self.width(for: oldValue))
            widthChanged = Date()
        }
    }
    private var widthFrom: CGFloat?
    private var widthChanged = Date.distantPast

    /// The pill's width now, springing from the previous message's.
    func displayedWidth(at now: Date, target: CGFloat? = nil) -> CGFloat {
        let target = target ?? pillWidth
        guard let from = widthFrom else { return target }
        let p = MochiPingoMotion.spring(now.timeIntervalSince(widthChanged), duration: 0.45, bounce: 0.2)
        return from + (target - from) * CGFloat(p)
    }
    @Published var start = Date()
    @Published var retractAt: Date?
    @Published var hovering = false
    /// Fork (Mochi): a notice opens into the big card on its own as it arrives, then folds back.
    @Published var autoOpen = false
    /// Hover expansion: progress at `expandChanged`, heading to `expandTarget`.
    @Published var expandFrom: Double = 0
    @Published var expandTarget: Double = 0
    @Published var expandChanged = Date.distantPast
    var flipped = false

    func expansion(at now: Date) -> Double {
        let p = MochiPingoMotion.spring(now.timeIntervalSince(expandChanged),
                                        duration: MochiPingoMotion.expandDuration, bounce: 0.18)
        return min(max(expandFrom + (expandTarget - expandFrom) * p, 0), 1.04)
    }

    func setHovering(_ value: Bool) {
        hovering = value
        let target: Double = (value && truncated) || autoOpen ? 1 : 0
        guard target != expandTarget else { return }
        let now = Date()
        expandFrom = expansion(at: now)
        expandTarget = target
        expandChanged = now
    }

    /// Opens (or folds) the card without the pointer: the big, readable moment of a notice.
    func setAutoOpen(_ on: Bool) {
        autoOpen = on
        let target: Double = on || (hovering && truncated) ? 1 : 0
        guard target != expandTarget else { return }
        let now = Date()
        expandFrom = expansion(at: now)
        expandTarget = target
        expandChanged = now
    }

    func resetExpansion() {
        widthFrom = nil
        hovering = false
        autoOpen = false
        expandFrom = 0; expandTarget = 0; expandChanged = .distantPast
    }

    static let titleFont = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
    static let detailFont = NSFont.systemFont(ofSize: 13.5, weight: .regular)
    static let maxWidth: CGFloat = 380

    /// The open card reads bigger than the pill.
    static let cardTitleFont = NSFont.systemFont(ofSize: 15.5, weight: .semibold)
    static let cardDetailFont = NSFont.systemFont(ofSize: 15, weight: .regular)
    static let cardWidth: CGFloat = 480
    static let cardInset: CGFloat = 12
    static let maxDetailLines: CGFloat = 8

    private var naturalWidth: CGFloat { Self.naturalWidth(for: content) }

    static func width(for content: MochiPingoContent) -> CGFloat { min(maxWidth, naturalWidth(for: content)) }

    private static func naturalWidth(for content: MochiPingoContent) -> CGFloat {
        let title = (content.title as NSString).size(withAttributes: [.font: Self.titleFont]).width
        let detail = content.detail.isEmpty ? 0
            : (content.detail as NSString).size(withAttributes: [.font: Self.detailFont]).width + 6
        // icon 22 + insets 6 left, 8 between, 16 right
        return ceil(6 + 22 + 8 + title + detail + 16)
    }

    var pillWidth: CGFloat { min(Self.maxWidth, naturalWidth) }

    /// The pill cuts the message: hovering opens it into the card.
    var truncated: Bool { naturalWidth > Self.maxWidth }

    /// Text column of the card: right of the icon, inside the insets.
    static var cardTextWidth: CGFloat { cardWidth - cardInset - 22 - 10 - cardInset - 4 }

    var cardHeight: CGFloat {
        let width = Self.cardTextWidth
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let title = (content.title as NSString).boundingRect(
            with: CGSize(width: width, height: 60), options: options, attributes: [.font: Self.cardTitleFont]).height
        let lineHeight = ceil(Self.cardDetailFont.ascender - Self.cardDetailFont.descender + Self.cardDetailFont.leading) + 1
        let detail = content.detail.isEmpty ? 0 : min((content.detail as NSString).boundingRect(
            with: CGSize(width: width, height: 1000), options: options,
            attributes: [.font: Self.cardDetailFont]).height + 2, lineHeight * Self.maxDetailLines)
        return ceil(Self.cardInset + max(22, title + (detail > 0 ? 3 + detail : 0)) + Self.cardInset)
    }
}

struct MochiPingoView: View {
    @ObservedObject var model: MochiPingoModel
    /// Same tint as the island: system Clear/Tinted + backdrop brightness.
    @ObservedObject private var backdrop = NotchBackdropLuminance.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let tap: () -> Void

    var body: some View {
        TimelineView(.animation) { context in
            let now = context.date
            let t = now.timeIntervalSince(model.start)
            let r = model.retractAt.map { now.timeIntervalSince($0) }
            let frame = expanded(MochiPingoMotion.frame(sinceStart: t, sinceRetract: r, pillWidth: model.displayedWidth(at: now)),
                                 progress: model.expansion(at: now))
            GeometryReader { geo in
                let shape = MochiPingoShape(frame: frame, flipped: model.flipped)
                ZStack {
                    surface(shape)
                    content(frame: frame, in: geo.size)
                }
            }
        }
    }

    private func expanded(_ base: MochiPingoMotion.Frame, progress: Double) -> MochiPingoMotion.Frame {
        var frame = base
        let e = CGFloat(progress)
        frame.expand = e
        frame.cardHeight = model.cardHeight
        frame.width = base.width + (MochiPingoModel.cardWidth - base.width) * e
        return frame
    }

    @ViewBuilder private func surface(_ shape: MochiPingoShape) -> some View {
#if compiler(>=6.2)
        if #available(macOS 26, *), !reduceTransparency {
            Color.clear
                .glassEffect(backdrop.systemGlass, in: shape)
                // Same active glass as the island: the panel is never key, and
                // inactive glass renders flatter and darker.
                .environment(\.appearsActive, true)
                .materialActiveAppearance(.active)
                .overlay { shape.fill(Color.black.opacity(1 - (1 - backdrop.baseDim) * (1 - backdrop.extraDim))) }
                .environment(\.colorScheme, .dark)
        } else {
            shape.fill(Color.black)
        }
#else
        shape.fill(Color.black)
#endif
    }

    private func content(frame: MochiPingoMotion.Frame, in size: CGSize) -> some View {
        let h = MochiPingoMotion.dropSize
        let e = frame.expand
        let w = frame.width
        let cardH = h + (frame.cardHeight - h) * e
        let left = size.width / 2 - w / 2
        // Vertical positions measured from the island edge, mirrored for the Dock.
        func y(_ fromEdge: CGFloat) -> CGFloat { model.flipped ? size.height - fromEdge : fromEdge }
        let pillY = frame.gap + h / 2
        let inset = MochiPingoModel.cardInset
        // The icon rides from the pill's left end to the card's top left corner.
        let iconX = left + h / 2 + (inset + 11 - h / 2) * e
        // Top left of the card on screen: from the Dock the card grows upward.
        let iconTarget = model.flipped ? frame.gap + frame.cardHeight - inset - 11 : frame.gap + inset + 11
        let iconY = pillY + (iconTarget - pillY) * e
        let pillText = max(0, w - 6 - 22 - 8 - 14)
        let cardTextX = left + inset + 22 + 10
        let cardTextH = max(0, frame.cardHeight - 2 * inset)
        return ZStack(alignment: .leading) {
            icon
                .opacity(frame.iconAlpha)
                .position(x: iconX, y: y(iconY))
            HStack(spacing: 6) {
                Text(model.content.title).font(Font(MochiPingoModel.titleFont)).foregroundStyle(.white)
                if !model.content.detail.isEmpty {
                    Text(model.content.detail).font(Font(MochiPingoModel.detailFont))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .lineLimit(1)
            .frame(width: pillText, alignment: .leading)
            .clipped()
            .opacity(frame.textAlpha * Double(max(0, 1 - e * 2.5)))
            .position(x: left + 6 + 22 + 8 + pillText / 2, y: y(pillY))
            // The whole message, once the hover has opened the card.
            VStack(alignment: .leading, spacing: 3) {
                Text(model.content.title).font(Font(MochiPingoModel.cardTitleFont)).foregroundStyle(.white)
                    .lineLimit(2)
                if !model.content.detail.isEmpty {
                    Text(model.content.detail).font(Font(MochiPingoModel.cardDetailFont))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(Int(MochiPingoModel.maxDetailLines))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: MochiPingoModel.cardTextWidth, height: cardTextH, alignment: .topLeading)
            .opacity(frame.textAlpha * Double(min(max((e - 0.55) / 0.4, 0), 1)))
            .position(x: cardTextX + MochiPingoModel.cardTextWidth / 2,
                      y: y(frame.gap + inset + cardTextH / 2))
            // The pill (or the open card) takes the click and the hover.
            Color.clear
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .frame(width: w, height: cardH)
                .position(x: size.width / 2, y: y(frame.gap + cardH / 2))
                .onTapGesture(perform: tap)
                .onHover { model.setHovering($0) }
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var icon: some View {
        if let image = model.content.image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else if !model.content.app.isEmpty, NotchNotificationService.shared.icon(for: model.content.app) != nil {
            NotchNotificationAppIcon(app: model.content.app, size: 22)
        } else {
            Image(systemName: model.content.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Mochi.action, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

/// Shows one drip at a time; a message that arrives while one hangs takes its place.
final class MochiPingoPresenter {
    static let shared = MochiPingoPresenter()

    private let model = MochiPingoModel()
    private var panel: NSPanel?
    private var finish: DispatchWorkItem?
    private var retractWork: DispatchWorkItem?
    private var onTap: (() -> Void)?
    private var openWork: DispatchWorkItem?
    private var foldWork: DispatchWorkItem?
    /// Fork (Mochi): notices open big first (defaults forkNoticeAmplia, on by default).
    private var amplia: Bool { UserDefaults.standard.object(forKey: "forkNoticeAmplia") as? Bool ?? true }
    /// Time to read the open card: grows with the message, 3.5 to 7 s.
    private func readSeconds(_ c: MochiPingoContent) -> TimeInterval {
        min(7, max(3.5, 2.6 + Double(c.title.count + c.detail.count) / 24))
    }
    private func cancelAmplia() { openWork?.cancel(); foldWork?.cancel(); openWork = nil; foldWork = nil }
    /// Opens the card once the drop is out, holds it to be read, then folds back to the pill.
    private func scheduleAmplia(_ content: MochiPingoContent, delay: TimeInterval) -> TimeInterval {
        cancelAmplia()
        let read = readSeconds(content)
        let open = DispatchWorkItem { [weak self] in self?.model.setAutoOpen(true) }
        let fold = DispatchWorkItem { [weak self] in self?.model.setAutoOpen(false) }
        openWork = open; foldWork = fold
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: open)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + read, execute: fold)
        return delay + read + MochiPingoMotion.expandDuration + 1.4
    }
    private var hoverWatch: Any?
    private static let size = CGSize(width: 540, height: 300)
    /// Fork (Mochi): the drop now hangs a lyric, held until `dismiss`.
    private(set) var sticky = false
    /// A real notice hangs; the lyric waits for it to go back.
    var showingNotice: Bool { panel?.isVisible == true && !sticky && model.retractAt.map { $0 > Date() } ?? true }
    /// Called once a drop has gone back into the island or the Dock.
    var onReturned: (() -> Void)?

    private var holdSeconds: TimeInterval {
        let chosen = UserDefaults.standard.double(forKey: "forkNoticeSeconds")
        return min(chosen > 0 ? chosen : 6, 6) * 0.6
    }

    func show(_ content: MochiPingoContent, origin: MochiPingoOrigin = MochiPingoOrigin.current,
              sticky: Bool = false, tap: (() -> Void)? = nil) {
        guard origin != .off else { return }
        self.sticky = sticky
        onTap = tap
        let now = Date()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let flipped = origin == .dock
        if panel.isVisible, model.flipped == flipped, model.retractAt.map({ $0 > now }) ?? true {
            // Still hanging: swap the message and hang longer.
            // Follow the island if it moved or changed size meanwhile.
            place(panel, origin: origin)
            if model.content != content {
                withAnimation(.spring(duration: 0.35, bounce: 0.2)) { model.content = content }
            }
        } else {
            model.flipped = flipped
            model.content = content
            model.start = now
            model.retractAt = nil
            model.resetExpansion()
            place(panel, origin: origin)
            panel.orderFrontRegardless()
        }
        if sticky { cancelAmplia(); retractWork?.cancel(); finish?.cancel(); model.retractAt = nil }
        else if amplia {
            // Already open (a new message while hanging): reopen at once.
            let delay = model.autoOpen ? 0.05 : MochiPingoMotion.out * 0.8
            scheduleRetract(after: scheduleAmplia(content, delay: delay))
        } else { scheduleRetract(after: MochiPingoMotion.out + holdSeconds) }
    }

    /// Pulls a hanging lyric back. A real notice keeps its own timer.
    func dismissSticky() {
        guard sticky, panel?.isVisible == true, model.retractAt == nil else { return }
        retractNow()
    }

    /// For screenshots: opens the card as a hover would, then lets it go.
    func demoHover() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.model.setHovering(true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in self?.model.setHovering(false) }
    }

    private func scheduleRetract(after delay: TimeInterval) {
        retractWork?.cancel(); finish?.cancel()
        model.retractAt = nil
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.model.hovering { self.scheduleRetract(after: 0.8); return }
            self.retractNow()
        }
        retractWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func retractNow() {
        cancelAmplia()
        if model.autoOpen { model.setAutoOpen(false) }
        retractWork?.cancel(); retractWork = nil
        model.retractAt = Date()
        let done = DispatchWorkItem { [weak self] in
            self?.panel?.orderOut(nil)
            // The island takes its drop back with a little hop (not after every verse).
            if self?.model.flipped == false, self?.sticky == false { NotchService.shared.pingoReturned() }
            self?.sticky = false
            self?.onReturned?()
        }
        finish = done
        DispatchQueue.main.asyncAfter(deadline: .now() + MochiPingoMotion.retract + 0.05, execute: done)
    }

    private func tapped() {
        let action = onTap
        retractNow()
        action?()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: MochiPingoView(model: model) { [weak self] in self?.tapped() })
        host.frame = CGRect(origin: .zero, size: Self.size)
        panel.contentView = host
        return panel
    }

    private func place(_ panel: NSPanel, origin: MochiPingoOrigin) {
        let service = NotchService.shared
        let screen = NSScreen.screens.first { $0.frame == service.geometry.screen } ?? NSScreen.main ?? NSScreen.screens[0]
        let size = Self.size
        switch origin {
        case .dock:
            // Out of the Dock's top edge, or the screen's bottom when it hides.
            let edge = screen.visibleFrame.minY > screen.frame.minY + 8 ? screen.visibleFrame.minY : screen.frame.minY
            panel.level = .statusBar
            panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: edge, width: size.width, height: size.height),
                           display: false)
        default:
            let bottom = service.pingoIslandBottom
            panel.level = NSWindow.Level(rawValue: (service.presentationWindow?.level.rawValue ?? NSWindow.Level.statusBar.rawValue) - 1)
            panel.setFrame(CGRect(x: service.geometry.screen.midX - size.width / 2, y: bottom + MochiPingoMotion.tuck - size.height,
                                  width: size.width, height: size.height), display: false)
        }
    }
}
