import { defineConfig } from 'vite';
import solidPlugin from '@solidjs/vite-plugin';

export default defineConfig({
  plugins: [solidPlugin()],
  define: {
    'process.env.NODE_ENV': JSON.stringify('production'),
  },
  build: {
    outDir: 'dist',
    emptyOutDir: false,
    lib: {
      entry: 'overlay/index.tsx',
      formats: ['es'],
      fileName: () => 'overlay.js',
    },
    rolldownOptions: {
      external: [],
    },
  },
});
