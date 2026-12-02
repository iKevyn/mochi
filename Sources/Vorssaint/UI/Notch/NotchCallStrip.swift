// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): a ilha fechada durante uma chamada, como no iPhone:
// telefone verde e o tempo da call. Clicar traz o app da chamada;
// o alto-falante abre o Mixer da ilha pra baixar o volume da call.

import SwiftUI

/// Cápsula flutuante (Mac sem notch).
struct NotchCapsuleCallStrip: View {
    @ObservedObject var service: NotchService
    let size: CGSize
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var calls = NotchCallService.shared

    var body: some View {
        NotchStripHold(calls.call, shows: calls.call != nil) { call in
            if let call { row(call) }
        }
    }

    private func row(_ call: NotchCall) -> some View {
        let geometry = displayGeometry ?? service.geometry
        let side = NotchCapsuleLayout.side(geometry)
        return HStack(spacing: NotchCapsuleLayout.spacing) {
            // telefone + tempo: volta pra janela da call
            Button { calls.activate() } label: {
                TimelineView(.periodic(from: call.start, by: 1)) { context in
                    let text = NotchCallSupport.elapsedText(since: call.start, now: context.date)
                    HStack(spacing: NotchCapsuleLayout.spacing) {
                        Image(systemName: NotchCallSupport.symbol)
                            .font(.system(size: NotchCapsuleLayout.symbolSize, weight: .medium))
                        Text(text)
                            .font(Font(NotchCapsuleLayout.readingFont as CTFont)).monospacedDigit()
                            .lineLimit(1).fixedSize()
                            // 9:59 → 10:00 muda a largura; o serviço mede igual
                            .onChange(of: NotchCallSupport.readingShape(since: call.start, now: context.date)) { _, _ in
                                DispatchQueue.main.async { service.refreshPresentation() }
                            }
                    }
                    .foregroundStyle(.green)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .help("Voltar pra chamada no \(call.name)")
            Spacer(minLength: NotchCapsuleLayout.groupSpacing - NotchCapsuleLayout.spacing)
            HStack(spacing: NotchCallSupport.buttonGap) {
                if AppFeature.mixer.isAvailable {
                    NotchCallButton(symbol: "speaker.wave.2.fill", fill: .white.opacity(0.16), tint: .white,
                                    help: "Volume da chamada", control: .volume) { calls.openVolume() }
                }
                NotchCallButton(symbol: calls.muted ? "mic.slash.fill" : "mic.fill",
                                fill: calls.muted ? .white : .white.opacity(0.16),
                                tint: calls.muted ? .black : .white,
                                help: calls.muted ? "Desmutar" : "Mutar", control: .mute) { calls.toggleMute() }
                if calls.canHangUp {
                    NotchCallButton(symbol: "phone.down.fill", fill: Color(red: 1, green: 0.23, blue: 0.19),
                                    tint: .white, help: "Desligar", control: .end) { calls.hangUp() }
                }
            }
        }
        .padding(.leading, side + NotchCapsuleLayout.endPadding)
        .padding(.trailing, side + NotchCapsuleLayout.endPadding)
        .frame(width: size.width, height: geometry.stripHeight)
        .accessibilityIdentifier("notch.call")
    }
}

/// botão redondo da call (mutar / desligar)
struct NotchCallButton: View {
    let symbol: String
    let fill: Color
    let tint: Color
    let help: String
    let control: NotchCallService.Control
    let action: () -> Void
    @StateObject private var hover = NotchCallHover()

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: NotchCallSupport.buttonSide, height: NotchCallSupport.buttonSide)
                .background(Circle().fill(fill))
                .brightness(hover.on ? 0.08 : 0)
                .scaleEffect(hover.on ? 1.06 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in
            withAnimation(.easeOut(duration: 0.12)) { hover.on = h }
            let calls = NotchCallService.shared
            if h { calls.hovered = control } else if calls.hovered == control { calls.hovered = nil }
        }
        .help(help)
        .accessibilityLabel(help)
    }
}

final class NotchCallHover: ObservableObject { @Published var on = false }

/// Faixa em volta da câmera (tela com notch).
struct NotchCallStrip: View {
    @ObservedObject var service: NotchService
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var calls = NotchCallService.shared

    var body: some View {
        NotchStripHold(calls.call, shows: calls.call != nil) { call in
            if let call { strip(call) }
        }
    }

    private func strip(_ call: NotchCall) -> some View {
        let geometry = displayGeometry ?? service.compactActivityGeometry
        let height = geometry.compactActivityContentHeight
        let wing = geometry.compactActivityWingWidth
        let iconSize = NotchTimerSupport.stripIconSize(height: height)
        let textSize = NotchTimerSupport.stripTextSize(height: height)
        return Button { calls.activate() } label: {
            TimelineView(.periodic(from: call.start, by: 1)) { context in
                HStack(spacing: 0) {
                    Image(systemName: NotchCallSupport.symbol)
                        .font(.system(size: iconSize, weight: .medium))
                        .padding(.leading, geometry.compactActivityEdgeInset(boxHeight: iconSize, radius: iconSize / 2))
                        .frame(width: wing, height: height, alignment: .leading)
                    Color.clear.frame(width: geometry.compactActivityCameraGap)
                    Text(NotchCallSupport.elapsedText(since: call.start, now: context.date))
                        .font(.system(size: textSize, weight: .medium)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .padding(.trailing, geometry.compactActivityEdgeInset(boxHeight: textSize * 0.72, radius: 0))
                        .frame(width: wing, height: height, alignment: .trailing)
                }
                .foregroundStyle(.green)
                .frame(height: height)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, geometry.compactActivityHorizontalPadding)
        .padding(.top, geometry.compactActivityTopPadding)
        .accessibilityLabel("Chamada no \(call.name)")
        .accessibilityIdentifier("notch.call")
    }
}
