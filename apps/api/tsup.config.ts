import { defineConfig } from 'tsup';

export default defineConfig({
  entry: ['src/server.ts', 'src/cli.ts', 'src/worker.ts', 'src/migrate.ts', 'src/seed.ts', 'src/workspace-admin.ts'],
  outDir: 'dist',
  format: ['esm'],
  target: 'node20',
  platform: 'node',
  noExternal: ['@iccp/shared'],
  splitting: false,
  sourcemap: false,
  clean: true,
  shims: true,
});
