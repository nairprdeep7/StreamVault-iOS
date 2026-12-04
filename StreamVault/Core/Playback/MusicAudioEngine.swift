import AVFoundation
import Foundation
import MediaPlayer
import SwiftUI
import UIKit

/// Pure audio-only Music Playback Engine for Music Mode ONLY.
/// - Guaranteed continuous background playback when screen is locked or user switches apps.
/// - Strictly NO Picture-in-Picture and NO video rendering.
/// - Configures AVAudioSession (.playback, .default) and registers isolated MPRemoteCommandCenter
///   handlers + MPNowPlayingInfoCenter metadata (title, artist, album, artwork, progress, rate).
/// - Preserves queue and playback position across background/foreground transitions and handles
///   calls, alarms, headphone disconnects, and audio-route changes without duplicate sessions.
@MainActor
@Observable
public final class MusicAudioEngine {
    public private(set) var currentTrack: MusicTrack?
    public private(set) var queue: [MusicTrack] = []
    public private(set) var currentIndex: Int = 0
    public private(set) var isPlaying: Bool = false
    public private(set) var isBuffering: Bool = false
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var isShuffleEnabled: Bool = false
    public private(set) var repeatMode: PlaybackRepeatMode = .off
    public private(set) var errorMessage: String?
    public var isFullPlayerPresented: Bool = false

    public var onTrackPositionChanged: ((MusicTrack, TimeInterval) -> Void)?

    private let settings: GlobalSettingsStore
    private var queuePlayer: AVQueuePlayer?
    private var originalQueue: [MusicTrack] = []
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?
    private var stallObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var timeControlObservation: NSKeyValueObservation?
    private var artworkTask: Task<Void, Never>?
    private var cachedArtworkImage: UIImage?
    private var remoteCommandTokens: [(MPRemoteCommand, Any)] = []
    private var wasPlayingBeforeInterruption: Bool = false
    private var lastSavedTick: TimeInterval = -10

    public init(settings: GlobalSettingsStore) {
        self.settings = settings
        observeAudioSessionAndLifecycleNotifications()
    }

    public func play(
        track: MusicTrack,
        inQueue tracks: [MusicTrack]? = nil,
        startPosition: TimeInterval = 0
    ) {
        errorMessage = nil
        if let tracks, !tracks.isEmpty {
            originalQueue = tracks
            queue = isShuffleEnabled ? makeShuffledQueue(keepingFirst: track, from: tracks) : tracks
            currentIndex = queue.firstIndex(where: { $0.id == track.id }) ?? 0
        } else if let idx = queue.firstIndex(where: { $0.id == track.id }) {
            currentIndex = idx
        } else {
            originalQueue = [track]
            queue = [track]
            currentIndex = 0
        }

        startCurrentTrack(startPosition: startPosition, autoPlay: true)
    }

    /// Restores a previously saved track & timestamp after cold launch without auto-starting audio.
    public func restorePausedTrack(_ track: MusicTrack, inQueue tracks: [MusicTrack], position: TimeInterval) {
        originalQueue = tracks.isEmpty ? [track] : tracks
        queue = originalQueue
        currentIndex = queue.firstIndex(where: { $0.id == track.id }) ?? 0
        currentTrack = track
        currentTime = max(0, position)
        duration = track.durationSeconds
        isPlaying = false
    }

    public func addToQueue(_ track: MusicTrack, playNext: Bool = false) {
        guard !queue.contains(where: { $0.id == track.id }) else { return }
        if queue.isEmpty {
            play(track: track, inQueue: [track])
            return
        }
        if playNext {
            let insertAt = min(currentIndex + 1, queue.count)
            queue.insert(track, at: insertAt)
            originalQueue.insert(track, at: min(insertAt, originalQueue.count))
        } else {
            queue.append(track)
            originalQueue.append(track)
        }
        prebufferNextGaplessItem()
    }

