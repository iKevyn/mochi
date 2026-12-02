// Fork (Mochi): while a song plays, the verse being sung shows INSIDE the
// resting island (between the cover and the bars), like a live caption. It
// changes with each line, the island glides to the new width, and it goes away
// on a pause, a gap, an empty line or when the island opens.

import AppKit
import Combine

final class MochiLyricsPingo: ObservableObject {
    static let shared = MochiLyricsPingo()
    static let defaultsKey = "forkLyricsPingo"
    static var enabled: Bool { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
    /// A verse with nothing after it (a solo, the outro) does not hang forever.
    static let maxHold: TimeInterval = 9

    private var subscriptions = Set<AnyCancellable>()
    private var tick: DispatchWorkItem?
    private var running = false
    /// The verse the island shows now, nil when none.
    @Published private(set) var verse: String?

    private func setVerse(_ text: String?) {
        guard verse != text else { return }
        verse = text
        NotchService.shared.lyricVerseChanged()
    }

    private init() {}

    func start() {
        guard !running else { return }
        running = true
        let music = NotchMusicService.shared
        let lyrics = NotchLyricsService.shared
        let notch = NotchService.shared
        Publishers.MergeMany(
            music.$playback.map { _ in () }.eraseToAnyPublisher(),
            lyrics.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            notch.$expanded.map { _ in () }.eraseToAnyPublisher(),
            notch.$hiddenInFullscreen.map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in () }
                .eraseToAnyPublisher())
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &subscriptions)
        refresh()
    }

    func stop() {
        running = false
        subscriptions.removeAll()
        tick?.cancel(); tick = nil
        NotchLyricsService.shared.setBackground(false, playback: nil)
        setVerse(nil)
    }

    /// defaults write com.vorssaint.utils.dev forkLyricsDebug -bool true → /tmp/mochi-lyrics.log
    private func debug(_ text: @autoclosure () -> String) {
        guard UserDefaults.standard.bool(forKey: "forkLyricsDebug") else { return }
        let line = "\(Date()) \(text())\n"
        if let handle = FileHandle(forWritingAtPath: "/tmp/mochi-lyrics.log") {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else { try? line.write(toFile: "/tmp/mochi-lyrics.log", atomically: true, encoding: .utf8) }
    }

    private func refresh() {
        tick?.cancel(); tick = nil
        defer {
            let p = NotchMusicService.shared.playback
            debug("playing=\(p?.isPlaying ?? false) pos=\(p?.hasPosition ?? false) state=\(NotchLyricsService.shared.state) lines=\(NotchLyricsService.shared.lyrics?.lines.count ?? -1) verse=\(verse ?? "-")")
        }
        let music = NotchMusicService.shared
        let service = NotchLyricsService.shared
        guard running, Self.enabled, NotchLyricsSupport.isEnabled(),
              let playback = music.playback, playback.isPlaying else {
            service.setBackground(false, playback: nil)
            setVerse(nil)
            return
        }
        service.setBackground(true, playback: playback)
        let notch = NotchService.shared
        guard !notch.expanded, !notch.hiddenInFullscreen,
              let lyrics = service.lyrics, !lyrics.instrumental, !lyrics.lines.isEmpty,
              playback.hasPosition else {
            setVerse(nil)
            return
        }
        let now = Date()
        let offset = service.offset
        let position = playback.position(at: now)
        var next = lyrics.changeDates(for: playback, offset: offset, from: now)
            .dropFirst().first { $0 > now && $0 != .distantFuture }
        let index = lyrics.activeIndex(at: position, offset: offset)
        let line = index.map { lyrics.lines[$0] }
        let text = line?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sung = line.map { position - ($0.time + offset) } ?? 0
        if text.isEmpty || text == "♪" || sung > Self.maxHold {
            setVerse(nil)
        } else {
            setVerse(text)
            // Wake again when the verse has hung long enough, if before the next one.
            let rate = playback.rate > 0 ? playback.rate : 1
            let holdEnd = now.addingTimeInterval((Self.maxHold - sung) / rate + 0.05)
            next = min(next ?? holdEnd, holdEnd)
        }
        guard let next else { return }
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        tick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.02, next.timeIntervalSince(now) + 0.01), execute: work)
    }
}
