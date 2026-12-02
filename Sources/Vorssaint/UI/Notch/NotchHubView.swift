// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): "Início", the island's home page. It gathers what lived in
// separate companion menu bar apps (not part of this repository):
//   Clima    → Open-Meteo for the place saved by a weather app (dev.kevyn.tempo "place")
//   Alexa    → a local Echo volume helper, 127.0.0.1:37641
//   Demandas → a local to-do helper, 127.0.0.1:47830
// Each card hides itself when its source is not there, so without the
// companion apps the page simply shows fewer cards.

import AppKit
import SwiftUI

// MARK: - Data

@MainActor
final class NotchHubStore: ObservableObject {
    static let shared = NotchHubStore()

    struct Weather: Equatable {
        var place: String
        var temperature: Double
        var feels: Double
        var high: Double
        var low: Double
        var code: Int
        var isDay: Bool
    }

    struct Echo: Equatable {
        var serial: String
        var name: String
        var volume: Int
        var muted: Bool
    }

    struct Demand: Identifiable, Equatable {
        var id: String
        var title: String
        var client: String
        var who: String
        var urgent: Bool
        var ts: Double
    }

    enum Detail { case weather, demands, alexa }
    struct Hour: Identifiable, Equatable { var id: Date { time }; var time: Date; var temp: Double; var code: Int; var rain: Int; var isDay: Bool }
    struct Day: Identifiable, Equatable { var id: Date { date }; var date: Date; var high: Double; var low: Double; var code: Int; var rain: Int }

    @Published var detail: Detail? { didSet { fitIsland() } }

    /// One row of cards (no Demandas card, no detail): the island shrinks to it.
    func fitIsland() {
        let compact: CGFloat? = !Self.islandDemands && detail == nil && !NotchTabPillsSupport.isOn() ? 104 : nil
        if NotchService.shared.hubCompactHeight != compact { NotchService.shared.hubCompactHeight = compact }
    }
    @Published var hours: [Hour] = []
    @Published var days: [Day] = []
    @Published var copiedPrompt: String?
    @Published var weather: Weather?
    @Published var echo: Echo?
    @Published var echoState: String?
    /// Mac paired with the Echo (address chosen in Echo Volume), nil = not set up.
    @Published var echoMacBT: (name: String, connected: Bool)?
    @Published var echoBTBusy = false
    @Published var echoCommandStatus: String?
    @Published var demands: [Demand]?
    @Published var demandsDoneToday = 0

    private var lastWeather: Date?
    private var timer: Timer?
    private var visible = 0

