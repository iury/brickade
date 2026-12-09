import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// The site is served from the root of the host (static assets, no server logic).
export default defineConfig({
  plugins: [react()],
  base: "/",
});