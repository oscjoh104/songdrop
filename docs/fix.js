"use strict";

const $ = (id) => document.getElementById(id);
const PROBLEMS = {
  unsupported: "isn’t an MP3 or M4A file",
  lossless: "is Apple Lossless. Add it with Songdrop on a Mac, which converts it",
  protected: "is copy-protected, so Spotify can’t play it",
  unreadable: "can’t be read. It may be damaged",
};

const songs = [];
const undone = { past: [], future: [] };
let editing = null;
let nextID = 1;

/** Everything about a song that can be changed. Changes make a new one, so older ones can come back. */
const same = (a, b) => a.title === b.title && a.artist === b.artist && a.album === b.album && a.cover === b.cover && a.volume === b.volume;
const isChanged = (song) => !same(song.now, song.saved);
const plural = (n) => (n === 1 ? "1 song" : `${n} songs`);
const isPhone = matchMedia("(pointer: coarse)").matches;

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function notify(message) {
  $("notice").textContent = message;
  $("notice").hidden = !message;
}

// Opening

async function open(list, isFolder) {
  const files = [...list].filter((f) => !f.name.startsWith(".") && (!isFolder || /\.(mp3|m4a|mp4)$/i.test(f.name)));
  if (!files.length) return notify(isFolder ? "There are no MP3 or M4A files in that folder." : "");
  if (songs.some(isChanged) && !confirm("Open other songs? Changes you haven’t saved will be lost.")) return;
  for (const song of songs) if (song.art) URL.revokeObjectURL(song.art);
  songs.length = 0;
  undone.past.length = undone.future.length = 0;
  notify("");
  const failed = [];
  $("library").hidden = false;
  $("search").value = "";
  for (const [index, file] of files.entries()) {
    $("count").textContent = files.length > 20 ? `Reading song ${index + 1} of ${files.length}` : "Reading songs";
    try {
      const source = await SongFile.read(file);
      const now = { title: source.title, artist: source.artist, album: source.album, cover: source.cover, volume: source.volume };
      songs.push({ id: nextID++, file, source, now, saved: now, original: now, isFolder, audio: new Map() });
    } catch (error) {
      failed.push(`${file.name} ${PROBLEMS[error.code] || PROBLEMS.unreadable}.`);
    }
  }
  songs.sort((a, b) => (a.now.title || a.file.name).localeCompare(b.now.title || b.file.name));
  if (failed.length) notify(failed.slice(0, 5).join("\n") + (failed.length > 5 ? `\nAnd ${failed.length - 5} more.` : ""));
  draw();
  if (songs.length === 1) edit(songs[0]);
}

// List

function artwork(node, cover) {
  node.classList.toggle("has", Boolean(cover));
  if (node.dataset.url) URL.revokeObjectURL(node.dataset.url);
  delete node.dataset.url;
  node.style.backgroundImage = "";
  if (!cover) return;
  const url = URL.createObjectURL(new Blob([cover]));
  node.dataset.url = url;
  node.style.backgroundImage = `url("${url}")`;
}

const pictures = new IntersectionObserver((entries) => {
  for (const entry of entries) {
    if (!entry.isIntersecting) continue;
    pictures.unobserve(entry.target);
    const song = songs.find((s) => String(s.id) === entry.target.dataset.song);
    if (song) artwork(entry.target, song.now.cover);
  }
}, { rootMargin: "200px" });

function draw() {
  $("library").hidden = !songs.length;
  const folder = songs[0]?.isFolder;
  $("count").textContent = folder ? `${plural(songs.length)} in this folder` : plural(songs.length);
  $("search").hidden = songs.length < 6;
  $("evenAll").hidden = !songs.some((s) => s.source.kind === "mp3");
  const words = $("search").value.toLowerCase().trim();
  const shown = songs.filter((s) => `${s.now.title} ${s.now.artist} ${s.now.album} ${s.file.name}`.toLowerCase().includes(words));
  $("none").hidden = shown.length > 0;
  for (const old of $("songs").querySelectorAll(".cover")) { pictures.unobserve(old); if (old.dataset.url) URL.revokeObjectURL(old.dataset.url); }
  $("songs").replaceChildren(...shown.map((song) => {
    const { now } = song, item = element("li"), row = element("button", "row"), text = element("span");
    row.type = "button";
    const cover = element("span", "cover");
    cover.dataset.song = song.id;
    if (now.cover) { cover.classList.add("has"); pictures.observe(cover); }
    text.append(element("span", "rowTitle", now.title || song.file.name), element("span", "rowSub", now.title ? [now.artist, now.album].filter(Boolean).join(", ") : "Not named yet"));
    const missing = [!now.title && "title", !now.artist && "artist", !now.cover && "cover"].filter(Boolean);
    const state = isChanged(song) ? element("span", "state changed", "Changed") : element("span", missing.length ? "state missing" : "state", missing.length ? `No ${missing[0]}` : "");
    row.append(cover, text, state);
    row.addEventListener("click", () => edit(song));
    item.append(row);
    return item;
  }));
  drawTray();
}

