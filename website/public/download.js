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

async function latestRelease() {
  try {
    const response = await fetch("/updates/latest.json", { cache: "no-store" });
    if (!response.ok) return;
    const { release } = await response.json();
    if (!release || typeof release.version !== "string" ||
        !/^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/.test(release.version) ||
        !Number.isSafeInteger(release.build) || release.build <= 0) return;

    const dmg = downloadURL(release.downloadURL);
    if (dmg) return { version: release.version, dmg, zip: downloadURL(release.zipURL) };
  } catch {
    // The download dialog shows the unavailable state if the manifest cannot load.
  }
}

async function setupDownloadDialog() {
  const triggers = document.querySelectorAll("[data-download-trigger]");
  if (triggers.length === 0) return;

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

  const release = await latestRelease();
  const status = dialog.querySelector(".download-status");
  if (!release) {
    status.textContent = copy.unavailable;
    return;
  }

  status.textContent = `${copy.version} · v${release.version}`;
  const dmg = dialog.querySelector("[data-download-dmg]");
  dmg.href = release.dmg;
  dmg.hidden = false;
  if (release.zip) {
    const zip = dialog.querySelector("[data-download-zip]");
    zip.href = release.zip;
    zip.hidden = false;
  }

  const homepageDownload = document.getElementById("release-download");
  if (homepageDownload) {
    homepageDownload.querySelector(".download-version").textContent = release.version;
    homepageDownload.hidden = false;
  }
}

setupDownloadDialog();
