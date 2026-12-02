// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): lê o cronômetro da janela da chamada quando o app não o
// expõe pela Acessibilidade (o WhatsApp não expõe). Captura só aquela janela
// (ScreenCaptureKit, a permissão de Gravação de Tela que a ilha já usa) e
// acha o "m:ss" com o Vision.

import AppKit
import ScreenCaptureKit
import Vision

enum NotchCallOCR {
    /// Segundos mostrados na janela da call e o instante da captura.
    static func read(pid: pid_t, debugImage: URL? = nil) async -> (seconds: Int, at: Date)? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        else { return nil }
        let windows = content.windows.filter { $0.owningApplication?.processID == pid && $0.frame.width > 120 }
        // a janela da call primeiro ("… voice call", "… video call", "chamada")
        let ordered = windows.sorted { score($0) > score($1) }
        for window in ordered.prefix(2) {
            let config = SCStreamConfiguration()
            let scale: CGFloat = 2
            config.width = Int(window.frame.width * scale)
            config.height = Int(window.frame.height * scale)
            config.showsCursor = false
            let filter = SCContentFilter(desktopIndependentWindow: window)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            else { continue }
            let at = Date()
            if let debugImage { save(image, to: debugImage) }
            if let s = recognize(image) { return (s, at) }
        }
        return nil
    }

    private static func score(_ w: SCWindow) -> Int {
        let t = (w.title ?? "").lowercased()
        return (t.contains("call") || t.contains("chamada") || t.contains("ligação")) ? 2 : (w.isOnScreen ? 1 : 0)
    }

    private static func recognize(_ image: CGImage) -> Int? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil else { return nil }
        let texts = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        NotchCallService.log("ocr: \(texts.prefix(20))")
        for t in texts {
            if let s = NotchCallService.parse(t) { return s }
            // às vezes vem junto de outro texto ("Ky • 04:12")
            for word in t.split(whereSeparator: { " •·|-–".contains($0) }) {
                if let s = NotchCallService.parse(String(word)) { return s }
            }
        }
        return nil
    }

    private static func save(_ image: CGImage, to url: URL) {
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
