import AVFoundation
import LatitudeKit
import Observation
import os
import Synchronization
import UIKit

/// Filming: video mode on and off, a clip from the button's first press to its second, and its way into Photos. A clip's file stays in the
/// app's own folder until Photos has it, so one that could not be added, or that a crash cut short, is tried again.
@MainActor @Observable final class ClipModel {
    nonisolated static let filming = "Stop filming first."
    nonisolated static let folder = URL.applicationSupportDirectory.appendingPathComponent("Clips", isDirectory: true)

    private(set) var isOn = false
    private(set) var rate = Preferences.videoRate
    private(set) var isRolling = false
    /// Whole seconds of the clip so far.
    private(set) var seconds = 0
    /// Minutes the phone still has room for; nil until known.
    private(set) var minutesLeft: Int?
    private(set) var hasSound = true
    /// A clip is being closed or handed to Photos.
    private(set) var isSaving = false
    /// Clips that have reached Photos since launch.
    private(set) var delivered = 0

    /// The word and the sentence for what became of a clip, and why something was refused.
    @ObservationIgnored var say: (String, String) -> Void = { _, _ in }
    @ObservationIgnored var refuse: (String) -> Void = { _ in }

    @ObservationIgnored private let camera: FilmCamera
    @ObservationIgnored private let renderer: ViewfinderRenderer
    @ObservationIgnored private let library: PhotoLibrary
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let freeSpace: @Sendable () -> Int64
    @ObservationIgnored private var recorder: FilmRecorder?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var sending = false
    @ObservationIgnored private var open: Set<String> = []       // files still being written or closed: not to be touched

    /// What the sound's own queue reads and writes.
    private final class Ears: Sendable { let state = Mutex((recorder: FilmRecorder?.none, levels: [Float]())) }
    @ObservationIgnored private let ears = Ears()
    /// Each channel in dB, 0 the loudest; empty without sound.
    var levels: [Float] { ears.state.withLock { $0.levels } }

    init(camera: FilmCamera, renderer: ViewfinderRenderer, library: PhotoLibrary, folder: URL = ClipModel.folder, freeSpace: @escaping @Sendable () -> Int64) {
        self.camera = camera; self.renderer = renderer; self.library = library; self.folder = folder; self.freeSpace = freeSpace
        camera.onSound = { [ears] buffer, levels in
            ears.state.withLock { $0.levels = levels; return $0.recorder }?.add(sound: buffer)
        }
    }

    // MARK: The mode

    func turn(_ on: Bool) {
        guard on != isOn, !isRolling else { return }
        isOn = on
        ears.state.withLock { $0.levels = [] }
        guard on else { return camera.film(at: nil) }
        minutesLeft = nil
        Task {
            await readSpace()
            hasSound = await camera.askForSound()
            guard isOn else { return }                  // turned off again while iOS asked
            if !hasSound { refuse("No sound: the microphone is off for Film-Prograph in Settings.") }
            camera.film(at: rate)
        }
    }
    func set(rate: Int) {
        guard rate != self.rate, !isRolling else { return }
        self.rate = rate
        Preferences.videoRate = rate
        guard isOn else { return }
        camera.film(at: rate)
        Task { await readSpace() }
    }

    // MARK: A clip

