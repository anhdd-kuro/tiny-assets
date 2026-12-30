// Electron GUI benchmark driver. Use the shipped main, preload, renderer and queue.
import { app, dialog, type BrowserWindow } from 'electron';
import { createRequire } from 'node:module';
import { join, isAbsolute } from 'node:path';
import { createInterface } from 'node:readline';
import type { TinyPNG } from '../src/shared/contracts';

const profile = process.env.TA_BENCH_DIR;
if (!profile || !isAbsolute(profile)) throw new Error('An isolated TA_BENCH_DIR is required');
app.setPath('appData', profile);
dialog.showOpenDialog = async () => ({ canceled: false, filePaths: [join(profile, 'input')] });

// Runs in the renderer's main world using only its public preload API.
async function render(compress: boolean) {
  const api = (window as unknown as { tinyPNG: TinyPNG }).tinyPNG;
  const frame = () => new Promise<void>(resolve => requestAnimationFrame(() => resolve()));
  if (!compress) {
    const { settings } = await api.getState();
    if (settings.s3Enabled || settings.watchEnabled || settings.overwrite || settings.notificationsEnabled)
      throw new Error('Unsafe benchmark profile');
    while (!document.querySelector('h1')) await frame();
  } else {
    await new Promise<void>((resolve, reject) => {
      const off = api.onState(state => {
        if (state.jobs.some(job => job.state === 'failed')) {
          off();
          reject(new Error('Electron compression failed'));
        } else if (!state.isProcessing && state.jobs.length === 4 && state.jobs.every(job => job.state === 'completed')) {
          off();
          resolve();
        }
      });
      api.chooseFiles().catch(reject);
    });
    while (document.querySelectorAll('main li').length !== 4 || document.querySelector('main li [role="status"]')) await frame();
  }
  await frame();
  await frame();
}

async function drive(window: BrowserWindow) {
  if (!window.isVisible()) await new Promise<void>(resolve => window.once('show', () => resolve()));
  const run = (compress: boolean) => window.webContents.executeJavaScript(`(${render.toString()})(${compress})`);
  const input = createInterface({ input: process.stdin });
  await run(false);
  console.log('TA_READY');
  for await (const line of input) {
    if (line === 'quit') break;
    if (line === 'go') {
      await run(true);
      console.log('TA_DONE');
    }
  }
  app.quit();
}

app.on('browser-window-created', (_event, window) => {
  window.webContents.once('did-finish-load', () => {
    if (!window.webContents.getURL().endsWith('/renderer/index.html')) return;
    drive(window).catch(error => { console.error(error); app.exit(1); });
  });
});
createRequire(join(process.cwd(), 'package.json'))(join(process.cwd(), 'build/main/index.cjs'));
