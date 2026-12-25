import AVFoundation
import Foundation

/// Records one clip from the microphone to a temporary m4a file.
@MainActor
final class Recorder: ObservableObject {
    enum Phase { case idle, recording, recorded, denied, failed }
    static let maxLength: Double = 60

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var elapsed: Double = 0
    /// 0...1, for the level meter.
    @Published private(set) var level: Double = 0
    private(set) var fileURL: URL?

    private var recorder: AVAudioRecorder?
    private var ticker: Task<Void, Never>?

    func start() async {
        guard await AVAudioApplication.requestRecordPermission() else { phase = .denied; return }
        discard()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("recording-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            let made = try AVAudioRecorder(url: url, settings: settings)
            made.isMeteringEnabled = true
            guard made.record(forDuration: Self.maxLength) else { phase = .failed; return }
            recorder = made
            fileURL = url
            elapsed = 0
            phase = .recording
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    guard let self, let r = self.recorder else { return }
                    if !r.isRecording { self.finish(); return }   // hit the time limit
                    r.updateMeters()
                    self.elapsed = r.currentTime
                    self.level = max(0, min(1, (Double(r.averagePower(forChannel: 0)) + 50) / 50))
                }
            }
        } catch {
            phase = .failed
        }
    }

    func stop() {
        guard phase == .recording else { return }
        recorder?.stop()
        finish()
    }

    private func finish() {
        ticker?.cancel()
        ticker = nil
        recorder = nil
        level = 0
        AudioPlayerService.usePlaybackSession()
        phase = fileURL.flatMap { SoundStore.duration(of: $0) }.map { $0 > 0.05 } == true ? .recorded : .failed
    }

    /// Throws the clip away and goes back to the start.
    func discard() {
        ticker?.cancel()
        ticker = nil
        recorder?.stop()
        recorder = nil
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        fileURL = nil
        elapsed = 0
        level = 0
        AudioPlayerService.usePlaybackSession()
        if phase != .denied { phase = .idle }
    }
}