    func appeared() {
        visible += 1
        fitIsland()
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            MainActor.assumeIsolated { NotchHubStore.shared.refresh() }
        }
    }

    func disappeared() {
        visible = max(0, visible - 1)
        if visible == 0 { timer?.invalidate(); timer = nil }
    }

    func refreshWeatherIfStale() {
        if lastWeather.map({ Date().timeIntervalSince($0) > 600 }) ?? true {
            lastWeather = Date()   // one fetch at a time
            Task { await loadWeather() }
        }
    }

    static func weatherSymbol(_ code: Int, day: Bool) -> String { WeatherCard.symbol(code, day: day) }

    /// Demandas in the island (Início card + new-demand notices). Off by
    /// default: Kevyn keeps them only in the menu bar (2026-11-18).
    nonisolated static var islandDemands: Bool { UserDefaults.standard.bool(forKey: "forkIslandDemands") }

    func refresh() {
        Task { await loadEcho() }
        if Self.islandDemands { Task { await loadDemands() } }
        if lastWeather.map({ Date().timeIntervalSince($0) > 600 }) ?? true {
            Task { await loadWeather() }
        }
    }

    // Clima

    private func loadWeather() async {
        guard let data = UserDefaults(suiteName: "dev.kevyn.tempo")?.data(forKey: "place"),
              let place = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let lat = place["lat"] as? Double, let lon = place["lon"] as? Double else { return }
        let name = place["name"] as? String ?? ""
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            .init(name: "latitude", value: String(lat)), .init(name: "longitude", value: String(lon)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day"),
            .init(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "7"),
        ]
        guard let url = parts.url, let json = await Self.get(url),
              let current = json["current"] as? [String: Any],
              let daily = json["daily"] as? [String: Any] else { return }
        let high = (daily["temperature_2m_max"] as? [Double])?.first ?? 0
        let low = (daily["temperature_2m_min"] as? [Double])?.first ?? 0
        weather = Weather(place: name,
                          temperature: current["temperature_2m"] as? Double ?? 0,
                          feels: current["apparent_temperature"] as? Double ?? 0,
                          high: high, low: low,
                          code: current["weather_code"] as? Int ?? 0,
                          isDay: (current["is_day"] as? Int ?? 1) == 1)
        lastWeather = Date()
        // Próximas 12 horas a partir de agora, e os dias.
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = TimeZone(identifier: json["timezone"] as? String ?? "") ?? .current
        local.dateFormat = "yyyy-MM-dd'T'HH:mm"
        if let hourly = json["hourly"] as? [String: Any], let times = hourly["time"] as? [String] {
            let temps = hourly["temperature_2m"] as? [Double] ?? []
            let codes = hourly["weather_code"] as? [Int] ?? []
            let rains = hourly["precipitation_probability"] as? [Int] ?? []
            let isDay = hourly["is_day"] as? [Int] ?? []
            let now = Date().addingTimeInterval(-3600)
            hours = times.indices.compactMap { index -> Hour? in
                guard let time = local.date(from: times[index]), time > now,
                      temps.indices.contains(index), codes.indices.contains(index) else { return nil }
                return Hour(time: time, temp: temps[index], code: codes[index],
                            rain: rains.indices.contains(index) ? rains[index] : 0,
                            isDay: isDay.indices.contains(index) ? isDay[index] == 1 : true)
            }.prefix(12).map { $0 }
        }
        local.dateFormat = "yyyy-MM-dd"
        if let times = daily["time"] as? [String] {
            let highs = daily["temperature_2m_max"] as? [Double] ?? []
            let lows = daily["temperature_2m_min"] as? [Double] ?? []
            let codes = daily["weather_code"] as? [Int] ?? []
            let rains = daily["precipitation_probability_max"] as? [Int] ?? []
            days = times.indices.compactMap { index -> Day? in
                guard let date = local.date(from: times[index]), highs.indices.contains(index),
                      lows.indices.contains(index), codes.indices.contains(index) else { return nil }
                return Day(date: date, high: highs[index], low: lows[index], code: codes[index],
                           rain: rains.indices.contains(index) ? rains[index] : 0)
            }
        }
    }

    // Alexa

    private func loadEcho() async {
        guard let json = await Self.get(URL(string: "http://127.0.0.1:37641/devices")!) else {
            let status = await Self.get(URL(string: "http://127.0.0.1:37641/status")!)
            echoState = status?["state"] as? String
            echo = nil
            return
        }
        echoState = nil
        let devices = json["devices"] as? [[String: Any]] ?? []
        guard let device = devices.first(where: { ($0["online"] as? Bool) == true && ($0["group"] as? Bool) != true })
                ?? devices.first else { echo = nil; return }
        echo = Echo(serial: device["serial"] as? String ?? "",
                    name: device["name"] as? String ?? "Echo",
                    volume: device["volume"] as? Int ?? 0,
                    muted: device["muted"] as? Bool ?? false)
    }

    func setEchoVolume(_ volume: Int) {
        guard var current = echo else { return }
        let clamped = min(100, max(0, volume))
        current.volume = clamped
        echo = current
        let body = ["serial": current.serial, "volume": clamped] as [String: Any]
        Task {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:37641/volume")!, timeoutInterval: 6)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = try? await URLSession.shared.data(for: request)
        }
    }

    func toggleEchoMute() {
        guard let echo else { return }
        if echo.volume > 0 {
            UserDefaults.standard.set(echo.volume, forKey: "forkEchoUnmuteVolume")
            setEchoVolume(0)
        } else {
            let back = UserDefaults.standard.integer(forKey: "forkEchoUnmuteVolume")
            setEchoVolume(back > 0 ? back : 40)
        }
    }

    func sendEchoCommand(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let echo else { return }
        echoCommandStatus = "mandando…"
        Task {
            let ok = await Self.post("http://127.0.0.1:37641/command", ["serial": echo.serial, "text": trimmed])
            echoCommandStatus = ok ? "a Alexa recebeu" : "não rolou"
            try? await Task.sleep(for: .seconds(2.5))
            echoCommandStatus = nil
        }
    }

    func loadEchoBluetooth() async {
        guard let echo,
              let json = await Self.get(URL(string: "http://127.0.0.1:37641/bluetooth?serial=\(echo.serial)")!) else {
            echoMacBT = nil; return
        }
        let list = json["devices"] as? [[String: Any]] ?? []
        // Same pick as Echo Volume (Store.macBT): saved address, else this Mac's name, else the only "mac".
        let name = { (d: [String: Any]) in (d["name"] as? String ?? "").lowercased() }
        let me = (Host.current().localizedName ?? "").lowercased()
        let macs = list.filter { name($0).contains("mac") }
        let picked = UserDefaults(suiteName: "dev.kevyn.echovolume")?.string(forKey: "btAddress")
            .flatMap { address in list.first { ($0["address"] as? String) == address } }
            ?? (me.isEmpty ? nil : list.first { name($0) == me || name($0).contains(me) || me.contains(name($0)) })
            ?? (macs.count == 1 ? macs[0] : nil)
        if let mac = picked {
            echoMacBT = (mac["name"] as? String ?? "Mac", mac["connected"] as? Bool ?? false)
        } else {
            echoMacBT = nil
        }
    }

    /// Echo Volume does the connect + switches the Mac's sound output itself.
    func toggleEchoBluetooth() {
        guard !echoBTBusy else { return }
        echoBTBusy = true
        DistributedNotificationCenter.default().postNotificationName(
            .init("dev.kevyn.echovolume.bluetooth"), object: nil, userInfo: nil, deliverImmediately: true)
        Task {
            let before = echoMacBT?.connected
            for _ in 0..<12 {
                try? await Task.sleep(for: .seconds(1.5))
                await loadEchoBluetooth()
                if echoMacBT?.connected != before { break }
            }
            echoBTBusy = false
        }
    }

    private static func post(_ url: String, _ body: [String: Any]) async -> Bool {
        var request = URLRequest(url: URL(string: url)!, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    // Demandas

    private func loadDemands() async {
        guard let json = await Self.get(URL(string: "http://127.0.0.1:47830/demands")!) else { demands = nil; return }
        let open = json["open"] as? [[String: Any]] ?? []
        demands = open.filter { ($0["mine"] as? Bool) == true }.map {
            Demand(id: $0["id"] as? String ?? UUID().uuidString,
                   title: $0["title"] as? String ?? "",
                   client: $0["client"] as? String ?? "",
                   who: $0["who"] as? String ?? "",
                   urgent: $0["urgent"] as? Bool ?? false,
                   ts: $0["ts"] as? Double ?? 0)
        }
        .sorted { ($0.urgent ? 1 : 0, $0.ts) > ($1.urgent ? 1 : 0, $1.ts) }
        demandsDoneToday = ((json["doneToday"] as? [[String: Any]]) ?? []).filter { ($0["mine"] as? Bool) == true }.count
    }

    func markDone(_ demand: Demand) {
        demands?.removeAll { $0.id == demand.id }
        demandsDoneToday += 1
        Task {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:47830/done")!, timeoutInterval: 6)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["id": demand.id])
            _ = try? await URLSession.shared.data(for: request)
            await loadDemands()
        }
    }

    /// O mesmo prompt que o Demandas monta pro Claude Code, copiado.
    func copyPrompt(_ demand: Demand) {
        Task {
            var parts = URLComponents(string: "http://127.0.0.1:47830/prompt")!
            parts.queryItems = [.init(name: "id", value: demand.id)]
            guard let url = parts.url, let json = await Self.get(url), let text = json["text"] as? String else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copiedPrompt = demand.id
            try? await Task.sleep(for: .seconds(2))
            if copiedPrompt == demand.id { copiedPrompt = nil }
        }
    }

    static func openDemandas() {
        DistributedNotificationCenter.default().postNotificationName(
            .init("dev.kevyn.zappendente.open"), object: nil, userInfo: nil, deliverImmediately: true)
    }

    static func openApp(_ name: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/\(name).app"))
    }

    private static func get(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

// MARK: - Page

struct NotchHubView: View {
    let size: CGSize
    @ObservedObject private var store = NotchHubStore.shared

    var body: some View {
        Group {
            switch store.detail {
            case .weather?:
                WeatherDetail(store: store)
                    .notchBand(leading: { NotchBandBackButton(title: "Clima") { back() } })
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            case .demands?:
                DemandsDetail(store: store)
                    .notchBand(leading: { NotchBandBackButton(title: "Demandas") { back() } })
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            case .alexa?:
                AlexaDetail(store: store)
                    .notchBand(leading: { NotchBandBackButton(title: "Alexa") { back() } })
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            case nil where NotchTabPillsSupport.isOn():
                // Fork (Mochi): with the pill bar, this page is "Tempo": the
                // forecast itself, with Alexa one click away in the row.
                WeatherDetail(store: store)
                    .notchBand(trailing: {
                        NotchIconButton(symbol: "homepod.fill", title: "Alexa") {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { store.detail = .alexa }
                        }
                    })
                    .transition(.opacity)
            case nil:
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        if let weather = store.weather { WeatherCard(weather: weather) }
                        EchoCard(echo: store.echo, state: store.echoState)
                    }
                    .frame(height: NotchHubStore.islandDemands ? 100 : nil)
                    .frame(maxHeight: NotchHubStore.islandDemands ? nil : .infinity)
                    if NotchHubStore.islandDemands {
                        DemandsCard(demands: store.demands, doneToday: store.demandsDoneToday)
                            .frame(maxHeight: .infinity)
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { store.appeared() }
        .onDisappear { store.disappeared(); store.detail = nil }
    }

    private func back() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { store.detail = nil }
    }
}

/// The card every hub tile sits on: the island's soft glass.
private struct HubCard<Content: View>: View {
    var action: (() -> Void)?
    var vertical: CGFloat = 10
    @ViewBuilder let content: () -> Content

    var body: some View {
        let inner = content()
            .padding(.horizontal, 12).padding(.vertical, vertical)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(NotchControlSurface(cornerRadius: 24))  // Fork (Mochi): concentric with the 36pt island
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        if let action {
            Button(action: action) { inner }.buttonStyle(NotchButtonStyle(cornerRadius: 24))
        } else {
            inner
        }
    }
}

private struct HubLabel: View {
    let symbol: String
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            MochiIconTile(symbol: symbol, size: 20, forceDark: true)
            Text(title).font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.6)).lineLimit(1)
        }
    }
}

