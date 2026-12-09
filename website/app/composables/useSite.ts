const siteURL = "https://dewshot.deweyou.me";

const pages = {
  home: {
    path: "/",
    zh: { title: "DewShot · Mac 截图与录屏", description: "DewShot 是一款轻巧的 Mac 截图录屏工具，支持区域截图、长截图和 MP4 或 GIF 录屏。" },
    en: { title: "DewShot · Screenshots and screen recording for Mac", description: "Capture your screen, take scrolling screenshots, and record MP4 or GIF on your Mac with DewShot." },
  },
  changelog: {
    path: "/changelog/",
    zh: { title: "更新日志 · DewShot", description: "查看 DewShot 的新功能、改进和历史版本下载。" },
    en: { title: "Changelog · DewShot", description: "See what’s new in DewShot and download previous versions." },
  },
  privacy: {
    path: "/privacy/",
    zh: { title: "隐私政策 · DewShot", description: "了解 DewShot 如何处理屏幕内容、使用统计、故障诊断和支持请求。" },
    en: { title: "Privacy policy · DewShot", description: "How DewShot handles captures, analytics, diagnostics, and support requests." },
  },
} as const;

export function useSite() {
  const route = useRoute();
  const english = computed(() => /^\/en(?:\/|$)/.test(route.path));
  const page = computed(() => {
    const path = route.path.replace(/^\/en(?=\/|$)/, "").replace(/\/$/, "");
    if (path === "/changelog") return "changelog";
    if (path === "/privacy") return "privacy";
    return "home";
  });
  const metadata = computed(() => pages[page.value][english.value ? "en" : "zh"]);
  const localizedPath = (key: keyof typeof pages, useEnglish = english.value) =>
    (useEnglish ? "/en" : "") + pages[key].path;
  return { english, page, metadata, localizedPath, siteURL };
}
