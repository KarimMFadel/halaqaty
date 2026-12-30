import { fileURLToPath } from 'node:url'
import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vitest/config'

// The API answers on the same origin as the site, so the backend needs no
// cross-origin rules and its WebSocket origin check passes. In development the
// proxy below plays that part; in production the web server does.
const localBackend = 'http://127.0.0.1:18080' // tool/backend.sh

export default defineConfig(({ mode }) => ({
  base: '/app/',
  plugins: [react(), tailwindcss()],
  resolve: { alias: { '@': fileURLToPath(new URL('./src', import.meta.url)) } },
  server: {
    port: 5173,
    strictPort: true,
    proxy: { '/api': { target: process.env.HALAQATY_BACKEND ?? (mode === 'emulator' ? localBackend : 'http://127.0.0.1:8080'), ws: true, changeOrigin: false } },
  },
  test: {
    environment: 'jsdom',
    setupFiles: ['./src/test/setup.ts'],
    include: ['src/**/*.test.{ts,tsx}'],
  },
}))