    public func removeFromQueue(at offsets: IndexSet) {
        let removingCurrent = offsets.contains(currentIndex)
        for index in offsets.sorted(by: >) where queue.indices.contains(index) {
            let removed = queue.remove(at: index)
            originalQueue.removeAll { $0.id == removed.id }
            if index < currentIndex {
                currentIndex = max(0, currentIndex - 1)
            }
        }
        if queue.isEmpty {
            teardownImmediately()
        } else if removingCurrent {
            currentIndex = min(currentIndex, queue.count - 1)
            startCurrentTrack(startPosition: 0, autoPlay: isPlaying)
        } else {
            prebufferNextGaplessItem()
        }
    }

    public func moveQueueItems(from source: IndexSet, to destination: Int) {
        let activeID = currentTrack?.id
        queue.move(fromOffsets: source, toOffset: destination)
        if let activeID, let newIndex = queue.firstIndex(where: { $0.id == activeID }) {
            currentIndex = newIndex
        }
        prebufferNextGaplessItem()
    }

    public func jumpToQueueIndex(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        startCurrentTrack(startPosition: 0, autoPlay: true)
    }

    public func togglePlayPause() {
        guard let queuePlayer else {
            if let track = currentTrack {
                play(track: track, inQueue: queue.isEmpty ? [track] : queue, startPosition: currentTime)
            }
            return
        }
        if isPlaying {
            queuePlayer.pause()
            isPlaying = false
            persistCurrentPosition()
        } else {
            configureBackgroundAudioSession()
            configureRemoteCommands()
            queuePlayer.play()
            isPlaying = true
        }
        updateNowPlayingInfo()
    }

    public func playCurrent() {
        guard let queuePlayer else {
            if let track = currentTrack {
                play(track: track, inQueue: queue.isEmpty ? [track] : queue, startPosition: currentTime)
            }
            return
        }
        configureBackgroundAudioSession()
        configureRemoteCommands()
        queuePlayer.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    public func pauseCurrent() {
        queuePlayer?.pause()
        isPlaying = false
        persistCurrentPosition()
        updateNowPlayingInfo()
    }

    public func nextTrack() {
        guard !queue.isEmpty else { return }
        persistCurrentPosition()
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            startCurrentTrack(startPosition: 0, autoPlay: true)
        } else if repeatMode == .all {
            currentIndex = 0
            startCurrentTrack(startPosition: 0, autoPlay: true)
        } else {
            pauseCurrent()
            seek(to: 0)
        }
    }

