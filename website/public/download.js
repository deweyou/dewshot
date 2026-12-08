const downloadCopy = {
  en: {
    title: "Download DewShot",
    loading: "Checking the latest version…",
    unavailable: "The Mac download will be available soon.",
    version: "Latest version",
    close: "Close",
    dmg: "Download DMG",
    zip: "Download ZIP",
  },
  zh: {
    title: "下载 DewShot",
    loading: "正在检查最新版本…",
    unavailable: "官网版即将开放下载。",
    version: "最新版本",
    close: "关闭",
    dmg: "下载 DMG",
    zip: "下载 ZIP",
  },
};

function downloadURL(value) {
  if (typeof value !== "string") return;
  try {
    const url = new URL(value);
    if (url.protocol === "https:" && !url.username && !url.password) {
      return url.href;
    }
  } catch {
    // A malformed asset URL is unavailable.
  }
}

function parseRelease(release) {
  if (!release || typeof release.version !== "string" ||
      !/^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/.test(release.version) ||
      !Number.isSafeInteger(release.build) || release.build <= 0) return;

  const dmg = downloadURL(release.downloadURL);
  if (dmg) return { version: release.version, dmg, zip: downloadURL(release.zipURL) };
}

async function readReleaseManifest() {
  try {
    const response = await fetch("/updates/latest.json", { cache: "no-store" });
    if (!response.ok) return;
    const { release, previousReleases } = await response.json();
    const previous = Array.isArray(previousReleases)
      ? previousReleases.map(parseRelease).filter(Boolean)
      : [];
    return { latest: parseRelease(release), previous };
  } catch {
    // The download dialog shows the unavailable state if the manifest cannot load.
  }
}

function showDownloadLinks(container, release) {
  for (const format of ["dmg", "zip"]) {
    if (!release[format]) continue;
    const link = container.querySelector(`[data-download-${format}]`);
    link.href = release[format];
    link.hidden = false;
  }
}

function setupHomepageDownload(homepageDownload, release) {
  const picker = homepageDownload.querySelector(".download-picker");
  const trigger = picker.querySelector("summary");
  const menu = picker.querySelector(".download-menu");

  showDownloadLinks(menu, release);
  homepageDownload.querySelector(".download-version").textContent = `v${release.version}`;
  homepageDownload.hidden = false;

  document.addEventListener("click", (event) => {
    if (!picker.contains(event.target) || menu.contains(event.target)) {
      picker.open = false;
    }
  });
  picker.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && picker.open) {
      picker.open = false;
      trigger.focus();
    }
  });
}

async function setupDownloadDialog(triggers, releasePromise) {
  const copy = downloadCopy[document.documentElement.lang === "en" ? "en" : "zh"];
  const dialog = document.createElement("dialog");
  dialog.className = "download-dialog";
  dialog.setAttribute("aria-labelledby", "download-title");
  dialog.innerHTML = `
    <div class="download-panel">
      <h2 id="download-title">${copy.title}</h2>
      <button type="button" class="download-close" aria-label="${copy.close}" autofocus>×</button>
      <p class="download-status" role="status">${copy.loading}</p>
      <div class="download-options">
        <a class="download" data-download-dmg hidden>${copy.dmg}</a>
        <a class="download" data-download-zip hidden>${copy.zip}</a>
      </div>
    </div>
  `;
  document.body.append(dialog);

  for (const trigger of triggers) {
    trigger.addEventListener("click", () => dialog.showModal());
  }
  dialog.querySelector(".download-close").addEventListener("click", () => dialog.close());
  dialog.addEventListener("click", (event) => {
    if (event.target === dialog) dialog.close();
  });

  const release = await releasePromise;
  const status = dialog.querySelector(".download-status");
  if (!release) {
    status.textContent = copy.unavailable;
    return;
  }

  status.textContent = `${copy.version} · v${release.version}`;
  showDownloadLinks(dialog, release);
}

async function setupDownload() {
  const triggers = document.querySelectorAll("[data-download-trigger]");
  const homepageDownload = document.getElementById("release-download");
  const versionDownloads = document.querySelectorAll("[data-version-downloads]");
  if (triggers.length === 0 && !homepageDownload && versionDownloads.length === 0) return;

  const manifestPromise = readReleaseManifest();
  if (triggers.length > 0) {
    setupDownloadDialog(triggers, manifestPromise.then((manifest) => manifest?.latest));
  }

  const manifest = await manifestPromise;
  if (!manifest) return;
  if (homepageDownload && manifest.latest) {
    setupHomepageDownload(homepageDownload, manifest.latest);
  }

  const releasesByTag = new Map(manifest.previous.map((release) => [`v${release.version}`, release]));
  if (manifest.latest) releasesByTag.set(`v${manifest.latest.version}`, manifest.latest);
  for (const downloads of versionDownloads) {
    const release = releasesByTag.get(downloads.closest("article").id);
    if (!release) continue;
    showDownloadLinks(downloads, release);
    downloads.hidden = false;
  }
}

setupDownload();
