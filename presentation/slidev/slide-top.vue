<script setup lang="ts">
// Per-slide layer (same as the Keycloak POC deck):
// - the slide number at the bottom right of every slide except the title, so people can ask about "slide 14";
// - on backup slides (routeAlias "b-…"), a small link back to the backup index;
// - a thin progress bar at the top, coloured like the five CAs.
import { computed } from 'vue'
import { useSlideContext, useNav } from '@slidev/client'

const { $frontmatter, $page } = useSlideContext()
const { total } = useNav()
const fm = computed(() => ($frontmatter as any)?.value ?? $frontmatter ?? {})
const isBackup = computed(() => String(fm.value.routeAlias ?? '').startsWith('b-'))
const isNavy = computed(() => String(fm.value.class ?? '').includes('navy'))
const pct = computed(() => Math.min(100, Math.round(($page.value / Math.max(total.value, 1)) * 100)))
</script>

<template>
  <div v-if="$page > 1" class="progress"><span :style="{ width: pct + '%' }" /></div>
  <Link v-if="isBackup" to="backup-index" class="to-index">↩ index</Link>
  <div v-if="$page > 1" class="slide-no" :class="{ dark: isNavy }">{{ $page }}</div>
</template>

<style scoped>
.progress { position: absolute; top: 0; left: 0; right: 0; height: 3px; z-index: 20; background: transparent; }
.progress span {
  display: block; height: 100%; transition: width 0.6s cubic-bezier(0.2, 0.7, 0.2, 1);
  background: linear-gradient(90deg, #a8780a, #c2570c 25%, #2459c9 50%, #6d3fd1 75%, #1f8a5b);
}
.to-index {
  position: absolute; top: 1.1rem; right: 1.4rem; z-index: 20;
  font: 600 0.6rem 'JetBrains Mono', monospace; color: #7a8496 !important;
  background: rgba(255, 255, 255, 0.85); border: 1px solid #e0e3ea !important; border-radius: 6px;
  padding: 0.15rem 0.5rem; text-decoration: none !important; transition: all 0.2s;
}
.to-index:hover { color: #2459c9 !important; border-color: #2459c9 !important; }
.slide-no {
  position: absolute; right: 1.4rem; bottom: 0.9rem; z-index: 20; min-width: 1.6rem; text-align: center;
  font: 700 0.62rem 'JetBrains Mono', monospace; color: #7a8496;
  background: rgba(255, 255, 255, 0.85); border: 1px solid #e0e3ea; border-radius: 6px; padding: 0.12rem 0.4rem;
}
.slide-no.dark { color: #c9d3e6; background: rgba(255, 255, 255, 0.08); border-color: rgba(255, 255, 255, 0.2); }
</style>
