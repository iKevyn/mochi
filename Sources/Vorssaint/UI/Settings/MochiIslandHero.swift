// Fork (Mochi): the island page opens on a live preview of the island and
// the three choices that change it most, each a tap away.

import SwiftUI

struct MochiIslandHero: View {
    @AppStorage(DefaultsKey.notchIdleContent) private var idle = NotchIdleContent.music.rawValue
    @AppStorage("forkIdleClock") private var idleClock = false
    @AppStorage("forkNoticeSeconds") private var noticeSeconds = 6.0
    @AppStorage(NotchBackdropLuminance.openDimKey) private var openDim = NotchBackdropLuminance.openDimDefault
    @AppStorage(DefaultsKey.notchMascotEnabled) private var mascotOn = false
    @AppStorage(DefaultsKey.notchMascotStyle) private var mascotStyle = NotchMascotStyle.minimal.rawValue
    @AppStorage(DefaultsKey.notchMascotShape) private var mascotShape = NotchMascotShape.ball.rawValue
    @AppStorage(DefaultsKey.notchMascotPalette) private var mascotPalette = NotchMascotPalette.pearl.rawValue
    @State private var bounce = 0
    @AppStorage(MochiPingoOrigin.defaultsKey) private var pingoRaw = MochiPingoOrigin.ilha.rawValue
    @AppStorage(ForkMotionStyle.defaultsKey) private var motionRaw = ForkMotionStyle.padrao.rawValue
    @State private var demo: DispatchWorkItem?

    private var motion: ForkMotionStyle { ForkMotionStyle(rawValue: motionRaw) ?? .padrao }