    public func previousTrack() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        persistCurrentPosition()
        if currentIndex > 0 {
            currentIndex -= 1
            startCurrentTrack(startPosition: 0, autoPlay: true)
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
            startCurrentTrack(startPosition: 0, autoPlay: true)
        } else {
            seek(to: 0)
        }
    }

    public func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(seconds, max(duration, seconds)))
        currentTime = clamped
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        queuePlayer?.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.updateNowPlayingInfo()
                self?.persistCurrentPosition()
            }
        }
    }

    public func toggleShuffle() {
        isShuffleEnabled.toggle()
        guard let current = currentTrack, !originalQueue.isEmpty else { return }
        if isShuffleEnabled {
            queue = makeShuffledQueue(keepingFirst: current, from: originalQueue)
            currentIndex = 0
        } else {
            queue = originalQueue
            currentIndex = queue.firstIndex(where: { $0.id == current.id }) ?? 0
        }
        prebufferNextGaplessItem()
    }

    public func cycleRepeatMode() {
        repeatMode = repeatMode.next
        prebufferNextGaplessItem()
    }

    /// Updates Music Mode audio quality preference and applies immediately to active & buffered items.
    public func setAudioQuality(_ quality: AudioQualityPreference) {
        settings.audioQualityPreference = quality
        if let items = queuePlayer?.items() {
            for item in items {
                item.preferredPeakBitRate = quality.preferredPeakBitRateBps
                item.preferredForwardBufferDuration = quality.forwardBufferDuration
            }
        }
    }

    /// Immediately terminates music playback, clears Now Playing / Remote Controls, and releases the session.
    /// Prevents duplicate playback instances when switching back to Video Mode.
    public func teardownImmediately() {
        persistCurrentPosition()
        artworkTask?.cancel()
        artworkTask = nil

        if let token = timeObserverToken, let existing = queuePlayer {
            existing.removeTimeObserver(token)
        }
        timeObserverToken = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        if let stallObserver {
            NotificationCenter.default.removeObserver(stallObserver)
        }
        stallObserver = nil

        queuePlayer?.pause()
        queuePlayer?.removeAllItems()
        queuePlayer = nil

        isPlaying = false
        isBuffering = false
        isFullPlayerPresented = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        teardownRemoteCommands()
    }

    // MARK: - Internal Audio Engine

    private func startCurrentTrack(startPosition: TimeInterval, autoPlay: Bool) {
        guard queue.indices.contains(currentIndex) else { return }
        let track = queue[currentIndex]

        // Tear down any previous AVQueuePlayer cleanly so zero duplicate audio instances exist
        if let token = timeObserverToken, let existing = queuePlayer {
            existing.removeTimeObserver(token)
        }
        timeObserverToken = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        if let stallObserver {
            NotificationCenter.default.removeObserver(stallObserver)
        }
        stallObserver = nil
        queuePlayer?.pause()
        queuePlayer?.removeAllItems()
        queuePlayer = nil

        currentTrack = track
        currentTime = max(0, startPosition)
        duration = track.durationSeconds
        isBuffering = autoPlay
        errorMessage = nil
        cachedArtworkImage = nil

        configureBackgroundAudioSession()
        configureRemoteCommands()

        let primaryItem = makeAudioOnlyPlayerItem(for: track)
        let player = AVQueuePlayer(playerItem: primaryItem)
        player.automaticallyWaitsToMinimizeStalling = true
        player.actionAtItemEnd = .advance
        queuePlayer = player

        attachObservers(to: player, item: primaryItem)
        prebufferNextGaplessItem()

        if startPosition > 1 && startPosition < track.durationSeconds - 2 {
            let cm = CMTime(seconds: startPosition, preferredTimescale: 600)
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        if autoPlay {
            player.play()
            isPlaying = true
        }
        persistCurrentPosition()
        updateNowPlayingInfo()
        fetchNowPlayingArtwork(for: track)
    }

    private func prebufferNextGaplessItem() {
        guard let queuePlayer else { return }
        let items = queuePlayer.items()
        for extra in items.dropFirst() {
            queuePlayer.remove(extra)
        }

        let nextTrack: MusicTrack?
        if repeatMode == .one {
            nextTrack = currentTrack
        } else if currentIndex + 1 < queue.count {
            nextTrack = queue[currentIndex + 1]
        } else if repeatMode == .all, let first = queue.first {
            nextTrack = first
        } else {
            nextTrack = nil
        }

        if let nextTrack {
            let nextItem = makeAudioOnlyPlayerItem(for: nextTrack)
            if queuePlayer.canInsert(nextItem, after: queuePlayer.currentItem) {
                queuePlayer.insert(nextItem, after: queuePlayer.currentItem)
            }
        }
    }

    private func makeAudioOnlyPlayerItem(for track: MusicTrack) -> AVPlayerItem {
        let asset = AVURLAsset(url: track.audioStreamURL)
        let item = AVPlayerItem(asset: asset)
        let quality = settings.audioQualityPreference
        item.preferredForwardBufferDuration = quality.forwardBufferDuration
        item.preferredPeakBitRate = quality.preferredPeakBitRateBps
        return item
    }

    /// Configures AVAudioSession strictly for uninterrupted background & lock-screen audio playback.
    private func configureBackgroundAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            // Handled gracefully on restricted audio routes
        }
    }

    private func attachObservers(to player: AVQueuePlayer, item: AVPlayerItem) {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observed, _ in
            let status = observed.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch status {
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .playing:
                    self.isBuffering = false
                    self.isPlaying = true
                    self.updateNowPlayingInfo()
                case .paused:
                    self.isBuffering = false
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
                @unknown default:
                    break
                }
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let secs = time.seconds
            Task { @MainActor [weak self] in
                guard let self, secs.isFinite else { return }
                self.currentTime = secs
                if let itemDur = self.queuePlayer?.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
                    self.duration = itemDur
                }
                if abs(secs - self.lastSavedTick) >= 5 {
                    self.lastSavedTick = secs
                    self.persistCurrentPosition()
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTrackCompleted()
            }
        }

        stallObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isBuffering = true
                if self.isPlaying {
                    self.queuePlayer?.play()
                }
            }
        }
    }

    private func handleTrackCompleted() {
        if repeatMode == .one {
            startCurrentTrack(startPosition: 0, autoPlay: true)
            return
        }
        guard settings.autoPlayNextInMusic else {
            isPlaying = false
            updateNowPlayingInfo()
            return
        }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            syncStateAfterGaplessAdvance()
        } else if repeatMode == .all, !queue.isEmpty {
            currentIndex = 0
            syncStateAfterGaplessAdvance()
        } else {
            isPlaying = false
            updateNowPlayingInfo()
        }
    }

    private func syncStateAfterGaplessAdvance() {
        guard queue.indices.contains(currentIndex) else { return }
        let track = queue[currentIndex]
        currentTrack = track
        currentTime = 0
        duration = track.durationSeconds
        cachedArtworkImage = nil
        persistCurrentPosition()
        prebufferNextGaplessItem()
        updateNowPlayingInfo()
        fetchNowPlayingArtwork(for: track)
    }

    // MARK: - Lock Screen & Control Center Integration

    private func configureRemoteCommands() {
        guard remoteCommandTokens.isEmpty else { return }
        UIApplication.shared.beginReceivingRemoteControlEvents()
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        let playToken = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playCurrent() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        let pauseToken = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pauseCurrent() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        let toggleToken = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        let nextToken = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        let prevToken = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        let seekToken = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }

        remoteCommandTokens = [
            (center.playCommand, playToken),
            (center.pauseCommand, pauseToken),
            (center.togglePlayPauseCommand, toggleToken),
            (center.nextTrackCommand, nextToken),
            (center.previousTrackCommand, prevToken),
            (center.changePlaybackPositionCommand, seekToken)
        ]
    }

    private func teardownRemoteCommands() {
        for (command, token) in remoteCommandTokens {
            command.removeTarget(token)
        }
        remoteCommandTokens.removeAll()
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artistName,
            MPMediaItemPropertyAlbumTitle: track.albumTitle,
            MPMediaItemPropertyPlaybackDuration: max(duration, track.durationSeconds),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let image = cachedArtworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func fetchNowPlayingArtwork(for track: MusicTrack) {
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            guard let image = await ImageCacheManager.shared.image(for: track.artworkURL),
                  !Task.isCancelled else { return }
            self?.cachedArtworkImage = image
            self?.updateNowPlayingInfo()
        }
    }

    // MARK: - Background Persistence, Interruption & Route Change Resilience

    private func observeAudioSessionAndLifecycleNotifications() {
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.currentTrack != nil else { return }
                self.persistCurrentPosition()
                self.updateNowPlayingInfo()
            }
        }

        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.currentTrack != nil else { return }
                self.updateNowPlayingInfo()
            }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeRaw = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            let optionsRaw = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            Task { @MainActor [weak self] in
                guard let self, self.currentTrack != nil else { return }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = self.isPlaying
                    self.pauseCurrent()
                case .ended:
                    if options.contains(.shouldResume), self.wasPlayingBeforeInterruption {
                        self.playCurrent()
                    }
                    self.wasPlayingBeforeInterruption = false
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonRaw = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
            if reason == .oldDeviceUnavailable {
                Task { @MainActor [weak self] in
                    guard let self, self.currentTrack != nil else { return }
                    self.pauseCurrent()
                }
            }
        }
    }

    private func makeShuffledQueue(keepingFirst track: MusicTrack, from source: [MusicTrack]) -> [MusicTrack] {
        var rest = source.filter { $0.id != track.id }
        rest.shuffle()
        return [track] + rest
    }

    private func persistCurrentPosition() {
        guard let track = currentTrack else { return }
        onTrackPositionChanged?(track, currentTime)
    }
}