function drawTray() {
  const changed = songs.filter(isChanged);
  $("tray").hidden = !undone.past.length && !undone.future.length && !changed.length;
  $("trayText").textContent = changed.length ? `${plural(changed.length)} changed.${isPhone ? ` ${whereTo()}` : ""}` : "No unsaved changes";
  $("save").textContent = changed.length > 1 ? `Save ${changed.length} songs` : "Save song";
  $("save").disabled = !changed.length;
  $("undo").disabled = !undone.past.length;
  $("redo").disabled = !undone.future.length;
}

// Changing, with undo

function change(changes) {
  const real = changes.filter(({ before, after }) => !same(before, after));
  if (!real.length) return;
  for (const { song, after } of real) song.now = after;
  undone.past.push(real);
  undone.future.length = 0;
  draw();
}

function step(from, to, side) {
  const changes = from.pop();
  if (!changes) return;
  for (const entry of changes) entry.song.now = entry[side];
  to.push(changes);
  draw();
}

const undo = () => step(undone.past, undone.future, "before");
const redo = () => step(undone.future, undone.past, "after");

// Volume

/** The song's own audio moved to the given volume. The original audio is always the starting point. */
async function audioAt(song, volume) {
  if (volume === song.source.volume) return null;
  if (!song.audio.has(volume)) {
    const bytes = new Uint8Array(await song.file.slice(song.source.start, song.source.end).arrayBuffer());
    const result = SongFile.adjust(bytes, volume - song.source.volume);
    if (!result) throw new Error("volume");
    const reached = song.source.volume + result.steps;
    song.audio.set(reached, { audio: new Blob([result.audio]), volume: reached });
    return song.audio.get(reached);
  }
  return song.audio.get(volume);
}

let decoder;
async function evenVolume(song) {
  if (song.even === undefined) {
    decoder ||= new OfflineAudioContext(2, 1, 48000);
    const sound = await decoder.decodeAudioData(await song.file.arrayBuffer());
    const channels = Array.from({ length: sound.numberOfChannels }, (_, i) => sound.getChannelData(i));
    const target = song.source.volume + SongFile.stepsToEven(SongFile.measure(channels, sound.sampleRate));
    song.even = target === song.source.volume ? target : (await audioAt(song, target))?.volume ?? song.source.volume;
  }
  return song.even;
}

function describe(steps) {
  if (!steps) return "Already at the right volume.";
  return `Turned ${steps > 0 ? "up" : "down"} ${Math.abs(steps * SongFile.STEP).toLocaleString("en")} decibels, without losing quality.`;
}

async function evenAll() {
  const list = songs.filter((s) => s.source.kind === "mp3"), changes = [];
  $("evenAll").disabled = true;
  for (const [index, song] of list.entries()) {
    $("evenAll").textContent = `Listening to ${index + 1} of ${list.length}`;
    try { changes.push({ song, before: song.now, after: { ...song.now, volume: await evenVolume(song) } }); } catch { /* This song keeps its volume. */ }
  }
  $("evenAll").disabled = false;
  $("evenAll").textContent = "Even out all volumes";
  const moved = changes.filter(({ before, after }) => !same(before, after)).length;
  change(changes);
  notify(moved ? `Changed the volume of ${plural(moved)}. Save to keep it.` : "The volume is already even.");
}

// Editor

function edit(song) {
  editing = { song, draft: { ...song.now } };
  $("fileName").textContent = song.file.name;
  $("player").removeAttribute("src");
  fill();
  $("editor").showModal();
  play();
}

