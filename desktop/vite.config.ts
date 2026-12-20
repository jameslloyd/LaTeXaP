import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig, type Plugin } from "vite";
import react from "@vitejs/plugin-react";

const host = process.env.TAURI_DEV_HOST;
const __dirname = path.dirname(fileURLToPath(import.meta.url));

function ukEnglishDictionaryPlugin(): Plugin {
  const virtualModuleId = "virtual:dictionary-en-gb";
  const resolvedVirtualModuleId = "\0" + virtualModuleId;

  return {
    name: "latexap-uk-dictionary",
    resolveId(id) {
      if (id === virtualModuleId) {
        return resolvedVirtualModuleId;
      }
      return null;
    },
    load(id) {
      if (id !== resolvedVirtualModuleId) return null;
      const dictDir = path.resolve(__dirname, "node_modules", "dictionary-en-gb");
      const aff = fs.readFileSync(path.join(dictDir, "index.aff"), "utf8");
      const dic = fs.readFileSync(path.join(dictDir, "index.dic"), "utf8");
      return `export const aff = ${JSON.stringify(aff)};\nexport const dic = ${JSON.stringify(dic)};\n`;
    },
  };
}

export default defineConfig({
  plugins: [react(), ukEnglishDictionaryPlugin()],
  clearScreen: false,
  build: {
    target: "esnext",
    chunkSizeWarningLimit: 650,
    rollupOptions: {
      output: {
        manualChunks(id) {
          if (id.includes("pdfjs-dist")) {
            return "vendor-pdfjs";
          }
          if (id.includes("@codemirror") || id.includes("@lezer")) {
            return "vendor-codemirror";
          }
          if (id.includes("node_modules/react") || id.includes("lucide-react")) {
            return "vendor-ui";
          }
          return undefined;
        },
      },
    },
  },
  server: {
    port: 1420,
    strictPort: true,
    host: host || false,
    hmr: host
      ? {
          protocol: "ws",
          host,
          port: 1421,
        }
      : undefined,
    watch: {
      ignored: ["**/src-tauri/**"],
    },
  },
});
