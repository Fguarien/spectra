import SwiftUI

/// What the shared file Socle.swift needs to know about Spectra. Its texts have a French key, like
/// in the other Mac apps; the rest of Spectra keeps English keys, shared with the iPhone app.
enum SocleApp {
    static let name = "Spectra"
    static let repository = URL(string: "https://github.com/Fguarien/spectra")!
    static let menuBarKey = "menuBarEnabled"
    static let dockKey = "dockIconEnabled"
    static var tagline: String { tr("Un lecteur de musique natif pour Plex, vos dossiers et YouTube Music.") }

    static let help = [
        HelpTopic(title: "Sources", symbol: "server.rack", entries: [
            ("Plex", "Fichier, Ajouter un compte Plex… puis approuvez le code sur plex.tv."),
            ("Dossier local", "Fichier, Ajouter un dossier local… : un dossier de musique du Mac ou d'un NAS."),
            ("YouTube Music", "Fichier, Ajouter YouTube Music. Avec le fichier browser.json de ytmusicapi : votre bibliothèque. Sans lui : recherche et lecture seulement."),
        ]),
        HelpTopic(title: "Bibliothèque", symbol: "music.note.house", entries: [
            ("Toutes les sources", "Un album, un exemplaire par morceau : le dossier local d'abord, puis Plex, puis YouTube Music. Le petit signe sur la pochette dit d'où il vient."),
            ("Une seule source", "Chaque source a sa ligne sous Bibliothèque. Clic droit pour la renommer ou l'actualiser."),
            ("Mise à jour", "Le catalogue est relu toutes les heures, ou tout de suite avec ⌘R."),
            ("Grille, liste, colonnes", "Albums et artistes en grille ou en liste. Clic droit sur l'en-tête des morceaux pour choisir les colonnes."),
        ]),
        HelpTopic(title: "Recherche", symbol: "magnifyingglass", entries: [
            ("Chercher", "Le champ en haut de la barre latérale. Les résultats sont groupés par source ; le menu en haut n'en garde qu'une."),
            ("Revenir", "Videz le champ : la page d'avant revient."),
        ]),
        HelpTopic(title: "Listes et favoris", symbol: "heart", entries: [
            ("Nouvelle liste", "⌘N. Une liste Spectra peut mêler toutes les sources. Clic droit sur un morceau pour l'y ajouter."),
            ("Renommer une liste", "Double clic sur son titre, ou clic droit dans la barre latérale."),
            ("Favoris et Radio ♥", "⌘L ou le cœur. Un favori peut créer une liste « Radio ♥ » de titres proches trouvés sur Last.fm."),
        ]),
        HelpTopic(title: "Lecture", symbol: "play.circle", entries: [
            ("File d'attente", "⌥⌘U montre la suite : déplacer, retirer, sauter. Son onglet Historique garde les 500 derniers morceaux."),
            ("Mini-lecteur et plein écran", "⇧⌘M pour le mini-lecteur, ⌃⌘F pour le plein écran."),
            ("Barre des menus", "L'icône donne le morceau en cours, lecture, suivant, précédent et favori, fenêtre fermée ou non."),
        ]),
        HelpTopic(title: "Téléchargements", symbol: "arrow.down.circle", entries: [
            ("Télécharger", "Clic droit sur un morceau, un album ou une liste. Les fichiers vont dans le dossier choisi dans Réglages, Bibliothèque."),
            ("NAS absent", "Les téléchargements attendent et repartent quand il revient."),
        ]),
        HelpTopic(title: "Raccourcis clavier", symbol: "keyboard", entries: [
            ("Lecture au clavier", "⌘P lecture ou pause, ⌘→ et ⌘← suivant et précédent, ⌘↑ et ⌘↓ volume, ⌘L favori."),
            ("Fenêtres et pages", "⌘1 à ⌘5 pages, ⌘N nouvelle liste, ⌘R actualiser, ⌘, réglages, ⌘? cette aide."),
        ]),
        HelpTopic(title: "Réglages", symbol: "gearshape", entries: [
            ("Général", "Ouverture avec la session. Thème clair, sombre ou comme le système ; icône dans la barre des menus, dans le Dock, ou les deux."),
            ("Langue", "Français, anglais, néerlandais, allemand, espagnol, ou la langue du système. Elle change au prochain lancement."),
            ("Fermer la fenêtre", "Avec l'icône dans la barre des menus, la musique continue. Avec le Dock seul, fermer la dernière fenêtre quitte Spectra."),
            ("Last.fm", "Réglages, Radio et Last.fm : envoi des écoutes, longueur des radios, modèle facultatif pour les choisir."),
        ]),
        HelpTopic(title: "Confidentialité", symbol: "hand.raised", entries: [
            ("Sur ce Mac", "Les jetons Plex et Last.fm sont dans le Trousseau. Notes, favoris, listes et historique sont dans une base sur ce Mac, copiée dans le dossier de stockage."),
            ("Ce qui sort", "Les demandes à vos sources, vos écoutes vers Last.fm si l'envoi est activé, et des titres vers le modèle si vous en avez indiqué un."),
        ]),
        HelpTopic(title: "En cas de problème", symbol: "lifepreserver", entries: [
            ("Une source ne répond pas", "Réglages, Bibliothèque : l'erreur de chaque source y est écrite. ⌘R la relit."),
            ("YouTube Music ne joue pas", "Il faut une version récente de yt-dlp, installée par Homebrew ou dans /usr/local/bin."),
            ("Retrouver une sauvegarde", "Réglages, Bibliothèque, « Restaurer une sauvegarde… » : elle remplace notes, historique et listes."),
            ("Journal", "Réglages, À propos, « Exporter le journal… ». Il ne contient ni nom d'app, ni adresse, ni jeton."),
            ("Nous écrire", "Réglages, À propos : adresse de contact et lien vers le code. Joignez le journal."),
        ]),
    ]
}

