"use strict";

/**
 * Reads and rewrites MP3 and M4A files in the browser. Only the tags change, plus the volume of MP3s,
 * which is stored in small steps that can be undone exactly. Follows the Mac app's ID3, MP3Volume and
 * Loudness code, and the tests check that both give the same result.
 */
const SongFile = (() => {
  const VOLUME = "Songdrop volume";
  const STEP = 1.5;
  const SILENCE = 40;

  const load = async (blob, start = 0, end = blob.size) => new Uint8Array(await blob.slice(Math.max(0, start), Math.min(end, blob.size)).arrayBuffer());
  const latin = (b, from = 0, to = b.length) => { let s = ""; for (let i = from; i < to; i++) s += String.fromCharCode(b[i]); return s; };
  const encode = (s) => Uint8Array.from(s, (c) => c.charCodeAt(0));
  const utf8 = (s) => encode(unescape(encodeURIComponent(s)));
  const fromUTF8 = (b) => { const s = latin(b); try { return decodeURIComponent(escape(s)); } catch { return s; } };
  const int = (b, at, length = 4, bits = 8) => { let n = 0; for (let i = 0; i < length; i++) n = n * 2 ** bits + b[at + i]; return n; };
  const int32 = (n) => Uint8Array.of(n >>> 24, n >>> 16 & 255, n >>> 8 & 255, n & 255);
  const join = (...parts) => {
    const all = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
    let at = 0;
    for (const p of parts) { all.set(p, at); at += p.length; }
    return all;
  };
  const clean = (s) => (s || "").trim().normalize("NFC");
  const fail = (code) => Object.assign(new Error(code), { code });

  // MP3 tags

  function text(b, encoding) {
    if (encoding === 1 || encoding === 2) {
      let little = false, at = 0;
      if (b[0] === 0xff && b[1] === 0xfe) { little = true; at = 2; } else if (b[0] === 0xfe && b[1] === 0xff) at = 2;
      let s = "";
      for (; at + 1 < b.length; at += 2) s += String.fromCharCode(little ? b[at] | b[at + 1] << 8 : b[at] << 8 | b[at + 1]);
      return s;
    }
    return encoding === 3 ? fromUTF8(b) : latin(b);
  }

  /** Splits off the text before the first zero. Two-byte text ends with two zeros. */
  function untilZero(b, at, encoding) {
    const wide = encoding === 1 || encoding === 2;
    let end = at;
    while (end < b.length && (wide ? b[end] || b[end + 1] : b[end])) end += wide ? 2 : 1;
    return [text(b.subarray(at, end), encoding), Math.min(b.length, end + (wide ? 2 : 1))];
  }

  const resync = (b) => { const out = []; for (let i = 0; i < b.length; i++) { out.push(b[i]); if (b[i] === 0xff && b[i + 1] === 0) i++; } return Uint8Array.from(out); };

  function readID3(tag) {
    const version = tag[3], found = { title: "", artist: "", album: "", cover: null, volume: 0 };
    if (version < 2 || version > 4) return found;
    let body = tag.subarray(10);
    if (tag[5] & 0x80 && version < 4) body = resync(body);
    let at = 0;
    if (tag[5] & 0x40 && version > 2) at = version === 4 ? int(body, 0, 4, 7) : int(body, 0) + 4;
    const idLength = version === 2 ? 3 : 4, header = version === 2 ? 6 : 10;
    const isID = (i) => i === body.length || body[i] === 0 || /^[A-Z][A-Z0-9]+$/.test(latin(body, i, i + idLength));
    let artwork = null;
    while (at + header <= body.length && body[at]) {
      const id = latin(body, at, at + idLength);
      let length = version === 2 ? int(body, at + 3, 3) : int(body, at + 4, 4, version === 4 ? 7 : 8);
      // Some programs write version 4 tags with version 3 sizes.
      if (version === 4 && !isID(at + header + length) && isID(at + header + int(body, at + 4))) length = int(body, at + 4);
      let data = body.subarray(at + header, at + header + length);
      if (data.length < length) break;
      const flags = version === 2 ? 0 : body[at + 9];
      at += header + length;
      if (version === 4 && flags & 0x0c || version === 3 && flags & 0xc0) continue; // Compressed or encrypted.
      if (version === 4 && flags & 0x01) data = data.subarray(4);
      if (version === 4 && (flags & 0x02 || tag[5] & 0x80)) data = resync(data);
      const encoding = data[0];
      const field = { TIT2: "title", TT2: "title", TPE1: "artist", TP1: "artist", TALB: "album", TAL: "album" }[id];
      if (field && !found[field]) {
        const parts = text(data.subarray(1), encoding).split("\0").map(clean).filter(Boolean);
        found[field] = version === 4 ? parts.join(", ") : parts[0] || "";
      } else if (id === "APIC" || id === "PIC") {
        let from = 4;
        if (id === "APIC") from = untilZero(data, 1, 0)[1];
        const kind = data[from];
        const image = data.slice(untilZero(data, from + 1, encoding)[1]);
        if (image.length && (!artwork || kind === 3 && artwork.kind !== 3)) artwork = { kind, image };
      } else if (id === "TXXX") {
        const [name, next] = untilZero(data, 1, encoding);
        if (name === VOLUME) found.volume = parseInt(text(data.subarray(next), encoding), 10) || 0;
      }
    }
    if (artwork) found.cover = artwork.image;
    return found;
  }

  async function readMP3(blob) {
    let start = 0, tags = null;
    for (let head = await load(blob, 0, 10); latin(head, 0, 3) === "ID3" && head.length === 10; head = await load(blob, start, start + 10)) {
      const next = start + 10 + int(head, 6, 4, 7) + (head[5] & 0x10 ? 10 : 0);
      if (next > blob.size) break;
      tags ||= readID3(await load(blob, start, next));
      start = next;
    }
    let end = blob.size;
    const tail = await load(blob, end - 160, end), offset = end - tail.length;
    if (end - start >= 128 && latin(tail, tail.length - 128, tail.length - 125) === "TAG") {
      const old = tail.subarray(tail.length - 128);
      const field = (from) => clean(latin(old, from, from + 30).split("\0")[0]);
      tags ||= { title: "", artist: "", album: "", cover: null, volume: 0 };
      tags.title ||= field(3); tags.artist ||= field(33); tags.album ||= field(63);
      end -= 128;
    }
    const footer = end - 32 - offset;
    if (end - start >= 32 && footer >= 0 && latin(tail, footer, footer + 8) === "APETAGEX") {
      const size = tail[footer + 12] + tail[footer + 13] * 256 + tail[footer + 14] * 65536 + tail[footer + 15] * 16777216;
      const total = size + (tail[footer + 23] & 0x80 ? 32 : 0);
      if (total >= 32 && total <= end - start) end -= total;
    }
    if (!findFrame(await load(blob, start, Math.min(end, start + 65536)))) throw fail("unreadable");
    return { kind: "mp3", start, end, ...(tags || { title: "", artist: "", album: "", cover: null, volume: 0 }) };
  }

  function tagMP3(tags, volume = 0, padding = 0) {
    const frame = (id, ...body) => { const data = join(...body); return join(encode(id), int32(data.length), Uint8Array.of(0, 0), data); };
    const wide = (s) => { const b = new Uint8Array(s.length * 2); for (let i = 0; i < s.length; i++) { b[i * 2] = s.charCodeAt(i) & 255; b[i * 2 + 1] = s.charCodeAt(i) >> 8; } return b; };
    const frames = [];
    for (const [id, value] of [["TIT2", clean(tags.title)], ["TPE1", clean(tags.artist)], ["TALB", clean(tags.album)]]) {
      if (value) frames.push(frame(id, Uint8Array.of(1, 0xff, 0xfe), wide(value)));
    }
    if (tags.cover) frames.push(frame("APIC", Uint8Array.of(0), encode(isPNG(tags.cover) ? "image/png" : "image/jpeg"), Uint8Array.of(0, 3, 0), tags.cover));
    if (volume) frames.push(frame("TXXX", Uint8Array.of(0), encode(`${VOLUME}\0${volume}`)));
    if (!frames.length) return new Uint8Array(0);
    const all = join(...frames, new Uint8Array(padding)), n = all.length;
    return join(encode("ID3"), Uint8Array.of(3, 0, 0, n >>> 21 & 127, n >>> 14 & 127, n >>> 7 & 127, n & 127), all);
  }

  const isPNG = (b) => b[0] === 0x89 && b[1] === 0x50;

  // MP3 volume

  function header(b, at) {
    if (at + 4 > b.length || b[at] !== 0xff || (b[at + 1] & 0xe0) !== 0xe0) return null;
    const version = b[at + 1] >> 3 & 3, bitrate = b[at + 2] >> 4, rate = b[at + 2] >> 2 & 3;
    if (version === 1 || (b[at + 1] >> 1 & 3) !== 1 || !bitrate || bitrate === 15 || rate === 3) return null;
    const one = version === 3;
    const kbps = (one ? [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320] : [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160])[bitrate];
    const hertz = Math.floor([44100, 48000, 32000][rate] / (one ? 1 : version === 2 ? 2 : 4));
    return { version, rate, one, mono: b[at + 3] >> 6 === 3, checked: !(b[at + 1] & 1), length: Math.floor((one ? 144 : 72) * kbps * 1000 / hertz) + (b[at + 2] >> 1 & 1) };
  }

  /** Bytes that only look like a frame aren't followed by another one. */
  function startsFrame(b, at) {
    const h = header(b, at);
    if (!h || at + h.length + 4 > b.length) return h;
    const next = header(b, at + h.length);
    return next && next.version === h.version && next.rate === h.rate ? h : null;
  }

  function findFrame(b) {
    for (let at = 0; at + 4 <= b.length; at++) if (startsFrame(b, at)) return true;
    return false;
  }

  function adjust(audio, wanted) {
    const b = Uint8Array.from(audio), frames = [];
    for (let at = 0, aligned = false; at + 4 <= b.length;) {
      const h = aligned ? header(b, at) : startsFrame(b, at);
      if (!h) { at++; aligned = false; continue; }
      aligned = true;
      const side = at + (h.checked ? 6 : 4), length = h.one ? (h.mono ? 17 : 32) : (h.mono ? 9 : 17);
      if (side + length <= b.length) {
        const first = h.one ? (h.mono ? 18 : 20) : (h.mono ? 9 : 10), count = (h.mono ? 1 : 2) * (h.one ? 2 : 1), settings = [];
        for (let i = 0; i < count; i++) settings.push(side * 8 + first + i * (h.one ? 59 : 63) + 21);
        frames.push({ at, side, length, checked: h.checked, settings });
      }
      at += h.length;
    }
    if (!frames.length) return null;
    const get = (bit) => (b[bit >> 3] << 8 | b[(bit >> 3) + 1]) >> 8 - bit % 8 & 255;
    let low = 255, high = 0;
    for (const f of frames) for (const bit of f.settings) { const v = get(bit); if (v > SILENCE) { low = Math.min(low, v); high = Math.max(high, v); } }
    if (!high) return { audio, steps: 0 };
    const steps = Math.min(Math.max(wanted, SILENCE + 1 - low), 255 - high);
    if (!steps) return { audio, steps: 0 };
    for (const f of frames) {
      for (const bit of f.settings) {
        const v = get(bit);
        if (v <= SILENCE) continue;
        const i = bit >> 3, shift = 8 - bit % 8, pair = (b[i] << 8 | b[i + 1]) & ~(255 << shift) | v + steps << shift;
        b[i] = pair >> 8; b[i + 1] = pair & 255;
      }
      if (!f.checked) continue;
      let crc = 0xffff;
      for (const i of [f.at + 2, f.at + 3, ...Array.from({ length: f.length }, (_, n) => f.side + n)]) {
        crc ^= b[i] << 8;
        for (let n = 0; n < 8; n++) crc = crc & 0x8000 ? (crc << 1 ^ 0x8005) & 0xffff : crc << 1;
      }
      b[f.at + 4] = crc >> 8; b[f.at + 5] = crc & 255;
    }
    return { audio: b, steps };
  }

  /** Loudness as streaming services measure it (ITU-R BS.1770). `channels` holds the samples of each channel. */
  function measure(channels, sampleRate) {
    let k = Math.tan(Math.PI * 1681.974450955533 / sampleRate);
    const q = 0.7071752369554196, high = 10 ** (3.999843853973347 / 20), band = high ** 0.4996667741545416;
    let a0 = 1 + k / q + k * k;
    const s = [(high + band * k / q + k * k) / a0, 2 * (k * k - high) / a0, (high - band * k / q + k * k) / a0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0];
    k = Math.tan(Math.PI * 38.13547087602444 / sampleRate);
    const q2 = 0.5003270373238773;
    a0 = 1 + k / q2 + k * k;
    const p1 = 2 * (k * k - 1) / a0, p2 = (1 - k / q2 + k * k) / a0;
    const step = Math.max(1, Math.round(sampleRate / 10)), tenths = new Float64Array(Math.floor(channels[0].length / step));
    let peak = 0;
    for (const samples of channels) {
      let x1 = 0, x2 = 0, y1 = 0, y2 = 0, z1 = 0, z2 = 0;
      for (let t = 0, i = 0; i < samples.length; t++) {
        let energy = 0;
        for (const end = Math.min(samples.length, i + step); i < end; i++) {
          const x = samples[i], size = x < 0 ? -x : x;
          if (size > peak) peak = size;
          const y = s[0] * x + s[1] * x1 + s[2] * x2 - s[3] * y1 - s[4] * y2;
          const z = y - 2 * y1 + y2 - p1 * z1 - p2 * z2;
          x2 = x1; x1 = x; y2 = y1; y1 = y; z2 = z1; z1 = z;
          energy += z * z;
        }
        // One channel plays through both speakers, so it counts twice.
        if (t < tenths.length) tenths[t] += energy / step * (channels.length === 1 ? 2 : 1);
      }
    }
    const level = (energy) => -0.691 + 10 * Math.log10(energy), mean = (list) => list.length ? list.reduce((a, b) => a + b, 0) / list.length : 0;
    const blocks = [];
    for (let t = 3; t < tenths.length; t++) blocks.push((tenths[t - 3] + tenths[t - 2] + tenths[t - 1] + tenths[t]) / 4);
    const audible = blocks.filter((e) => level(e) > -70), gate = level(mean(audible)) - 10;
    return { lufs: level(mean(audible.filter((e) => level(e) > gate))), peak };
  }

  /** How many steps bring a song to the level Spotify plays its own songs at, without distortion. */
  function stepsToEven({ lufs, peak }) {
    if (!Number.isFinite(lufs) || peak <= 0) return 0;
    const wanted = Math.min(-14 - lufs, 12);
    if (wanted <= 0) return -Math.round(-wanted / STEP) || 0;
    return Math.floor(Math.max(0, Math.min(wanted, -1 - 20 * Math.log10(peak))) / STEP);
  }

  // M4A

  function* boxes(b, start = 0, end = b.length) {
    for (let at = start; at + 8 <= end;) {
      let size = int(b, at), head = 8;
      if (size === 1) { size = int(b, at + 8, 8); head = 16; } else if (size === 0) size = end - at;
      if (size < head || at + size > end) return;
      yield { type: latin(b, at + 4, at + 8), at, body: at + head, end: at + size };
      at += size;
    }
  }

  const child = (b, parent, type) => { for (const box of boxes(b, parent.body, parent.end)) if (box.type === type) return box; };
  const box = (type, ...body) => { const data = join(...body); return join(int32(data.length + 8), encode(type), data); };

  function inMeta(b, meta) {
    // Apple's own files have four extra bytes here, some others don't.
    const body = latin(b, meta.body + 4, meta.body + 8) === "hdlr" ? meta.body : meta.body + 4;
    return { body, end: meta.end };
  }

  async function readM4A(blob) {
    let moov = null, at = 0, audioAfter = false;
    while (at + 8 <= blob.size) {
      const head = await load(blob, at, at + 16);
      let size = int(head, 0);
      if (size === 1) size = int(head, 8, 8); else if (size === 0) size = blob.size - at;
      const type = latin(head, 4, 8);
      if (size < 8 || at + size > blob.size) throw fail("unreadable");
      if (type === "moof") throw fail("unsupported");
      if (type === "moov") moov = { at, end: at + size };
      if (type === "mdat" && moov) audioAfter = true;
      at += size;
    }
    if (!moov) throw fail("unreadable");
    const b = await load(blob, moov.at, moov.end), root = [...boxes(b)][0];
    let isAAC = false;
    for (const track of boxes(b, root.body, root.end)) {
      if (track.type !== "trak") continue;
      let found = track;
      for (const type of ["mdia", "minf", "stbl", "stsd"]) found = found && child(b, found, type);
      const format = found && latin(b, found.body + 12, found.body + 16);
      if (format === "drms" || format === "enca") throw fail("protected");
      if (format === "alac") throw fail("lossless");
      if (format === "mp4a") isAAC = true;
    }
    if (!isAAC) throw fail("unreadable");
    const song = { kind: "m4a", moov, bytes: b, audioAfter, title: "", artist: "", album: "", cover: null, volume: 0 };
    const udta = child(b, root, "udta"), meta = udta && child(b, udta, "meta"), list = meta && child(b, inMeta(b, meta), "ilst");
    if (list) {
      for (const item of boxes(b, list.body, list.end)) {
        const data = child(b, item, "data");
        if (!data) continue;
        const value = b.slice(data.body + 8, data.end);
        if (item.type === "\u00a9nam") song.title = clean(fromUTF8(value));
        else if (item.type === "\u00a9ART") song.artist = clean(fromUTF8(value));
        else if (item.type === "\u00a9alb") song.album = clean(fromUTF8(value));
        else if (item.type === "covr" && value.length) song.cover = value;
      }
    }
    return song;
  }

  function moovWith(song, tags) {
    const b = song.bytes, root = [...boxes(b)][0], keep = (from, except) => [...boxes(b, from.body, from.end)].filter((x) => !except.includes(x.type)).map((x) => b.subarray(x.at, x.end));
    const item = (type, kind, value) => box(type, box("data", int32(kind), int32(0), value));
    const udta = child(b, root, "udta"), meta = udta && child(b, udta, "meta"), inside = meta && inMeta(b, meta), list = inside && child(b, inside, "ilst");
    const items = [["\u00a9nam", tags.title], ["\u00a9ART", tags.artist], ["\u00a9alb", tags.album]]
      .filter(([, value]) => clean(value)).map(([type, value]) => item(type, 1, utf8(clean(value))));
    if (tags.cover) items.push(item("covr", isPNG(tags.cover) ? 14 : 13, tags.cover));
    if (list) items.push(...keep(list, ["\u00a9nam", "\u00a9ART", "\u00a9alb", "covr"]));
    const rest = inside ? keep(inside, ["ilst", "free"]) : [box("hdlr", int32(0), int32(0), encode("mdirappl"), new Uint8Array(9))];
    const newMeta = box("meta", inside && inside.body === meta.body ? new Uint8Array(0) : int32(0), ...rest, box("ilst", ...items));
    const newUdta = box("udta", ...(udta ? keep(udta, ["meta"]) : []), newMeta);
    const moov = box("moov", ...keep(root, ["udta"]), newUdta);
    if (song.audioAfter) moveOffsets(moov, song.moov.at, moov.length - b.length);
    return moov;
  }

  /** The audio sits after the tags in some files, so the places that point to it move along. */
  function moveOffsets(moov, after, by) {
    const root = [...boxes(moov)][0];
    for (const track of boxes(moov, root.body, root.end)) {
      if (track.type !== "trak") continue;
      let table = track;
      for (const type of ["mdia", "minf", "stbl"]) table = table && child(moov, table, type);
      if (!table) continue;
      for (const list of boxes(moov, table.body, table.end)) {
        const width = { stco: 4, co64: 8 }[list.type];
        if (!width) continue;
        for (let i = 0, n = int(moov, list.body + 4); i < n; i++) {
          const at = list.body + 8 + i * width, value = int(moov, at, width);
          if (value <= after) continue;
          if (width === 8) moov.set(int32(Math.floor((value + by) / 2 ** 32)), at);
          moov.set(int32((value + by) % 2 ** 32 >>> 0), at + width - 4);
        }
      }
    }
  }

  // Both

  async function read(blob) {
    const head = await load(blob, 0, 12);
    if (latin(head, 4, 8) === "ftyp") return readM4A(blob);
    if (/^(RIFF|fLaC|FORM|OggS|caff)/.test(latin(head, 0, 4))) throw fail("unsupported");
    return readMP3(blob);
  }

  /**
   * The new file as a list of parts: new bytes, or [start, end] of the old file.
   * It never has the old file's size, because the iPhone and iPad shortcut spots changed songs that way.
   */
  function build(song, tags, size, changed = null) {
    const total = (parts) => parts.reduce((n, p) => n + (Array.isArray(p) ? p[1] - p[0] : p.length), 0);
    if (song.kind === "mp3") {
      const audio = changed ? changed.audio : [song.start, song.end], volume = changed ? changed.volume : song.volume;
      const parts = (padding) => [tagMP3(tags, volume, padding), audio];
      return total(parts(0)) === size ? parts(1) : parts(0);
    }
    const parts = [[0, song.moov.at], moovWith(song, tags), [song.moov.end, size]];
    return total(parts) === size ? [...parts, box("free")] : parts;
  }

  /** The same name the Mac app gives a finished song. */
  function fileName(tags, kind) {
    let name = `${clean(tags.artist)} - ${clean(tags.title)}`.replace(/[<>:"/\\|?*\u0000-\u001f\u007f-\u009f]/g, "_");
    while (utf8(name).length > 180) name = [...name].slice(0, -1).join("");
    return (name.replace(/^[ .]+|[ .]+$/g, "") || "Song") + "." + kind;
  }

  return { read, build, adjust, measure, stepsToEven, fileName, STEP };
})();