function fill() {
  const { song, draft } = editing;
  for (const field of ["title", "artist", "album"]) $(field).value = draft[field];
  $("title").placeholder = draft.title ? "" : song.file.name.replace(/\.[^.]+$/, "");
  artwork($("cover"), draft.cover);
  $("coverText").textContent = draft.cover ? "Change cover" : "Choose cover";
  const isMP3 = song.source.kind === "mp3";
  $("even").disabled = !isMP3;
  $("even").checked = draft.volume !== 0 || draft.isEven === true;
  $("volumeText").textContent = isMP3 ? ($("even").checked ? describe(draft.volume) : "") : "Works with MP3 files here. Songdrop on a Mac does it for M4A too.";
  check();
}

function check() {
  const { song, draft } = editing;
  for (const field of ["title", "artist", "album"]) draft[field] = $(field).value;
  const tidy = (s) => s.trim().normalize("NFC");
  $("warn").hidden = !["title", "artist", "album"].some((f) => song.saved[f] && tidy(draft[f]) !== song.saved[f]);
  $("original").disabled = same({ ...draft, title: tidy(draft.title), artist: tidy(draft.artist), album: tidy(draft.album) }, song.original);
}

/** Lets you hear the song at the volume it will have. */
async function play() {
  const { song, draft } = editing, player = $("player");
  const audio = song.source.kind === "mp3" ? await audioAt(song, draft.volume) : null;
  if (editing?.song !== song) return;
  const at = player.currentTime, wasPlaying = !player.paused;
  if (player.src) URL.revokeObjectURL(player.src);
  player.src = URL.createObjectURL(audio ? new Blob([audio.audio], { type: "audio/mpeg" }) : song.file);
  if (at) player.currentTime = at;
  if (wasPlaying) player.play();
}

$("even").addEventListener("change", async () => {
  const current = editing;
  const { song, draft } = current;
  if ($("even").checked) {
    $("volumeText").textContent = "Listening to the song";
    $("done").disabled = $("even").disabled = true;
    try {
      const volume = await evenVolume(song);
      if (editing !== current) return;
      draft.volume = volume;
      draft.isEven = true;
      $("volumeText").textContent = describe(volume);
    } catch {
      if (editing !== current) return;
      $("even").checked = false;
      $("volumeText").textContent = "The volume of this file can’t be changed.";
    } finally {
      $("done").disabled = $("even").disabled = false;
    }
  } else {
    $("volumeText").textContent = "";
    $("done").disabled = true;
    await audioAt(song, 0); // Ready before the song can be saved.
    if (editing !== current) return;
    draft.volume = 0;
    draft.isEven = false;
    $("done").disabled = false;
  }
  check();
  play();
});

$("coverFile").addEventListener("change", async () => {
  const [file] = $("coverFile").files, current = editing;
  $("coverFile").value = "";
  if (!file) return;
  try {
    const cover = await toCover(file);
    if (editing !== current) return;
    current.draft.cover = cover;
    artwork($("cover"), cover);
    $("coverText").textContent = "Change cover";
    check();
  } catch {
    if (editing === current) $("coverText").textContent = "That image can’t be read. Choose another";
  }
});

/** A JPEG no larger than Spotify needs, like the Mac app makes. */
async function toCover(file) {
  const image = await createImageBitmap(file), scale = Math.min(1, 1000 / Math.max(image.width, image.height));
  const canvas = Object.assign(element("canvas"), { width: Math.round(image.width * scale), height: Math.round(image.height * scale) });
  const context = canvas.getContext("2d");
  context.fillStyle = "#fff";
  context.fillRect(0, 0, canvas.width, canvas.height);
  context.drawImage(image, 0, 0, canvas.width, canvas.height);
  const blob = await new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.88));
  return new Uint8Array(await blob.arrayBuffer());
}

$("original").addEventListener("click", () => { editing.draft = { ...editing.song.original }; fill(); play(); });
$("cancel").addEventListener("click", () => $("editor").close());
for (const field of ["title", "artist", "album"]) $(field).addEventListener("input", check);
$("form").addEventListener("submit", () => {
  check();
  const { song, draft } = editing, tidy = (s) => s.trim().normalize("NFC");
  change([{ song, before: song.now, after: { title: tidy(draft.title), artist: tidy(draft.artist), album: tidy(draft.album), cover: draft.cover, volume: draft.volume } }]);
});
$("editor").addEventListener("close", () => { $("player").pause(); editing = null; });

