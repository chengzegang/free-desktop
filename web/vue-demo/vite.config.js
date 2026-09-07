import { defineConfig } from 'vite';
import vue from '@vitejs/plugin-vue';

// Keep Vite and the Vue compiler in this project for offline development.
export default defineConfig({ plugins: [vue()] });
