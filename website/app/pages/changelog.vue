<script setup lang="ts">
import changelog from "~/content/changelog.json";

type ChangelogEntry = {
  version: string;
  publishedAt?: string;
  githubURL?: string;
  notes: Record<"en" | "zh-Hans", { summary?: string; changes: string[]; requirements?: string }>;
};

definePageMeta({ alias: ["/en/changelog/"] });

const { english } = useSite();
const { releases } = useReleaseManifest();
const dateFormat = computed(() => new Intl.DateTimeFormat(english.value ? "en-US" : "zh-CN", {
  dateStyle: "long",
  timeZone: "UTC",
}));
const entries = computed(() => (changelog as ChangelogEntry[]).map((entry) => ({
  ...entry,
  notes: entry.notes[english.value ? "en" : "zh-Hans"],
  release: releases.value.get(entry.version),
})));
</script>

<template>
  <main class="policy changelog">
    <h1>{{ english ? 'Changelog' : '更新日志' }}</h1>
    <div class="release-history">
      <article
        v-for="entry in entries"
        :id="`v${entry.version}`"
        :key="entry.version"
        class="release-entry"
        :aria-labelledby="`release-${entry.version.replaceAll('.', '-')}`"
      >
        <div>
          <h2 :id="`release-${entry.version.replaceAll('.', '-')}`">v{{ entry.version }}</h2>
          <time v-if="entry.publishedAt" :datetime="entry.publishedAt">
            {{ dateFormat.format(new Date(entry.publishedAt)) }}
          </time>
          <div v-if="entry.release" class="release-downloads">
            <a :href="entry.release.dmg">{{ english ? 'Download DMG' : '下载 DMG' }}</a>
            <a v-if="entry.release.zip" :href="entry.release.zip">{{ english ? 'Download ZIP' : '下载 ZIP' }}</a>
          </div>
        </div>
        <div>
          <p v-if="entry.notes.summary">{{ entry.notes.summary }}</p>
          <ul v-if="entry.notes.changes.length">
            <li v-for="change in entry.notes.changes" :key="change">{{ change }}</li>
          </ul>
          <p v-if="entry.notes.requirements">{{ entry.notes.requirements }}</p>
          <a v-if="entry.githubURL" :href="entry.githubURL">{{ english ? 'View on GitHub' : '在 GitHub 上查看' }}</a>
        </div>
      </article>
    </div>
  </main>
</template>
