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
    // Download links stay hidden when the manifest cannot load.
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

async function setupDownload() {
  const homepageDownload = document.getElementById("release-download");
  const versionDownloads = document.querySelectorAll("[data-version-downloads]");
  if (!homepageDownload && versionDownloads.length === 0) return;

  const manifest = await readReleaseManifest();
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
