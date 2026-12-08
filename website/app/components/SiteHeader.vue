<script setup lang="ts">
const { english, page, localizedPath } = useSite();
</script>

<template>
  <header>
    <nav :aria-label="english ? 'Main navigation' : '主导航'">
      <div class="nav-links">
        <NuxtLink :to="localizedPath('home')" :aria-current="page === 'home' ? 'page' : undefined">
          {{ english ? 'Home' : '主页' }}
        </NuxtLink>
        <NuxtLink :to="localizedPath('changelog')" :aria-current="page === 'changelog' ? 'page' : undefined">
          {{ english ? 'Changelog' : '更新日志' }}
        </NuxtLink>
      </div>
    </nav>
  </header>
</template>