    /// Opens the real island for a moment so the chosen motion can be seen,
    /// then closes it again.
    /// While the dim slider moves the island stays open, so the change is
    /// seen on the real glass; it closes a moment after letting go.
    private func demoDim(editing: Bool) {
        demo?.cancel()
        let service = NotchService.shared
        if editing {
            if !service.expanded { service.open(takeFocus: false, feedback: false) }
        } else {
            let close = DispatchWorkItem { service.collapse() }
            demo = close
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: close)
        }
    }

    private func demoMotion() {
        demo?.cancel()
        let service = NotchService.shared
        let wasOpen = service.expanded
        if wasOpen { service.collapse() }
        let close = DispatchWorkItem { service.collapse() }
        demo = close
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasOpen ? 0.5 : 0.05)) {
            service.open(takeFocus: false, feedback: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: close)
        }
    }

    /// Drips a sample message from where notices now come out.
    private func demoPingo() {
        let origin = MochiPingoOrigin(rawValue: pingoRaw) ?? .ilha
        guard origin != .off else { return }
        MochiPingoPresenter.shared.show(MochiPingoContent(app: "", title: "Mochi", detail: "assim chega a notificação",
                                                          symbol: "drop.fill"), origin: origin)
    }

    private enum Rest: String, CaseIterable { case clock, music, battery }

    private var rest: Rest {
        if idle == NotchIdleContent.battery.rawValue { return .battery }
        return idleClock ? .clock : .music
    }

    private func choose(_ choice: Rest) {
        switch choice {
        case .clock: idle = NotchIdleContent.music.rawValue; idleClock = true
        case .music: idle = NotchIdleContent.music.rawValue; idleClock = false
        case .battery: idle = NotchIdleContent.battery.rawValue; idleClock = false
        }
        bounce += 1
        NotchService.shared.syncWithPreferences()
    }

    private var look: NotchMascotLook {
        NotchMascotLook(style: NotchMascotStyle(rawValue: mascotStyle) ?? .minimal,
                        shape: NotchMascotShape(rawValue: mascotShape) ?? .ball,
                        palette: NotchMascotPalette(rawValue: mascotPalette) ?? .pearl)
    }

    var body: some View {
        VStack(spacing: 0) {
            preview
            VStack(spacing: 0) {
                row("Em repouso mostra", "Quando nada tá tocando") {
                    segmented([("Clima", Rest.clock), ("Música", .music), ("Bateria", .battery)],
                              selected: rest) { choose($0) }
                }
                Divider().opacity(0.4)
                row("Ilha aberta", "Fundo mais escuro ou mais claro") {
                    HStack(spacing: 8) {
                        Image(systemName: "moon.fill").font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { NotchBackdropLuminance.openDimMax - openDim },
                                              set: { openDim = NotchBackdropLuminance.openDimMax - $0 }),
                               in: 0...NotchBackdropLuminance.openDimMax) { demoDim(editing: $0) }
                            .frame(width: 150)
                        Image(systemName: "sun.max.fill").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Divider().opacity(0.4)
                row("Notificações ficam", "Tempo na ilha antes de sumir") {
                    segmented([("3 s", 3.0), ("6 s", 6.0), ("10 s", 10.0)], selected: noticeSeconds) {
                        noticeSeconds = $0; bounce += 1
                    }
                }
                Divider().opacity(0.4)
                row("Notificação chega", "Pingo pinga da ilha ou sobe da Dock") {
                    HStack(spacing: 10) {
                        Button("Testar") { demoPingo() }
                            .buttonStyle(.plain).font(.callout.weight(.semibold))
                            .foregroundStyle(Mochi.action)
                        segmented(MochiPingoOrigin.allCases.map { ($0.title, $0) },
                                  selected: MochiPingoOrigin(rawValue: pingoRaw) ?? .ilha) {
                            pingoRaw = $0.rawValue
                            demoPingo()
                        }
                    }
                }
                Divider().opacity(0.4)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Animação").font(.body.weight(.semibold))
                            Text(motion.detail).font(.caption).foregroundStyle(.secondary)
                                .contentTransition(.opacity)
                        }
                        Spacer(minLength: 8)
                        Button("Testar") { demoMotion() }
                            .buttonStyle(.plain).font(.callout.weight(.semibold))
                            .foregroundStyle(Mochi.action)
                    }
                    segmented(ForkMotionStyle.allCases.map { ($0.title, $0) }, selected: motion) {
                        ForkMotionStyle.choose($0)
                        motionRaw = $0.rawValue
                        demoMotion()
                    }
                }
                .padding(.vertical, 10)
                Divider().opacity(0.4)
                row("Bichinho na ilha", "Passeia e reage ao que acontece") {
                    Toggle("", isOn: Binding(get: { mascotOn }, set: {
                        mascotOn = $0; bounce += 1; NotchService.shared.syncWithPreferences()
                    })).labelsHidden().toggleStyle(.switch)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
        }
        // Fork (Mochi): same grouped card as the other pages.
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
    }

    /// The island as it rests now. Fork (Mochi): a short strip, the pill and
    /// its caption side by side, so the card has no empty wall.
    private var preview: some View {
        HStack(spacing: 14) {
            HStack(spacing: 9) {
                if mascotOn {
                    NotchMascotView(look: look, size: 15, cue: .celebrate, cueID: bounce)
                        .frame(width: 15, height: 15)
                }
                switch rest {
                case .clock: NotchRestingClock(part: .both, size: 12)
                case .music:
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 4).fill(Mochi.action)
                            .frame(width: 16, height: 16)
                        Text("Tocando agora").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                    }
                case .battery:
                    Label("82%", systemImage: "battery.75percent").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            .padding(.horizontal, 16).frame(height: 32)
            .background(Capsule().fill(Color.black.opacity(0.78)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
            .environment(\.colorScheme, .dark)
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: rest)
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: mascotOn)
            VStack(alignment: .leading, spacing: 2) {
                Text("Assim ela fica em repouso").font(.callout.weight(.semibold))
                Text(previewCaption).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(Mochi.lavender.opacity(0.14))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous))
    }

    private var previewCaption: String {
        "Clica na ilha de verdade pra abrir"
    }

    private func row<Trailing: View>(_ title: String, _ detail: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 10)
    }

    /// Fork (Mochi): the system's own segmented control, like every other
    /// choice in Settings.
    private func segmented<V: Hashable>(_ options: [(String, V)], selected: V, pick: @escaping (V) -> Void) -> some View {
        Picker("", selection: Binding(get: { selected }, set: { value in
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { pick(value) }
        })) {
            ForEach(options.indices, id: \.self) { index in Text(options[index].0).tag(options[index].1) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
}
