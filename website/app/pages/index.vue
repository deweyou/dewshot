<script setup lang="ts">
import { Button } from "~/components/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "~/components/ui/dropdown-menu";

definePageMeta({ alias: ["/en/"] });
const { english } = useSite();
const { latest } = useReleaseManifest();
const mode = ref("capture");
</script>

<template>
  <main class="intro">
    <div class="identity">
      <h1>
        <img class="mark" src="/assets/dewshot-logo.svg" alt="" />
        <img class="wordmark" src="/assets/dewshot-wordmark.svg" alt="DewShot" />
      </h1>
      <p>{{ english ? 'A lightweight screenshot and screen recording tool for Mac' : '一款轻巧的 Mac 截图录屏工具' }}</p>
      <div v-if="latest" id="release-download">
        <DropdownMenu>
          <DropdownMenuTrigger as-child>
            <Button type="button" class="download-trigger">
              {{ english ? 'Download for Mac' : '下载 Mac 版' }}
              <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                <path d="m6 9 6 6 6-6" />
              </svg>
            </Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="center" :side-offset="6" class="download-menu min-w-40">
            <DropdownMenuItem as-child>
              <a :href="latest.dmg">{{ english ? 'Download DMG' : '下载 DMG' }}</a>
            </DropdownMenuItem>
            <DropdownMenuItem v-if="latest.zip" as-child>
              <a :href="latest.zip">{{ english ? 'Download ZIP' : '下载 ZIP' }}</a>
            </DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>
        <p class="download-requirements">
          v{{ latest.version }} · {{ english ? 'Apple silicon · macOS 26 or later' : 'Apple 芯片 · macOS 26 或更高版本' }}
        </p>
      </div>
    </div>
    <section class="gallery" :aria-label="english ? 'App preview' : '产品界面预览'">
      <div class="switcher" role="group" :aria-label="english ? 'Choose a preview' : '选择预览界面'">
        <label>
          <input v-model="mode" type="radio" name="mode" value="capture" />
          <span>{{ english ? 'Region capture' : '区域截图' }}</span>
        </label>
        <label>
          <input v-model="mode" type="radio" name="mode" value="record" />
          <span>{{ english ? 'Recording setup' : '录屏设置' }}</span>
        </label>
      </div>
      <img
        class="capture"
        src="/assets/region-capture.png"
        :alt="english ? 'A selected region with the capture toolbar and size controls below it.' : '区域截图：矩形选区下方的工具栏和宽高控制。'"
        width="1120"
        height="628"
      />
      <img
        class="record"
        :src="english ? '/assets/recording-setup-en.png' : '/assets/recording-setup.png'"
        :alt="english ? 'Recording setup with the start button, MP4 format, and input display options.' : '录屏设置：选区中央的开始录制按钮、MP4 格式和输入显示选项。'"
        width="1120"
        height="628"
      />
    </section>
  </main>
</template>
