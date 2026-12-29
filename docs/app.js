"use strict";

const LINKS = {
  mac: "https://github.com/oscjoh104/songdrop/releases/latest/download/Songdrop.zip",
  iphone: "shortcuts/Songdrop%20iPhone.shortcut",
  ipad: "shortcuts/Songdrop%20iPad.shortcut",
  icloud: "https://apps.microsoft.com/detail/9pktq5699m62",
  onedrive: "https://www.microsoft.com/microsoft-365/onedrive/download",
  google: "https://www.google.com/drive/download/",
};
const SERVICE = { icloud: "iCloud Drive", onedrive: "OneDrive", google: "Google Drive" };
const ORDER = ["mac", "pc", "iphone", "ipad"];

/** Works out what someone needs from the devices they have. */
function plan(devices, chosen) {
  const mac = devices.includes("mac"), pc = devices.includes("pc");
  const mobile = devices.filter((d) => d === "iphone" || d === "ipad");
  const many = devices.length > 1;
  // The choice only matters between a Mac and a PC. The shortcuts always read iCloud Drive.
  const asks = mac && pc;
  const sync = asks ? chosen : "icloud";
  const service = SERVICE[sync];
  const mobileNames = mobile.map((d) => (d === "iphone" ? "iPhone" : "iPad")).join(" and ");
  const each = mobile.length > 1 ? "each one" : `your ${mobileNames}`;
  const onMy = mobile.map((d) => (d === "iphone" ? "On My iPhone" : "On My iPad")).join(" or ");
  const parts = [];

  if (mac) {
    const steps = ["Open the download and move **Songdrop** to your Applications folder."];
    steps.push("Open Songdrop. Your Mac stops it the first time, because the app isn’t registered with Apple. Close the message, open **System Settings**, then **Privacy & Security**. Scroll down to **Security** and choose **Open Anyway**.");
    if (sync !== "icloud") steps.push(`Install ${service} and sign in.${mobile.length ? ` Keep iCloud Drive on as well, because your ${mobileNames} get${mobile.length > 1 ? "" : "s"} songs through it.` : ""}`);
    else steps.push("In System Settings, click your name, then **iCloud**, and check that **iCloud Drive** is on.");
    steps.push(`In Songdrop, choose **${service}**.`);
    steps.push("In Spotify, open **Settings** and turn on **Show Local Files**. Click **Add a source** and choose the **Songdrop** folder inside **Music**.");
    if (many) steps.push("In Songdrop, open **Sync and devices** and turn on **Open Songdrop when I log in**. Songs from your other devices are sent out while the Mac is on.");
    const downloads = [{ text: "Download Songdrop for Mac", href: LINKS.mac }];
    if (sync !== "icloud") downloads.push({ text: `Get ${service}`, href: LINKS[sync], other: true });
    parts.push({ title: "On your Mac", intro: "Works on Apple silicon and Intel, with macOS 15 or later.", downloads, steps });
  }

  if (pc && !many) {
    parts.push({ title: "On your PC", intro: "With just a PC you don’t need Songdrop. Spotify can read your songs from a folder.", steps: [
      "Put your songs in one folder, for example **My songs** inside **Music**. MP3 files work best.",
      "If the title, artist or cover is missing, fill it in with **Fix your songs** below.",
      "In Spotify, open **Settings** and turn on **Show Local Files**. Click **Add a source** and choose your folder.",
      "Find your songs in **Your Library**, under **Local Files**.",
    ] });
  } else if (pc) {
    const steps = [];
    const downloads = sync === "onedrive" ? [] : [{ text: sync === "icloud" ? "Get iCloud for Windows" : "Get Google Drive", href: LINKS[sync], other: true }];
    if (sync === "icloud") steps.push(`Install iCloud for Windows, sign in with the same Apple Account as on your ${mac ? "Mac" : mobileNames}, and turn on **iCloud Drive**.`);
    if (sync === "onedrive") steps.push("OneDrive comes with Windows. Open it and sign in with the same account as on your Mac.");
    if (sync === "google") steps.push("Install Google Drive and sign in with the same account as on your Mac.");
    if (!mac) steps.push("In File Explorer, open **iCloud Drive** and make a folder called **Songdrop**. Inside it, make one called **Songs**.");
    steps.push(sync === "google"
      ? "In File Explorer, open Google Drive and right-click the **Songdrop** folder. Choose **Offline access**, then **Available offline**."
      : `In File Explorer, open ${service} and right-click the **Songdrop** folder. Choose **Always keep on this device**.`);
    steps.push("In Spotify, open **Settings** and turn on **Show Local Files**. Click **Add a source** and choose **Songdrop**, then **Songs**.");
    parts.push({ title: "On your PC", downloads, steps });
  }

  if (mobile.length && !many) {
    parts.push({ title: `On your ${mobileNames}`, intro: `With just an ${mobileNames} you don’t need Songdrop. You can put songs straight into Spotify’s folder.`, steps: [
      "In Spotify, tap your profile picture, then **Settings and privacy**, then **Apps and devices**. Turn on **Local audio files**.",
      `Open the song in the Files app or tap **Share**, then **Save to Files**. Choose **${onMy}**, then **Spotify**.`,
      "In Spotify, find it in **Your Library**, under **Local Files**.",
    ] });
  } else if (mobile.length) {
    const steps = [
      `In Spotify, tap your profile picture, then **Settings and privacy**, then **Apps and devices**. Turn on **Local audio files**. This adds a **Spotify** folder to the Files app.`,
    ];
    if (!mac && !pc) steps.push("In the Files app, open **iCloud Drive** and make a folder called **Songdrop**. Inside it, make one called **Songs**. You only do this on one of them.");
    steps.push(`Open this page on ${each} and download the shortcut above. Open it and tap **Add Shortcut**.`);
    steps.push(`It asks for three folders. For the first, choose **Spotify** under **${onMy}**. For the second, choose **Songdrop**, then **Songs**, in **iCloud Drive**. The third says **Shortcuts**, so change it to the **Spotify** folder too.`);
    steps.push("Run the shortcut once and allow what it asks for.");
    steps.push("In the Shortcuts app, open the Songdrop shortcut, tap **Edit**, then **Automation**. Choose **App**, then **Spotify** and **Is Opened**. On iOS 26 or earlier, use the **Automation** tab and choose **Run Immediately**.");
    parts.push({
      title: `On your ${mobileNames}`,
      intro: mobile.length > 1 ? "Do these steps on both. Each one has its own shortcut." : "",
      downloads: mobile.map((d) => ({ text: `Download the ${d === "iphone" ? "iPhone" : "iPad"} shortcut`, href: LINKS[d] })),
      steps,
    });
  }

  const fix = [];
  if (mac) fix.push("On your Mac, double-click the song in Songdrop. To take an edit back, choose **Edit**, then **Undo**, or open the song again and choose **Original details**.");
  if (mobile.length) fix.push(`On your ${mobileNames}, tap the button above, then **Open Spotify’s folder**. Choose **Spotify** under **${onMy}** to see every song that’s in there.`);
  if (mobile.length) fix.push(`Tap a song to change it. Then tap **Save song**, **Save to Files**, and choose ${mac ? "**Songdrop**, then **Add songs here**, in iCloud Drive. Your Mac sends the new version to your devices" : many ? "**Songdrop**, then **Songs**, in iCloud Drive. If it asks, choose **Replace**" : "**Spotify** again. If it asks, choose **Replace**"}.`);
  if (pc) fix.push(`On your PC, open the folder with the songs from the same page. Move the saved songs from your downloads to ${mac ? `**Songdrop**, then **Add songs here**, in ${service}` : many ? "**Songdrop**, then **Songs**, in iCloud Drive, and choose **Replace**" : "your folder, and choose **Replace**"}.`);
  const fixing = devices.length && {
    title: "Fix a song",
    intro: "Change the title, artist, album or cover, or even out the volume. The page works in the browser on every device, and your songs aren’t uploaded.",
    downloads: [{ text: "Fix your songs", href: `fix.html?devices=${devices.join(",")}`, other: true }],
    steps: fix,
  };
  if (fixing && !mac && !many) parts.push(fixing);

  if (mac || many) {
    const steps = [];
    if (mac) {
      steps.push("On your Mac, drop a song on Songdrop. If the title or artist is missing, Songdrop asks you to fill it in.");
      if (pc) steps.push(`On your PC, put songs in **Songdrop**, then **Add songs here**, in ${service}. Your Mac picks them up.`);
      if (mobile.length) steps.push(`On your ${mobileNames}, tap **Share**, then **Save to Files**. Choose **Songdrop**, then **Add songs here**, in iCloud Drive.`);
    } else {
      steps.push("Use MP3 or M4A files that have a title and artist. **Fix your songs** below fills in what’s missing.");
      steps.push("Save them in **Songdrop**, then **Songs**, in iCloud Drive." + (mobile.length ? ` On your ${mobileNames}, use **Share**, then **Save to Files**.` : ""));
    }
    steps.push("In Spotify on one device, open **Local Files** and add the song to a playlist." + (many ? " Spotify syncs the playlist to the others." : ""));
    if (mobile.length) steps.push(`Open Spotify on your ${mobileNames}. The shortcut copies the song in, and you can play it from the playlist.`);
    parts.push({ title: "Add a song", steps }, fixing);

    const fixes = [];
    if (mobile.length) {
      fixes.push(`On your ${mobileNames}, run the Songdrop shortcut from the Shortcuts app. Then check that the song is in the **Spotify** folder in the Files app.`);
      fixes.push("In Spotify’s settings, turn **Local audio files** off and on again.");
    }
    if (pc || mac) fixes.push("On a computer, check that Spotify’s settings list the right folder under **Show songs from**.");
    fixes.push("Take the song out of the playlist and add it again. Do this whenever you change a song’s title, artist or album.");
    parts.push({ title: "If a song is grey or missing", fixes });
  }

  let via = "";
  if (asks && mobile.length && sync !== "icloud") via = `Your ${mobileNames} always get${mobile.length > 1 ? "" : "s"} songs through iCloud Drive, so Songdrop keeps a copy there too.`;
  else if (!asks && many) via = "Your songs sync through iCloud Drive.";
  return { asks, via, parts };
}

