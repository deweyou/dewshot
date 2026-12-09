type Release = { version: string; dmg: string; zip?: string };
type ReleaseManifest = { latest?: Release; previous: Release[] };

function downloadURL(value: unknown) {
  if (typeof value !== "string") return;
  try {
    const url = new URL(value);
    if (url.protocol === "https:" && !url.username && !url.password) return url.href;
  } catch {
    // Malformed assets are unavailable.
  }
}

function parseRelease(input: unknown): Release | undefined {
  if (!input || typeof input !== "object") return;
  const release = input as Record<string, unknown>;
  if (typeof release.version !== "string" ||
      !/^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/.test(release.version) ||
      typeof release.build !== "number" || !Number.isSafeInteger(release.build) ||
      release.build <= 0) return;

  const dmg = downloadURL(release.downloadURL);
  if (dmg) return { version: release.version, dmg, zip: downloadURL(release.zipURL) };
}

export function useReleaseManifest() {
  const { data } = useAsyncData<ReleaseManifest>("website-release-manifest", async () => {
    const manifest = await $fetch<{ release?: unknown; previousReleases?: unknown }>(
      "/updates/latest.json",
      { cache: "no-store" },
    );
    const previous = Array.isArray(manifest.previousReleases)
      ? manifest.previousReleases.map(parseRelease).filter((item): item is Release => !!item)
      : [];
    return { latest: parseRelease(manifest.release), previous };
  }, { server: false, lazy: true, default: () => ({ previous: [] }) });

  const latest = computed(() => data.value?.latest);
  const releases = computed(() => {
    const byVersion = new Map(data.value?.previous.map((release) => [release.version, release]));
    if (latest.value) byVersion.set(latest.value.version, latest.value);
    return byVersion;
  });
  return { latest, releases };
}
