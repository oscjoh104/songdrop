# Songdrop

Add your own song once and play it in Spotify on your Mac, Windows PC, iPhone and iPad.

**[Download Songdrop and get the steps for your devices](https://oscjoh104.github.io/songdrop/)**

## How it works

1. You add a song on any device: drop it on the Mac app, or save it in the shared `Songdrop/Add songs here` folder.
2. The Mac app checks the title, artist, album and cover. Songs without a title or artist wait until you fill them in.
3. The app makes one finished file and copies it to `Songdrop/Songs`. Every device gets exactly the same file, because Spotify matches local songs in playlists by artist, album, title and length.
4. Spotify on the Mac and PC reads the songs from a folder. On iPhone and iPad, a shortcut copies new and edited songs into Spotify's own folder whenever you open Spotify.

You choose between **iCloud Drive**, **OneDrive** and **Google Drive** in the app. iPhone and iPad always get songs through iCloud Drive, so with the other two the app keeps a second copy there.

The Mac has to be on for songs added on other devices to be checked and sent out.

## Edit songs

**In the browser, on any device:** [Fix your songs](https://oscjoh104.github.io/songdrop/fix.html) opens MP3 and M4A files, or all of Spotify's folder on an iPhone or iPad, so you can see what's in there. You can change the title, artist, album and cover, even out the volume of MP3s, and undo and redo. The songs are changed on your device and never uploaded.

**On the Mac:** click the pencil next to a song, or double-click it. Undo and Redo are in the Edit menu, and Original details brings back what the song had before its first edit, even after a restart.

**From the phone back to the Mac:** save an edited song in `Songdrop/Add songs here` with the same file name. The app sees that it's an edit of a song it has, and updates it on every device.

## Set up

The [website](https://oscjoh104.github.io/songdrop/) shows only the steps for the devices you pick, including setups without a Mac. These are the steps with a Mac.

**Mac** (macOS 15 or later, Apple silicon or Intel)

1. Download [Songdrop.zip](https://github.com/oscjoh104/songdrop/releases/latest/download/Songdrop.zip), open it and move Songdrop to your Applications folder.
2. Open Songdrop. macOS stops it the first time, because the app isn't registered with Apple. Open System Settings, then Privacy & Security, scroll down to Security and choose Open Anyway.
3. Choose iCloud Drive, OneDrive or Google Drive.
4. Click Add to Spotify. Songdrop copies the path of its folder, opens Spotify and shows the steps on top: open Settings, turn on Show Local Files, click Add a source and paste the path with Shift ⌘ G and ⌘ V.

**Windows PC**

1. Install the sync app you chose and sign in with the same account as on the Mac.
2. In File Explorer, open the Songdrop folder. Right-click Songs and choose Always keep on this device. In Google Drive, choose Offline access, then Available offline.
3. Open Songs. Right-click the address bar at the top and choose Copy address.
4. In Spotify, open Settings and turn on Show Local Files. Click Add a source, paste into the Folder box and click Select Folder.

**iPhone and iPad**

1. In Songdrop on the Mac, open Setup and point the iPhone or iPad camera at the code. The steps open there.
2. In Spotify, open Settings and privacy, then Apps and devices, and turn on Local audio files.
3. Download the shortcut, open it and tap Add Shortcut. It's also in the Songdrop folder in iCloud Drive.
4. Choose the two folders it asks for: Spotify under On My iPhone or On My iPad, then Songdrop and Songs in iCloud Drive.
5. In Shortcuts, open the Songdrop shortcut, tap Edit, then Automation. Choose App, then Spotify and Is Opened. On iOS 26 or earlier, use the Automation tab and choose Run Immediately.

## Good to know

- New songs are brought to about the same loudness as Spotify's own (−14 LUFS). Quiet songs are only turned up as far as they can go without distorting. You can turn this off for one song or for all new ones.
- MP3s are never converted. Their volume is changed in steps of 1.5 decibels that can be undone exactly. Other files are converted to 256 kbps AAC, except AAC files that don't need a volume change. The app keeps a copy of those at their own volume. OGG files aren't supported.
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
| `docs` | The website. `songfile.js` reads and writes songs in the browser |
| `Tests` | Tests for the core, and for the browser giving the same files as the Mac app |

Songdrop isn't made by or connected to Spotify.
