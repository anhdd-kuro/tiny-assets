import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { APP_NAME } from '../src/shared/app.ts';

const root = import.meta.dirname;
const rust = process.argv.includes('--rust');
const app = join(root, rust ? 'bin/rust' : 'bin', APP_NAME + ' QA.app');
const profile = mkdtempSync(join(tmpdir(), 'tiny-blood-ui-'));
try {
  execFileSync(process.execPath, ['--import', 'tsx', join(root,'build.ts'), '--qa', ...(rust ? ['--rust'] : [])], { stdio:'inherit' });
  execFileSync(join(app, 'Contents/MacOS/tiny-assets'), [], {
    env: { ...process.env, TINY_ASSETS_DATA: profile }, stdio: 'inherit', timeout: 15000, killSignal: 'SIGKILL',
  });
} finally {
  spawnSync('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister', ['-u', app]);
  rmSync(app, { recursive:true, force:true });
  rmSync(profile, { recursive:true, force:true });
}
