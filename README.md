# Songdrop

Add your own song once and play it in Spotify on your Mac, Windows PC, iPhone and iPad.

**[Download Songdrop and get the steps for your devices](https://oscjoh104.github.io/songdrop/)**

## How it works

1. You add a song on any device: drop it on the Mac app, or save it in the shared `Songdrop/Add songs here` folder.
2. The Mac app checks the title, artist, album and cover. Songs without a title or artist wait until you fill them in.
3. The app makes one finished file and copies it to `Songdrop/Songs`. Every device gets exactly the same file, because Spotify matches local songs in playlists by artist, album, title and length.
4. Spotify on the Mac and PC reads the songs from a folder. On iPhone and iPad, a shortcut copies new songs into Spotify's own folder whenever you open Spotify.

You choose between **iCloud Drive**, **OneDrive** and **Google Drive** in the app. iPhone and iPad always get songs through iCloud Drive, so with the other two the app keeps a second copy there.

The Mac has to be on for songs added on other devices to be checked and sent out.

## Set up

The [website](https://oscjoh104.github.io/songdrop/) shows only the steps for the devices you pick, including setups without a Mac. These are the steps with a Mac.

**Mac** (macOS 15 or later, Apple silicon or Intel)

1. Download [Songdrop.zip](https://github.com/oscjoh104/songdrop/releases/latest/download/Songdrop.zip), open it and move Songdrop to your Applications folder.
2. Open Songdrop. macOS stops it the first time, because the app isn't registered with Apple. Open System Settings, then Privacy & Security, scroll down to Security and choose Open Anyway.
3. Choose iCloud Drive, OneDrive or Google Drive.
4. In Spotify, open Settings and turn on Show Local Files. Click Add a source and choose the Songdrop folder inside Music.

**Windows PC**

1. Install the sync app you chose and sign in with the same account as on the Mac.
2. In File Explorer, right-click the Songdrop folder and choose Always keep on this device. In Google Drive, choose Offline access, then Available offline.
3. In Spotify, open Settings and turn on Show Local Files. Click Add a source and choose Songdrop, then Songs.

**iPhone and iPad**

1. In Spotify, open Settings and privacy, then Apps and devices, and turn on Local audio files.
2. In the Files app, open iCloud Drive, then Songdrop. Tap Songdrop iPhone or Songdrop iPad to add the shortcut.
3. Choose the three folders it asks for: Spotify under On My iPhone or On My iPad, then Songdrop and Songs in iCloud Drive, then the Spotify folder again.
4. In Shortcuts, open the Songdrop shortcut, tap Edit, then Automation. Choose App, then Spotify and Is Opened. On iOS 26 or earlier, use the Automation tab and choose Run Immediately.

## Good to know

- MP3 and AAC audio is kept as it is. WAV, AIFF, FLAC and Apple Lossless are converted to 256 kbps AAC. OGG files aren't supported.
- Finished files keep only title, artist, album and cover. Songs that arrive through the shared folder have their original kept in `~/Library/Application Support/Songdrop/Originals`.
- When you change a song's title, artist or album, add it to your playlists again.
- Removing a song from Songdrop doesn't delete the copy in Spotify's folder on iPhone and iPad.
- Songdrop doesn't download music. Use it with audio files you have the right to use.

## Build it yourself

You need macOS 15 or later and Apple's Command Line Tools. Xcode isn't required.

```sh
zsh scripts/build-app.sh
zsh scripts/test.sh
```

The app ends up in `dist/Songdrop.app`, with a zip next to it. Building needs an internet connection, because Apple signs the shortcut online.

To try the app without touching your real files, start it with `SONGDROP_HOME` set to an empty folder.

| Folder | What it holds |
| --- | --- |
| `Sources/SongdropCore` | Tags, conversion, the library and syncing |
| `Sources/Songdrop` | The Mac app |
| `shortcut` | The iPhone and iPad shortcut |
| `docs` | The website |
| `Tests` | Tests for the core |

Songdrop isn't made by or connected to Spotify.
