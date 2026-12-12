import { defineConfig } from 'electron-vite'
import react from '@vitejs/plugin-react'

const media = 'https://music.126.net https://*.music.126.net https://music.163.com https://*.music.163.com'

export default defineConfig(({ command }) => {
  const development = command === 'serve'
  const policy = [
    "default-src 'none'",
    "base-uri 'none'",
    "object-src 'none'",
    "form-action 'none'",
    "script-src 'self' 'wasm-unsafe-eval'" + (development ? " 'unsafe-inline'" : ''),
    "worker-src 'self'",
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: " + media,
    "media-src " + media,
    "connect-src 'self'" + (development ? ' ws://localhost:* ws://127.0.0.1:*' : ''),
  ].join('; ')

  return {
    main: {},
    preload: {},
    renderer: {
      worker: { format: 'es' },
      optimizeDeps: { exclude: ['onnxruntime-web'] },
      build: { minify: true },
      plugins: [
        react(),
        {
          name: 'desktop-content-security-policy',
          transformIndexHtml: {
            order: 'pre',
            handler: () => [{
              tag: 'meta',
              attrs: { 'http-equiv': 'Content-Security-Policy', content: policy },
              injectTo: 'head-prepend',
            }],
          },
        },
      ],
    },
  }
})
