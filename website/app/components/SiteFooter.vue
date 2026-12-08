<script setup lang="ts">
import { Button } from "~/components/ui/button";

const { english, page, localizedPath } = useSite();
const isDark = ref(false);
const ready = ref(false);
const themeLabel = computed(() => {
  if (english.value) return isDark.value ? "Switch to light mode" : "Switch to dark mode";
  return isDark.value ? "切换到浅色主题" : "切换到深色主题";
});
const githubLabel = computed(() => english.value ? "View DewShot on GitHub" : "在 GitHub 上查看 DewShot");
const supportLabel = computed(() => english.value
  ? "Email support · deweyou97@gmail.com"
  : "邮件联系支持 · deweyou97@gmail.com");
const storageKey = "dewshot-theme";
let system: MediaQueryList | undefined;
let preference: string | null = null;

function syncTheme() {
  isDark.value = preference === "dark" || (preference !== "light" && !!system?.matches);
  document.documentElement.dataset.theme = isDark.value ? "dark" : "light";
}

function toggleTheme() {
  preference = isDark.value ? "light" : "dark";
  syncTheme();
  try {
    localStorage.setItem(storageKey, preference);
  } catch {
    // The theme choice still applies to the current page.
  }
}

onMounted(() => {
  system = window.matchMedia("(prefers-color-scheme: dark)");
  try {
    preference = localStorage.getItem(storageKey);
  } catch {
    // Follow the system when browser storage is unavailable.
  }
  syncTheme();
  ready.value = true;
  system.addEventListener("change", syncTheme);
});

onBeforeUnmount(() => system?.removeEventListener("change", syncTheme));
</script>

<template>
  <footer id="support">
    <NuxtLink :to="localizedPath('privacy')" :aria-current="page === 'privacy' ? 'page' : undefined">
      {{ english ? 'Privacy policy' : '隐私政策' }}
    </NuxtLink>
    <div class="preferences">
      <a
        :href="localizedPath(page, !english)"
        :lang="english ? 'zh-CN' : 'en'"
        :hreflang="english ? 'zh-CN' : 'en'"
        :title="english ? '切换到简体中文' : 'Switch to English'"
        :aria-label="english ? '切换到简体中文' : 'Switch to English'"
      >
        <svg aria-hidden="true"><use href="/assets/preferences.svg#language" /></svg>
      </a>
      <Button type="button" variant="ghost" size="icon" :hidden="!ready" :title="themeLabel" :aria-label="themeLabel" @click="toggleTheme">
        <svg aria-hidden="true"><use :href="isDark ? '/assets/preferences.svg#sun' : '/assets/preferences.svg#moon'" /></svg>
      </Button>
      <a href="https://github.com/deweyou/dewshot" :title="githubLabel" :aria-label="githubLabel">
        <svg aria-hidden="true"><use href="/assets/preferences.svg#github" /></svg>
      </a>
      <a href="mailto:deweyou97@gmail.com" :title="supportLabel" :aria-label="supportLabel">
        <svg aria-hidden="true"><use href="/assets/preferences.svg#mail" /></svg>
      </a>
    </div>
  </footer>
</template>
