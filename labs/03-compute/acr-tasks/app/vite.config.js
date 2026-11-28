import { defineConfig, loadEnv } from 'vite';
import react from '@vitejs/plugin-react';

export default defineConfig(({ mode }) => {
  const { VITE_LAB_THEME = 'violet' } = loadEnv(mode, process.cwd(), 'VITE_LAB_');
  if (!['violet', 'cyan', 'amber'].includes(VITE_LAB_THEME)) {
    throw new Error('LAB_THEME must be violet, cyan, or amber.');
  }

  return { plugins: [react()] };
});
