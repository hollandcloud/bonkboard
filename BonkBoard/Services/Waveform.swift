import AVFoundation
import Foundation

enum Waveform {
    /// Peak level (0...1) for each of `bins` equal slices of the file.
    static func peaks(of url: URL, bins: Int = 160) async -> [Float] {
        await Task.detached(priority: .userInitiated) { () -> [Float] in
            guard let file = try? AVAudioFile(forReading: url), file.length > 0, bins > 0 else { return [] }
            let format = file.processingFormat
            let framesPerBin = max(1, Int(file.length) / bins)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(framesPerBin)) else { return [] }
            var out: [Float] = []
            out.reserveCapacity(bins)
            while out.count < bins {
                buffer.frameLength = 0
                do { try file.read(into: buffer, frameCount: AVAudioFrameCount(framesPerBin)) } catch { break }
                let n = Int(buffer.frameLength)
                guard n > 0, let channels = buffer.floatChannelData else { break }
                var peak: Float = 0
                for c in 0..<Int(format.channelCount) {
                    let samples = channels[c]
                    var i = 0
                    while i < n { peak = max(peak, abs(samples[i])); i += 4 }
                }
                out.append(min(1, peak))
            }
            let top = out.max() ?? 0
            return top > 0 ? out.map { $0 / top } : out
        }.value
    }
}
