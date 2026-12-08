<script setup lang="ts">
const { english, page, metadata, localizedPath, siteURL } = useSite();
const canonical = computed(() => siteURL + localizedPath(page.value));
const socialImage = siteURL + "/assets/region-capture.png";

useSeoMeta({
  title: () => metadata.value.title,
  description: () => metadata.value.description,
  ogTitle: () => metadata.value.title,
  ogDescription: () => metadata.value.description,
  ogUrl: () => canonical.value,
  ogType: "website",
  ogSiteName: "DewShot",
  ogLocale: () => english.value ? "en_US" : "zh_CN",
  ogImage: socialImage,
  ogImageWidth: 1120,
  ogImageHeight: 628,
  twitterCard: "summary_large_image",
});

useHead(() => {
  const zhURL = siteURL + localizedPath(page.value, false);
  const enURL = siteURL + localizedPath(page.value, true);
  return {
    htmlAttrs: { lang: english.value ? "en" : "zh-CN" },
    link: [
      { rel: "canonical", href: canonical.value },
      { rel: "alternate", hreflang: "zh-CN", href: zhURL },
      { rel: "alternate", hreflang: "en", href: enURL },
      { rel: "alternate", hreflang: "x-default", href: zhURL },
    ],
    script: page.value === "home" ? [{
      type: "application/ld+json",
      innerHTML: JSON.stringify({
        "@context": "https://schema.org",
        "@type": "SoftwareApplication",
        name: "DewShot",
        url: canonical.value,
        operatingSystem: "macOS 26 or later (Apple silicon)",
        applicationCategory: "MultimediaApplication",
        description: metadata.value.description,
        image: socialImage,
        inLanguage: english.value ? "en" : "zh-CN",
      }),
    }] : [],
  };
});
</script>

<template>
  <SiteHeader />
  <NuxtPage />
  <SiteFooter />
</template>
