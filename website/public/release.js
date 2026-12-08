async function showReleaseDownload() {
  const download = document.getElementById("release-download");
  const navDownload = document.querySelector("[data-download-link]");
  if (!download && !navDownload) return;

  try {
    const response = await fetch("/updates/latest.json", { cache: "no-store" });
    if (!response.ok) return;
    const { release } = await response.json();
    if (!release || typeof release.version !== "string" ||
        !/^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/.test(release.version) ||
        !Number.isSafeInteger(release.build) || release.build <= 0 ||
        typeof release.downloadURL !== "string") return;

    const url = new URL(release.downloadURL);
    if (url.protocol !== "https:" || url.username || url.password) return;
    if (navDownload) navDownload.href = url.href;
    if (download) {
      download.querySelector("a").href = url.href;
      download.querySelector(".download-version").textContent = release.version;
      download.hidden = false;
    }
  } catch {
    // The download stays hidden when the release manifest is unavailable.
  }
}

showReleaseDownload();
