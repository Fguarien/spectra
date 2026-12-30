import Foundation

/// What the shared screens need to know about Spectra on the iPhone.
enum SocleApp {
    static let name = "Spectra"
    static let repository = URL(string: "https://github.com/Fguarien/spectra")!
    static var tagline: LocalizedStringResource { "Your Plex music, on the go and offline." }

    static let help: [HelpTopic] = [
        HelpTopic(title: "Library", symbol: "music.note.house", entries: [
            ("Your music, on this device", "The library is copied to this device and updated in the background: it stays browsable without a connection. Pull down to update it now."),
            ("Search", "The magnifying glass tab searches the copy on this device: it answers at once, even offline."),
        ]),
        HelpTopic(title: "Playing", symbol: "play.circle", entries: [
            ("Player and queue", "Tap a song to play it. Swipe right to play it next. The bar above the tabs opens the full player; its list button shows what comes next, which you can reorder or trim."),
        ]),
        HelpTopic(title: "Offline", symbol: "arrow.down.circle", entries: [
            ("Downloads", "Download albums, playlists or single songs. Transfers go on when the app is in the background. Songs in a format iPhone cannot read are downloaded as MP3."),
        ]),
        HelpTopic(title: "Favourites and Radio ♥", symbol: "heart", entries: [
            ("Radio", "A favourite song builds a radio from similar tracks when a Last.fm API key is set."),
        ]),
        HelpTopic(title: "Settings", symbol: "gearshape", entries: [
            ("Appearance", "Theme light, dark or like the system, and the accent colour."),
            ("Language", "French, English, Dutch, German or Spanish: iOS keeps the choice in its Settings, under Spectra."),
            ("Face ID and cellular data", "Ask for Face ID when Spectra opens, and allow or refuse downloads over cellular data."),
            ("Last.fm and Radio ♥", "Under Listening: scrobbling, the length of radios and an optional model to pick them."),
            ("Not on iPhone", "Local folders and YouTube Music exist only in the Mac app."),
        ]),
        HelpTopic(title: "Privacy", symbol: "hand.raised", entries: [
            ("On this device", "Plex and Last.fm tokens are in the Keychain. The copy of your library, your playlists, history and downloads stay on this device."),
            ("What goes out", "Requests to plex.tv and your Plex server, your plays to Last.fm when scrobbling is on, and song titles to the model if you set one."),
        ]),
        HelpTopic(title: "If Something Goes Wrong", symbol: "lifepreserver", entries: [
            ("The server does not answer", "The library stays browsable from its copy. Touch Try again under Settings. Spectra tries the addresses plex.tv lists for your server: home, remote, then relay."),
            ("Log", "Settings, About, Export Log. It holds no song, account or server name, no address and no token."),
            ("Write to us", "Settings, About: contact address and link to the code. Attach the log."),
        ]),
    ]
}
