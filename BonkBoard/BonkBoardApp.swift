import SwiftUI

@main
struct BonkBoardApp: App {
    @StateObject private var store = SoundStore()
    @StateObject private var player = AudioPlayerService()
    @StateObject private var backups = BackupManager()

    var body: some Scene {
        WindowGroup {
            BoardView()
                .environmentObject(store)
                .environmentObject(player)
                .environmentObject(backups)
        }
    }
}
