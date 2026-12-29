import SwiftUI
import AppKit

@main
struct SpectraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @AppStorage(SocleApp.menuBarKey) private var menuBar = true

    var body: some Scene {
        Window("Spectra", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
                .background(MainWindowHandle())
                .onAppear { MainWindow.start(model) }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands { SpectraCommands(model: model) }

        Settings {
            SettingsView()
                .environmentObject(model)
                .tint(ThemeManager.shared.accent.color)
        }

        MenuBarExtra(isInserted: $menuBar) { MenuBarContent(model: model) } label: {
            // macOS may relaunch the app without its window: the icon starts it too.
            Image(systemName: "waveform").background(MainWindowHandle()).onAppear { MainWindow.start(model) }
        }
    }
}

/// Menu bar: a Playback menu with keyboard shortcuts, and
/// the Help menu opening the in-app help window.
struct SpectraCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(tr("New Playlist…")) { model.newLocalPlaylist() }
                .keyboardShortcut("n", modifiers: .command)
        }
        CommandGroup(after: .newItem) {
            Divider()
            Button(tr("Add Plex Account…")) { model.startLink() }
            Button(tr("Add Local Folder…")) { model.promptAddLocalFolder() }
            Button(tr("Add YouTube Music")) { model.promptAddYouTubeMusic() }
        }
        CommandGroup(after: .sidebar) {
            Button(tr("Recently Added")) { model.openAlbum = nil; model.pane = .recentlyAdded }.keyboardShortcut("1", modifiers: .command)
            Button(tr("Artists")) { model.openAlbum = nil; model.pane = .artists }.keyboardShortcut("2", modifiers: .command)
            Button(tr("Albums")) { model.openAlbum = nil; model.pane = .albums }.keyboardShortcut("3", modifiers: .command)
            Button(tr("Songs")) { model.openAlbum = nil; model.pane = .songs }.keyboardShortcut("4", modifiers: .command)
            Button(tr("Genres")) { model.openAlbum = nil; model.pane = .genres }.keyboardShortcut("5", modifiers: .command)
            Divider()
            Button(tr("Refresh Library")) { model.refreshCatalog(force: true) }.keyboardShortcut("r", modifiers: .command)
            Divider()
        }
        CommandMenu(tr("Playback")) {
            Button(tr("Play / Pause")) { AudioPlayer.shared.togglePlayPause() }
                .keyboardShortcut("p", modifiers: .command)
            Button(tr("Next")) { AudioPlayer.shared.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button(tr("Previous")) { AudioPlayer.shared.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Divider()
            Button(tr("Shuffle")) { AudioPlayer.shared.shuffle.toggle() }
            Button(tr("Repeat")) { AudioPlayer.shared.cycleRepeat() }
            Divider()
            Button(tr("Increase Volume")) { AudioPlayer.shared.volume = min(1, AudioPlayer.shared.volume + 0.1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button(tr("Decrease Volume")) { AudioPlayer.shared.volume = max(0, AudioPlayer.shared.volume - 0.1) }
                .keyboardShortcut(.downArrow, modifiers: .command)
            Divider()
            Button(tr("Mini Player")) { MiniPlayer.shared.toggle() }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            Button(tr("Full Screen Player")) { NotificationCenter.default.post(name: .spectraFullScreenPlayer, object: nil) }
                .keyboardShortcut("f", modifiers: [.command, .control])
            Divider()
            Button(tr("Love Current Song")) { model.toggleLikeCurrent() }
                .keyboardShortcut("l", modifiers: .command)
        }
        CommandGroup(replacing: .help) {
            Button(tr("Aide \(SocleApp.name)")) { HelpWindow.shared.show() }
                .keyboardShortcut("?", modifiers: .command)
        }
    }
}
