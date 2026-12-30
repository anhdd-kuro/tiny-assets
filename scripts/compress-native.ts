import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { APP_NAME } from '../src/shared/app.ts';

const binary = join(import.meta.dirname, '..', 'dist', APP_NAME + '.app', 'Contents/MacOS/tiny-assets');
if (!existsSync(binary)) {
  console.error('Build Tiny Assets first with pnpm build.');
  process.exit(1);
}
const args = process.argv.slice(2);
const child = spawnSync(binary, args.length ? args : ['--help'], { stdio: 'inherit' });
if (child.error) throw child.error;
process.exitCode = child.status ?? 1;