// MARK: Clima

private struct WeatherCard: View {
    let weather: NotchHubStore.Weather

    var body: some View {
        HubCard(action: { withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { NotchHubStore.shared.detail = .weather } }) {
            VStack(alignment: .leading, spacing: 4) {
                HubLabel(symbol: "location.fill", title: weather.place)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(Int(weather.temperature.rounded()))°")
                        .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    Image(systemName: Self.symbol(weather.code, day: weather.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 22))
                }
                Text("\(Self.label(weather.code)) · ↑\(Int(weather.high.rounded()))° ↓\(Int(weather.low.rounded()))°")
                    .font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
        }
    }

    static func symbol(_ code: Int, day: Bool) -> String {
        switch code {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func label(_ code: Int) -> String {
        switch code {
        case 0: return "Céu limpo"
        case 1: return "Quase limpo"
        case 2: return "Parcialmente nublado"
        case 3: return "Nublado"
        case 45, 48: return "Neblina"
        case 51...57: return "Garoa"
        case 61...67: return "Chuva"
        case 80...82: return "Pancadas"
        case 71...77, 85, 86: return "Neve"
        case 95...99: return "Tempestade"
        default: return "Tempo"
        }
    }
}

// MARK: Alexa

private struct EchoCard: View {
    let echo: NotchHubStore.Echo?
    let state: String?

    var body: some View {
        HubCard(action: echo == nil ? { NotchHubStore.openApp("Echo Volume") } : { withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { NotchHubStore.shared.detail = .alexa } }) {
            VStack(alignment: .leading, spacing: 6) {
                HubLabel(symbol: "homepod.fill", title: echo?.name ?? "Alexa")
                if let echo {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(echo.volume)").font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText(value: Double(echo.volume)))
                        Text("%").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.5))
                        Spacer(minLength: 4)
                        stepper("minus", echo.volume - 10)
                        stepper("plus", echo.volume + 10)
                    }
                    NotchMeter(value: Double(echo.volume) / 100, height: 5)
                } else {
                    Spacer(minLength: 0)
                    Text(state == nil ? "Echo Volume fechado" : "Alexa conectando…")
                        .font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.6))
                    Text("Clique pra abrir").font(.system(size: 10, design: .rounded)).foregroundStyle(.white.opacity(0.4))
                }
            }
        }
    }

    private func stepper(_ symbol: String, _ value: Int) -> some View {
        Button {
            withAnimation(.snappy) { NotchHubStore.shared.setEchoVolume(value) }
        } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                .foregroundStyle(Mochi.sky)
                .frame(width: 26, height: 26)
                .background(Mochi.sky.opacity(0.18), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 13))
        .help(symbol == "plus" ? "Aumentar volume da Alexa" : "Diminuir volume da Alexa")
    }
}

