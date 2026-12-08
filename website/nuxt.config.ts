import tailwindcss from "@tailwindcss/vite";

export default defineNuxtConfig({
  app: {
    head: {
      link: [{ rel: "icon", type: "image/svg+xml", href: "/assets/dewshot-logo.svg" }],
      script: [{ src: "/theme.js" }],
    },
  },
  components: [{ path: "~/components", ignore: ["ui/**"] }],
  css: ["~/assets/site.css"],
  devtools: { enabled: false },
  nitro: {
    prerender: {
      routes: ["/", "/en/", "/changelog/", "/en/changelog/", "/privacy/", "/en/privacy/"],
    },
  },
  vite: { plugins: [tailwindcss()] },
});