function rich(text) {
  const span = document.createElement("span");
  text.split("**").forEach((piece, i) => {
    if (!piece) return;
    if (i % 2) span.append(Object.assign(document.createElement("strong"), { textContent: piece }));
    else span.append(piece);
  });
  return span;
}

function render() {
  const form = document.getElementById("picker");
  const data = new FormData(form);
  const devices = ORDER.filter((d) => data.getAll("device").includes(d));
  const sync = data.get("sync");
  const { asks, via, parts } = plan(devices, sync);

  const reach = Math.max(-1, ...devices.map((d) => ORDER.indexOf(d)));
  const shelf = document.querySelector(".shelf");
  shelf.dataset.reach = reach;
  shelf.style.setProperty("--reach", Math.max(0, reach));
  document.getElementById("sync").hidden = !asks;
  document.getElementById("via").textContent = via;

  const guide = document.getElementById("guide");
  guide.replaceChildren();
  if (!devices.length) {
    guide.append(Object.assign(document.createElement("p"), { className: "plain", textContent: "Pick at least one device to see what you need." }));
  }
  for (const part of parts) {
    const section = Object.assign(document.createElement("section"), { className: "part" });
    const content = Object.assign(document.createElement("div"), { className: "content" });
    section.append(Object.assign(document.createElement("h2"), { textContent: part.title }), content);
    if (part.intro) content.append(Object.assign(document.createElement("p"), { textContent: part.intro }));
    if (part.downloads?.length) {
      const row = Object.assign(document.createElement("div"), { className: "downloads" });
      for (const d of part.downloads) row.append(Object.assign(document.createElement("a"), { className: d.other ? "button other" : "button", href: d.href, textContent: d.text }));
      content.append(row);
    }
    const list = document.createElement(part.steps && part.title !== "Fix a song" ? "ol" : "ul");
    for (const step of part.steps || part.fixes) {
      const item = document.createElement("li");
      item.append(rich(step));
      list.append(item);
    }
    content.append(list);
    guide.append(section);
  }

  document.getElementById("fix").href = `fix.html?devices=${devices.join(",")}`;
  const query = new URLSearchParams({ devices: devices.join(",") });
  if (asks) query.set("sync", sync);
  history.replaceState(null, "", "?" + query.toString().replaceAll("%2C", ","));
}

function restore() {
  const query = new URLSearchParams(location.search);
  if (query.has("devices")) {
    const wanted = query.get("devices").split(",");
    for (const box of document.querySelectorAll('[name="device"]')) box.checked = wanted.includes(box.value);
  }
  const sync = query.get("sync");
  if (sync in SERVICE) document.querySelector(`[name="sync"][value="${sync}"]`).checked = true;
}

restore();
render();
document.getElementById("picker").addEventListener("change", render);
document.getElementById("picker").addEventListener("submit", (event) => event.preventDefault());