    /// `grain`: the loaded film's, which the viewfinder leaves out.
    func start(grain: Double) {
        guard isOn, !isRolling else { return }
        // The frames may still be a photograph's while the camera changes over.
        guard let size = renderer.frameSize, abs(max(size.width, size.height) / min(size.width, size.height) - 16.0 / 9) < 0.02 else { return refuse(ScreenText.gettingReady) }
        let (turn, mirrored) = camera.levelling
        let made: FilmRecorder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            made = try FilmRecorder(to: folder.appendingPathComponent(UUID().uuidString + ".mov"), size: size, rate: rate, turn: turn, mirrored: mirrored,
                                    hasSound: hasSound, grain: grain, place: Whereabouts.shared.place?.iso6709)
        } catch {
            Self.log.error("a clip could not start: \(error, privacy: .public)")
            return refuse("The clip could not be started.")
        }
        recorder = made; open.insert(made.file.lastPathComponent)
        camera.roll(true); camera.hold(true)
        ears.state.withLock { $0.recorder = made }
        renderer.recorder = made
        isRolling = true; seconds = 0
        ControlHaptics.shared.isQuiet = true             // a click would be heard in the clip
        UIApplication.shared.isIdleTimerDisabled = true
        clock = Task { [weak self] in
            let from = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, isRolling, !Task.isCancelled else { return }
                let now = Int((ContinuousClock.now - from).components.seconds)
                if now != seconds { seconds = now; if now % 3 == 0 { Task { await self.readSpace() } } }
                if made.hasFailed { stop(why: "The clip could not go on.") }
                else if minutesLeft == 0 { stop(why: CaptureModel.storageFull) }
                else if ProcessInfo.processInfo.thermalState == .critical { stop(why: "The iPhone is too warm to film.") }
            }
        }
    }

    /// Ends the clip on the last frame drawn, and hands it to Photos. `why`: it was not the button.
    func stop(why: String? = nil) {
        guard isRolling, let made = recorder else { return }
        isRolling = false; recorder = nil; isSaving = true
        clock?.cancel()
        renderer.recorder = nil
        ears.state.withLock { $0.recorder = nil }
        camera.hold(false); camera.roll(false)
        ControlHaptics.shared.isQuiet = false
        UIApplication.shared.isIdleTimerDisabled = false
        if let why { refuse(why) }
        // Time to close the file when the app goes to the background.
        let time = UIApplication.shared.beginBackgroundTask(withName: "clip")
        Task {
            do {
                let clip = try await made.finish()
                Self.log.notice("clip: \(clip.seconds, privacy: .public) s, \(clip.lost, privacy: .public) frames lost")
                lost = clip.lost
            } catch { Self.log.error("a clip did not end well: \(error, privacy: .public)") }     // what is in its file is still looked at below
            open.remove(made.file.lastPathComponent)
            await send()
            isSaving = !open.isEmpty
            UIApplication.shared.endBackgroundTask(time)
        }
    }
    /// Frames missing from the last clip.
    @ObservationIgnored private(set) var lost = 0

    // MARK: To Photos

    /// Every clip still in the folder, oldest first, but one being filmed or closed.
    func send() async {
        guard !sending else { return }
        sending = true
        defer { sending = false }
        var tried: Set<URL> = []
        while let file = waiting().first(where: { !tried.contains($0) }) {
            tried.insert(file)
            // A crash in a clip's first seconds leaves a file with nothing in it to play.
            if let plays = try? await AVURLAsset(url: file).load(.isPlayable), !plays {
                try? FileManager.default.removeItem(at: file)
                say("Not saved", "The clip was too short to keep.")
                continue
            }
            do {
                try await library.save(video: file)
                try? FileManager.default.removeItem(at: file)
                delivered += 1
                say(lost > 0 ? "Saved, \(lost) frames lost" : "Clip saved", lost > 0 ? "Clip saved to Photos. \(lost) frames are missing." : "Clip saved to Photos.")
            } catch LibraryError.refused {
                return say("Photos access is off", "The clip is kept. It goes to Photos once you allow access in Settings.")
            } catch {
                Self.log.error("a clip was not added to Photos: \(error, privacy: .public)")
                say("Not in Photos", "The clip is kept, and is tried again when you next open Film-Prograph.")
            }
            lost = 0
        }
    }
    private func waiting() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return all.filter { $0.pathExtension == "mov" && !open.contains($0.lastPathComponent) }
            .sorted { Self.made($0) < Self.made($1) }
    }
    nonisolated static func made(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now }

    /// Off the main thread: iOS can take 0.4 s to say.
    private func readSpace() async {
        let free = await Task.detached { [freeSpace] in freeSpace() }.value
        minutesLeft = Self.minutes(free: free, size: CGSize(width: 3840, height: 2160), rate: rate)
    }
    /// Whole minutes of video that fit above what photographs need; 0 is the end of the clip.
    nonisolated static func minutes(free: Int64, size: CGSize, rate: Int) -> Int {
        let spare = Double(free - CaptureModel.leastFreeSpace)
        return spare <= 0 ? 0 : max(1, Int(spare / ((FilmRecorder.bitsPerSecond(size, rate: rate) + 192_000) / 8 * 60)))
    }
    /// "0:07", "12:40", "1:02:03".
    nonisolated static func time(_ s: Int) -> String {
        s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "clips")
}

extension Place {
    /// As a movie file writes it: "+13.08270+080.27070/".
    var iso6709: String { String(format: "%+09.5f%+010.5f/", latitude, longitude) }
}