/// Dock icon and menu bar item (socle §8). No `LSUIElement`: it would freeze the choice.
@MainActor enum Presence {
    /// Written once, at the first launch: a new user must not look like an old one at the second.
    static func settleDock(_ d: UserDefaults, known: Bool) {
        if d.object(forKey: SocleApp.dockKey) == nil { d.set(known, forKey: SocleApp.dockKey) }
    }

    static func apply() {
        let d = UserDefaults.standard
        // Up to 2.2.0 Spectra was a Dock app: whoever already uses it keeps that icon.
        let known = d.object(forKey: "spectra.accounts.v1") != nil || d.object(forKey: "sidebar.pane") != nil
        settleDock(d, known: known)
        d.register(defaults: [SocleApp.menuBarKey: true, SocleApp.dockKey: false])
        if !d.bool(forKey: SocleApp.menuBarKey) && !d.bool(forKey: SocleApp.dockKey) { d.set(true, forKey: SocleApp.menuBarKey) }
        let policy: NSApplication.ActivationPolicy = d.bool(forKey: SocleApp.dockKey) ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        let keepWindows = NSApp.windows.contains { $0.isVisible }
        NSApp.setActivationPolicy(policy)
        if policy == .regular || keepWindows { NSApp.unhide(nil); NSApp.activate(ignoringOtherApps: true) }
    }

    /// The theme had its own key and values until 2.2.0.
    static func migrateTheme() {
        let d = UserDefaults.standard
        guard let old = d.string(forKey: "theme.appearance") else { return }
        if d.object(forKey: Appearance.key) == nil { d.set(old == "auto" ? "system" : old, forKey: Appearance.key) }
        d.removeObject(forKey: "theme.appearance")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { Presence.migrateTheme(); Presence.apply(); Appearance.apply() }
        Journal.add("launch \(AboutTab.version) (\(AboutTab.build))")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // macOS does not always bring the window back at launch: a Dock app must show one.
        guard UserDefaults.standard.bool(forKey: SocleApp.dockKey) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard !NSApp.windows.contains(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }) else { return }
            // Without the menu bar icon nothing has handed over `openWindow` yet: reopen ourselves.
            if let open = MainWindow.open { open() } else { NSWorkspace.shared.open(Bundle.main.bundleURL) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey: SocleApp.menuBarKey)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true); MainWindow.open?() } }
        return true
    }
}

/// `openWindow` only exists inside a scene: the main window hands it over.
@MainActor enum MainWindow {
    static var open: (() -> Void)?
    /// The window can close and come back while the music plays: connect the sources only once.
    static var started = false

    static func start(_ model: AppModel) {
        guard !started else { return }
        started = true
        model.bootstrap()
    }
}

struct MainWindowHandle: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear { MainWindow.open = { openWindow(id: "main") } }
    }
}

struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var player = AudioPlayer.shared
    let model: AppModel

    var body: some View {
        Text(player.current?.title ?? tr("Not playing"))
        Divider()
        Button(tr("Play / Pause")) { player.togglePlayPause() }.disabled(player.current == nil)
        Button(tr("Next")) { player.next() }.disabled(player.current == nil)
        Button(tr("Previous")) { player.previous() }.disabled(player.current == nil)
        Button(tr("Love Current Song")) { model.toggleLikeCurrent() }.disabled(player.current == nil)
        Divider()
        Button(tr("Ouvrir \(SocleApp.name)")) { NSApp.activate(ignoringOtherApps: true); openWindow(id: "main") }
        Button(tr("Réglages…")) { NSApp.activate(ignoringOtherApps: true); openSettings() }
        Button(tr("Quitter \(SocleApp.name)")) { NSApp.terminate(nil) }
    }
}