// MARK: Alexa (detail)

private final class AlexaAsk: ObservableObject { @Published var text = "" }

private struct AlexaDetail: View {
    @ObservedObject var store: NotchHubStore
    @StateObject private var ask = AlexaAsk()
    private let chips = ["toca lofi", "pausa", "boa noite"]

    var body: some View {
        if let echo = store.echo {
            HStack(spacing: 8) {
                volumeCard(echo)
                VStack(spacing: 8) {
                    askCard
                    bluetoothCard
                }
            }
            .task { await store.loadEchoBluetooth() }
        } else {
            NotchEmptyView(symbol: "homepod", message: store.echoState == nil
                           ? "O Echo Volume está fechado." : "Alexa conectando…")
        }
    }

    private func volumeCard(_ echo: NotchHubStore.Echo) -> some View {
        HubCard {
            VStack(alignment: .leading, spacing: 8) {
                HubLabel(symbol: "homepod.fill", title: echo.name)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(echo.volume)").font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(echo.volume)))
                    Text("%").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.5))
                }
                EchoSlider(value: echo.volume) { store.setEchoVolume($0) }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    pill("minus", nil) { store.setEchoVolume(echo.volume - 10) }
                    pill(echo.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                         echo.volume == 0 ? "voltar som" : "silenciar", wide: true) { store.toggleEchoMute() }
                    pill("plus", nil) { store.setEchoVolume(echo.volume + 10) }
                }
            }
            .animation(.snappy, value: echo.volume)
        }
        .frame(width: 168)
    }

    private var askCard: some View {
        HubCard {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    HubLabel(symbol: "bubble.left.fill", title: "Fala com a Alexa")
                    Spacer()
                    if let status = store.echoCommandStatus {
                        Text(status).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(Mochi.sky)
                    }
                }
                HStack(spacing: 6) {
                    TextField("pede algo pra Alexa…", text: $ask.text)
                        .textFieldStyle(.plain).font(.system(size: 12.5, design: .rounded))
                        .onSubmit(send)
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 18))
                            .foregroundStyle(ask.text.trimmingCharacters(in: .whitespaces).isEmpty ? .white.opacity(0.25) : Mochi.sky)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, 10).padding(.trailing, 4).frame(height: 30)
                .background(.white.opacity(0.08), in: Capsule())
                HStack(spacing: 5) {
                    ForEach(chips, id: \.self) { chip in
                        Button { store.sendEchoCommand(chip) } label: {
                            Text(chip).font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .padding(.horizontal, 8).frame(height: 22)
                                .background(.white.opacity(0.08), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(NotchButtonStyle(cornerRadius: 11)).fixedSize()
                    }
                }
            }
        }
    }

    private var bluetoothCard: some View {
        let mac = store.echoMacBT
        return HubCard(action: mac == nil ? { NotchHubStore.openApp("Echo Volume") } : { store.toggleEchoBluetooth() }) {
            HStack(spacing: 8) {
                MochiIconTile(symbol: "airplayaudio", size: 20, forceDark: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Som do Mac no Echo").font(.system(size: 12, weight: .semibold, design: .rounded))
                    Text(store.echoBTBusy ? "trocando…" : mac == nil ? "configurar no Echo Volume"
                         : mac!.connected ? "tocando no Echo" : "tocando no Mac")
                        .font(.system(size: 10, design: .rounded)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 4)
                if store.echoBTBusy {
                    ProgressView().controlSize(.small)
                } else if let mac {
                    Capsule().fill(mac.connected ? Mochi.sky : .white.opacity(0.18))
                        .frame(width: 30, height: 18)
                        .overlay(Circle().fill(.white).padding(2), alignment: mac.connected ? .trailing : .leading)
                }
            }
        }
        .frame(height: 50)
    }

    private func pill(_ symbol: String, _ label: String?, wide: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                if let label { Text(label).font(.system(size: 11, weight: .semibold, design: .rounded)) }
            }
            .foregroundStyle(Mochi.sky)
            .frame(maxWidth: wide ? .infinity : nil).frame(width: wide ? nil : 30, height: 28)
            .background(Mochi.sky.opacity(0.18), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 14))
    }

    private func send() {
        let text = ask.text
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.sendEchoCommand(text)
        ask.text = ""
    }
}

