import { defineConfig } from "vite";

/**
 * 开发时把 `/api` 代理到本机 App 的内嵌 Web 服务；
 * 生产环境由 App 同源托管构建产物，不经过代理。
 */
export default defineConfig({
  server: {
    proxy: {
      "/api": {
        target: "http://127.0.0.1:8787",
        changeOrigin: true,
      },
    },
  },
});
