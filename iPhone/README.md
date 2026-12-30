# Spectra for iPhone and iPad

Plex music player, built from the Mac app's own sources (`../Sources/Spectra`)
plus the iPhone screens in `Sources/`.

## Build

```bash
cd iPhone
xcodegen generate
xcodebuild -project SpectraiOS.xcodeproj -scheme Spectra -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

- Scheme `Spectra`, product `Spectra.app`, bundle id `eu.savethemall.spectra.ios`,
  iOS 26.0 or later, team `B9JCSZ353P` (automatic signing).
- Only dependency: GRDB 7.11.0 (same pin as the Mac app).
- Tests: `-destination 'id=<simulator>' test`. `SpectraTests` covers the core
  (the files in `../Tests/SpectraTests` also run on the Mac with `swift test`);
  `SpectraUITests` drives the app against `UITests/FakePlex.swift`, a local
  stand-in for plex.tv and a Plex server. No real account is used.
- Run the UI tests on what ships: `-configuration Release ENABLE_TESTABILITY=YES
  SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG` (the test hooks are under `DEBUG`),
  and keep the simulator signature: without it the Keychain refuses the token.
- Texts: English is the key, translations in `Resources/*.xcstrings`; a test
  fails on a missing language or a different number of variables.

## What works

Plex sign-in by link (plex.tv page inside the app); several accounts; library
kept on the device (artists, albums, songs, genres, recently added and played);
search (offline); gapless playback, editable queue, shuffle, repeat; mini and
full player; background audio, lock screen and Control Centre controls, AirPlay;
pause on a call or when headphones are unplugged; favourites, ratings, Spectra
and Plex playlists; offline downloads in a background session, with sizes and
removal; Last.fm and Radio ♥ (with your own API key); French, English, Dutch,
German and Spanish (chosen in the iOS settings of the app); help with search;
Auto/Light/Dark; Face ID at launch; About with contact, code and log export.

## What is missing compared with the Mac app

- Local folders and YouTube Music (the latter needs yt-dlp).
- Import from a Prism database, NAS storage and database backups.
- Track-change notifications (the lock screen shows the song).
- Search asks the local copy only, not the server.
- No CarPlay (needs an entitlement Apple grants on request).

## Notes

- Debug builds read `SPECTRA_TEST_*` environment variables (UI tests); Release
  builds contain none of it.
- A Plex server is reached through the addresses plex.tv lists for it: home,
  remote, then relay — the first one that answers.
- The log (Settings, About) holds states and error codes only: no song, account
  or server name, no address, no token.
- No side pane to hide on iPad: the sidebar is the system one, with its own button.