// Saving

/** Songs that already have a place keep their file name, so the new file replaces the old one. */
function finished(song) {
  const { now, source, file } = song;
  const changed = source.kind === "mp3" && now.volume !== source.volume ? song.audio.get(now.volume) : null;
  const parts = SongFile.build(source, now, file.size, changed).map((p) => (Array.isArray(p) ? file.slice(p[0], p[1]) : p));
  const hadDetails = song.original.title && song.original.artist, hasDetails = now.title && now.artist;
  const name = song.isFolder || hadDetails || !hasDetails ? file.name : SongFile.fileName(now, source.kind);
  return new File(parts, name, { type: source.kind === "mp3" ? "audio/mpeg" : "audio/mp4" });
}

async function save() {
  const list = songs.filter(isChanged), files = list.map(finished);
  if (isPhone && navigator.canShare?.({ files })) {
    try { await navigator.share({ files }); } catch (error) {
      if (error.name !== "AbortError") notify("The songs couldn’t be shared. Try saving fewer at a time.");
      return;
    }
  } else {
    for (const file of files) {
      const link = Object.assign(element("a"), { href: URL.createObjectURL(file), download: file.name });
      link.click();
      setTimeout(() => URL.revokeObjectURL(link.href), 60000);
      await new Promise((resolve) => setTimeout(resolve, 250));
    }
  }
  for (const song of list) song.saved = song.now;
  draw();
  notify(isPhone ? `Saved ${plural(list.length)}.` : whereTo());
}

function setup() {
  const query = new URLSearchParams(location.search).get("devices");
  try {
    if (query) localStorage.setItem("devices", query);
    return (query || localStorage.getItem("devices") || "").split(",");
  } catch { return (query || "").split(","); }
}

const devices = setup();
const hasMac = devices.includes("mac"), hasOthers = devices.length > 1;

/** Where edited songs go. On a phone it's shown before saving, because that's when you choose the folder. */
function whereTo() {
  const spotify = "Save to Files, then choose Spotify’s folder and Replace.";
  if (isPhone) {
    if (hasMac) return "Save to Files, then choose Songdrop and Add songs here in iCloud Drive.";
    if (hasOthers) return "Save to Files, then choose Songdrop and Songs in iCloud Drive, and Replace.";
    return devices[0] ? spotify : `${spotify} If you use Songdrop on a Mac, choose Songdrop and Add songs here instead.`;
  }
  if (hasMac) return "The songs are in your downloads. Move them to Songdrop, then Add songs here, and your Mac updates them everywhere.";
  if (hasOthers) return "The songs are in your downloads. Move them to Songdrop, then Songs, in iCloud Drive, and choose Replace.";
  return "The songs are in your downloads. Move them to the folder Spotify reads, and choose Replace.";
}

// Page

$("folder").addEventListener("change", () => { open($("folder").files, true); $("folder").value = ""; });
$("files").addEventListener("change", () => { open($("files").files, false); $("files").value = ""; });
$("search").addEventListener("input", draw);
$("evenAll").addEventListener("click", evenAll);
$("undo").addEventListener("click", undo);
$("redo").addEventListener("click", redo);
$("save").addEventListener("click", save);
addEventListener("dragover", (event) => event.preventDefault());
addEventListener("drop", (event) => { event.preventDefault(); if (!editing && event.dataTransfer.files.length) open(event.dataTransfer.files, false); });
addEventListener("keydown", (event) => {
  if (editing || !(event.metaKey || event.ctrlKey) || event.target.matches("input")) return;
  if (event.key.toLowerCase() === "z") { event.preventDefault(); (event.shiftKey ? redo : undo)(); }
  if (event.key.toLowerCase() === "y") { event.preventDefault(); redo(); }
});
addEventListener("beforeunload", (event) => { if (songs.some(isChanged)) event.preventDefault(); });

if (devices[0]) $("home").href = `./?devices=${devices.join(",")}`;
if (isPhone) {
  $("hint").textContent = `Spotify’s folder is under On My ${devices.includes("ipad") && !devices.includes("iphone") ? "iPad" : "iPhone"} in the Files app. If you don’t see a folder to choose, use Choose songs and select them all.`;
} else {
  $("folderText").textContent = "Open a folder";
}