/// Drag to set the Echo volume, in steps of 10.
private struct EchoSlider: View {
    let value: Int
    let onChange: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fraction = CGFloat(value) / 100
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14))
                Capsule().fill(Mochi.sky).frame(width: max(10, width * fraction))
                Circle().fill(.white).frame(width: 14, height: 14)
                    .offset(x: max(0, min(width - 14, width * fraction - 7)))
            }
            .frame(height: 10)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let step = Int((drag.location.x / max(1, width) * 10).rounded()) * 10
                let new = min(100, max(0, step))
                if new != value { onChange(new) }
            })
        }
        .frame(height: 18)
    }
}

// MARK: Demandas

private struct DemandsCard: View {
    let demands: [NotchHubStore.Demand]?
    let doneToday: Int

    var body: some View {
        HubCard(action: { withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { NotchHubStore.shared.detail = .demands } }, vertical: 8) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    HubLabel(symbol: "flame.fill", title: "Demandas pra mim")
                    Spacer(minLength: 4)
                    if let demands {
                        Text(demands.isEmpty ? "tudo em dia" : "\(demands.count) abertas")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(demands.isEmpty ? Mochi.matcha : Mochi.sakura)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background((demands.isEmpty ? Mochi.matcha : Mochi.sakura).opacity(0.16), in: Capsule())
                    }
                }
                if let demands {
                    if demands.isEmpty {
                        Text(doneToday > 0 ? "\(doneToday) feitas hoje. Respira 🌿" : "Nada esperando por ti agora.")
                            .font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.65))
                    } else {
                        // As many rows as the card has room for.
                        GeometryReader { proxy in
                            // Fork (Mochi): tighter rows so the card fills instead of leaving a gap.
                            let fits = max(1, Int((proxy.size.height + 4) / 18))
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(demands.prefix(fits)) { demand in row(demand).frame(height: 14) }
                            }
                        }
                    }
                } else {
                    Text("O app Demandas está fechado.")
                        .font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.55))
                }
            }
        }
    }

    private func row(_ demand: NotchHubStore.Demand) -> some View {
        HStack(spacing: 8) {
            Circle().fill(demand.urgent ? Color.red : Mochi.lavender).frame(width: 6, height: 6)
            Text(demand.title).font(.system(size: 12, weight: .medium, design: .rounded)).lineLimit(1)
            Spacer(minLength: 6)
            Text(demand.client).font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            Text(Self.waiting(demand.ts)).font(.system(size: 10, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.4))
        }
    }

    static func waiting(_ ts: Double) -> String {
        guard ts > 0 else { return "" }
        let hours = Int(Date().timeIntervalSince1970 - ts) / 3600
        return hours < 1 ? "agora" : hours < 24 ? "\(hours)h" : "\(hours / 24)d"
    }
}

