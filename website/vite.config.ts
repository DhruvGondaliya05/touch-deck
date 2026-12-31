import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import { resolve } from "node:path";

export default defineConfig({
  base: "/touch-deck/",
  plugins: [react()],
  resolve: {
    alias: {
      "@community-decks": resolve(import.meta.dirname, "../community-decks"),
    },
  },
  server: {
    fs: {
      allow: [resolve(import.meta.dirname, "..")],
    },
  },
  build: {
    outDir: "dist",
    assetsInlineLimit: 4096,
  },
});
