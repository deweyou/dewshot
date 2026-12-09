<script setup lang="ts">
import englishPolicy from "~/content/privacy.en.html?raw";
import chinesePolicy from "~/content/privacy.zh-Hans.html?raw";

definePageMeta({ alias: ["/en/privacy/"] });

const { english } = useSite();
</script>

<template>
  <main class="policy" v-html="english ? englishPolicy : chinesePolicy" />
</template>