// MARK: - Detalhes

private struct WeatherDetail: View {
    @ObservedObject var store: NotchHubStore

    static let hourFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "pt_BR"); f.dateFormat = "HH"; return f
    }()
    static let dayFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "pt_BR"); f.dateFormat = "EEE"; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Array(store.hours.enumerated()), id: \.element.id) { index, hour in
                        VStack(spacing: 5) {
                            Text(index == 0 ? "Agora" : WeatherDetail.hourFormat.string(from: hour.time) + "h")
                                .font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.6))
                            Image(systemName: WeatherCard.symbol(hour.code, day: hour.isDay))
                                .symbolRenderingMode(.multicolor).font(.system(size: 16)).frame(height: 18)
                            Text("\(Int(hour.temp.rounded()))°").font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text(hour.rain >= 20 ? "\(hour.rain)%" : " ")
                                .font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(Mochi.sky)
                        }
                        .frame(width: 44).padding(.vertical, 8)
                        .background(index == 0 ? Mochi.lavender.opacity(0.16) : .clear,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.never)
            .modifier(NotchControlSurface(cornerRadius: 20))

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    let lowest = store.days.map(\.low).min() ?? 0
                    let highest = store.days.map(\.high).max() ?? 1
                    ForEach(Array(store.days.enumerated()), id: \.element.id) { index, day in
                        HStack(spacing: 10) {
                            Text(index == 0 ? "Hoje" : WeatherDetail.dayFormat.string(from: day.date).replacingOccurrences(of: ".", with: "").capitalized)
                                .font(.system(size: 12, weight: .semibold, design: .rounded)).frame(width: 40, alignment: .leading)
                            Image(systemName: WeatherCard.symbol(day.code, day: true))
                                .symbolRenderingMode(.multicolor).font(.system(size: 14)).frame(width: 22)
                            Text(day.rain >= 20 ? "\(day.rain)%" : "")
                                .font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(Mochi.sky)
                                .frame(width: 30, alignment: .leading)
                            Text("\(Int(day.low.rounded()))°").font(.system(size: 12, design: .rounded))
                                .foregroundStyle(.white.opacity(0.55)).frame(width: 28, alignment: .trailing)
                            GeometryReader { proxy in
                                let span = max(1, highest - lowest)
                                let start = (day.low - lowest) / span * proxy.size.width
                                let width = max(6, (day.high - day.low) / span * proxy.size.width)
                                ZStack(alignment: .leading) {
                                    Capsule().fill(.white.opacity(0.1))
                                    Capsule().fill(Mochi.meterFill).frame(width: width).offset(x: start)
                                }
                            }
                            .frame(height: 5)
                            Text("\(Int(day.high.rounded()))°").font(.system(size: 12, weight: .semibold, design: .rounded))
                                .frame(width: 28, alignment: .trailing)
                        }
                        .frame(height: 28)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
            }
            .scrollIndicators(.never)
            .modifier(NotchControlSurface(cornerRadius: 20))
        }
    }
}

