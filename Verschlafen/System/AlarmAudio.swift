import AVFoundation
import Observation

/// AlarmKit delivers scheduled alerts. After the puzzle opens, continue its
/// audible alarm across screen locks. No silent keepalive between wake-ups.
@MainActor @Observable
final class AlarmAudio {
    static let shared = AlarmAudio()

    private(set) var preview: AlarmSound?
    private(set) var previewPart = SongLength.full
    private(set) var failure: String?
    @ObservationIgnored private(set) var currentAlarm: AlarmSound?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var timeout: Task<Void, Never>?

    var isRinging: Bool { currentAlarm != nil && player?.isPlaying == true }
    var playingSong: AlarmSound? {
        guard isRinging, let currentAlarm, currentAlarm.isSong,
              player?.url?.lastPathComponent == currentAlarm.playbackFileName else { return nil }
        return currentAlarm
    }
    var previewPosition: TimeInterval { preview == nil ? 0 : player?.currentTime ?? 0 }
    var previewDuration: TimeInterval { preview == nil ? 0 : player?.duration ?? 0 }

    func listen(_ sound: AlarmSound) {
        guard currentAlarm == nil else { return }
        if preview == sound {
            stopPreview()
        } else {
            preview = sound
            previewPart = .full
            play(sound, loop: false)
        }
    }

    func changePart(_ part: SongLength, for sound: AlarmSound) {
        guard currentAlarm == nil, preview == sound, sound.isSong, previewPart != part else { return }
        previewPart = part
        play(sound, loop: false)
    }

    func stopPreview() {
        guard preview != nil, currentAlarm == nil else { return }
        preview = nil
        stop()
    }

    func enterBackground() {
        // Let an explicitly started song finish once, even with the screen off.
        if preview?.isSong != true || previewPart != .full { stopPreview() }
    }

    func seekPreview(_ sound: AlarmSound, to position: TimeInterval) {
        guard currentAlarm == nil, preview == sound, let player else { return }
        guard position < player.duration else { stopPreview(); return }
        player.currentTime = max(0, position)
        endPreview(after: player.duration - player.currentTime)
    }

    private func endPreview(after duration: TimeInterval) {
        timeout?.cancel()
        timeout = Task {
            try? await Task.sleep(for: .seconds(max(0, duration)))
            if !Task.isCancelled { self.stopPreview() }
        }
    }

    func ring(_ sound: AlarmSound?) {
        guard let sound else {
            if currentAlarm != nil {
                currentAlarm = nil
                stop()
            }
            return
        }
        if sound == currentAlarm, let player {
            guard !player.isPlaying else { return }
            // Return from an interruption at the same place in a long song.
            if (try? AVAudioSession.sharedInstance().setActive(true)) != nil, player.play() { return }
        }
        preview = nil
        currentAlarm = sound
        play(sound, loop: true)
    }

    private func play(_ sound: AlarmSound, loop: Bool) {
        timeout?.cancel()
        player?.stop()
        failure = nil
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
            let next: AVAudioPlayer
            do {
                let excerpt = !loop && previewPart == .excerpt
                next = try start(excerpt ? sound.shortFileName : sound.playbackFileName, loop: loop)
            } catch where loop && sound.isSong {
                // A failed song decode must still leave an audible wake-up.
                next = try start(sound.shortFileName, loop: true)
            }
            player = next
            if !loop { endPreview(after: next.duration) }
        } catch {
            failure = "Der Ton konnte nicht abgespielt werden. \(error.localizedDescription)"
            preview = nil
            stop()
        }
    }

    private func start(_ file: String, loop: Bool) throws -> AVAudioPlayer {
        let next = try Self.load(file)
        next.numberOfLoops = loop ? -1 : 0
        next.volume = loop ? 1 : 0.6
        #if DEBUG && targetEnvironment(simulator)
        // Exercise the real preview player and scrubber in UI tests without
        // sending sound to the host Mac. Never affects a ringing alarm.
        if !loop && ProcessInfo.processInfo.arguments.contains("SilentPreviews") { next.volume = 0 }
        #endif
        guard next.play() else { throw CocoaError(.fileReadUnknown) }
        return next
    }

    static func load(_ file: String) throws -> AVAudioPlayer {
        guard let url = Bundle.main.url(forResource: file, withExtension: nil)
        else { throw CocoaError(.fileReadNoSuchFile) }
        return try AVAudioPlayer(contentsOf: url)
    }

    private func stop() {
        timeout?.cancel()
        timeout = nil
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}
