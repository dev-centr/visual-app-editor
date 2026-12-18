import { defineConfig } from 'vite';
import solidPlugin from '@solidjs/vite-plugin';
import vaeVisualEditor from '../dist/index.js';

export default defineConfig({
  plugins: [
    vaeVisualEditor({ defaultOpen: true, framework: 'solid' }),
    solidPlugin(),
  ],
});