private struct DemandsDetail: View {
    @ObservedObject var store: NotchHubStore

    var body: some View {
        if let demands = store.demands, !demands.isEmpty {
            ScrollView(.vertical) {
                LazyVStack(spacing: 7) {
                    ForEach(demands) { demand in
                        row(demand)
                            .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                content.scaleEffect(phase.isIdentity ? 1 : 0.9).opacity(phase.isIdentity ? 1 : 0.35)
                            }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.never)
            .animation(.spring(response: 0.34, dampingFraction: 0.8), value: demands.map(\.id))
        } else {
            NotchEmptyView(symbol: "checkmark.seal", message: store.demands == nil
                           ? "O app Demandas está fechado." : "Nada esperando por ti. Respira 🌿")
        }
    }

    private func row(_ demand: NotchHubStore.Demand) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return HStack(spacing: 10) {
            Circle().fill(demand.urgent ? Color.red : Mochi.lavender).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(demand.title).font(.system(size: 12.5, weight: .semibold, design: .rounded)).lineLimit(2)
                Text([demand.client, demand.who, DemandsCard.waiting(demand.ts)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 10.5, design: .rounded)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 6)
            NotchIconButton(symbol: store.copiedPrompt == demand.id ? "checkmark" : "sparkles",
                            title: "Copiar prompt pro Claude Code") { store.copyPrompt(demand) }
            NotchIconButton(symbol: "checkmark.circle", title: "Marcar como feita") {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) { store.markDone(demand) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.white.opacity(0.05), in: shape)
        .background(Mochi.cardWash(selected: false), in: shape)
        .overlay(shape.strokeBorder(Mochi.rim(dark: true).opacity(0.55), lineWidth: 0.6))
        .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
    }
}
