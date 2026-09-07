<script setup>
import { ref } from 'vue';

// A small interactive example verifies that the local Vue runtime is loaded.
const count = ref(0);
</script>

<template>
  <main>
    <p class="eyebrow">FREE DESKTOP / VUE</p>
    <h1>从这里开始创作。</h1>
    <p>Vue 和 Vite 已安装在当前项目中，可以离线编辑和运行。</p>
    <button @click="count++">已点击 {{ count }} 次</button>
    <p class="hint">编辑 src/App.vue，页面会自动更新。</p>
  </main>
</template>
