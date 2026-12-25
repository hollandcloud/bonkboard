import AVFoundation
import SwiftUI

/// Record a new sound with the microphone, name it, and add it as a button.
struct RecordView: View {
    @EnvironmentObject private var store: SoundStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    /// The folder the new button is filed in.
    var folderID: UUID?
    /// Called with the new button once it is saved.
    var onSaved: (Sound) -> Void = { _ in }

    @StateObject private var recorder = Recorder()
    @State private var name = ""
    @State private var preview: AVAudioPlayer?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Spacer(minLength: 0)
                Text(String(format: "%.1fs", recorder.elapsed))
                    .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(recorder.phase == .recording ? .red : .primary)
                meter
                ArcadeButton(color: Color(hex: recorder.phase == .recorded ? "#2ECC40" : "#FF2D2D"), lit: recorder.phase == .recording) {
                    switch recorder.phase {
                    case .recording: recorder.stop()
                    case .recorded: play()
                    default: Task { await recorder.start() }
                    }
                }
                .frame(width: 170, height: 170)
                .accessibilityLabel(buttonLabel)
                Text(hint).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if recorder.phase == .denied {
                    Button("Open Settings") {
                        #if os(iOS)
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        #endif
                    }
                }
                if recorder.phase == .recorded {
                    TextField("Name", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                    Button("Record Again", role: .destructive) { preview?.stop(); recorder.discard() }
                }
                if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
                Spacer(minLength: 0)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .navigationTitle("Record a Sound")
            .inlineTitle()
            .keepsNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { preview?.stop(); recorder.discard(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(recorder.phase != .recorded)
                }
            }
            .interactiveDismissDisabled(recorder.phase == .recording || recorder.phase == .recorded)
        }
        .preferredColorScheme(.dark)
    }

    private var meter: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.gray.opacity(0.25))
                Capsule().fill(Color.red).frame(width: max(6, geo.size.width * recorder.level))
                    .opacity(recorder.phase == .recording ? 1 : 0)
                    .animation(.linear(duration: 0.05), value: recorder.level)
            }
        }
        .frame(width: 220, height: 8)
    }

    private var buttonLabel: String {
        switch recorder.phase {
        case .recording: return "Stop"
        case .recorded: return "Play"
        default: return "Record"
        }
    }

    private var hint: String {
        switch recorder.phase {
        case .idle: return "Tap the button to start. Up to \(Int(Recorder.maxLength)) seconds."
        case .recording: return "Recording. Tap to stop."
        case .recorded: return "Tap to listen. You can trim it after saving."
        case .denied: return "Bonk Board isn’t allowed to use the microphone. Turn it on in Settings."
        case .failed: return "That didn’t record. Tap to try again."
        }
    }

    private func play() {
        guard let url = recorder.fileURL else { return }
        preview?.stop()
        preview = try? AVAudioPlayer(contentsOf: url)
        preview?.play()
    }

    private func save() {
        guard let url = recorder.fileURL else { return }
        preview?.stop()
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let sound = try store.importFile(at: url, name: clean.isEmpty ? "Recording" : clean, folderID: folderID)
            recorder.discard()
            onSaved(sound)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
