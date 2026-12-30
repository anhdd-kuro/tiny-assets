import { fixtures, width, height } from './fixtures.ts';
// Run from the repository root with node prototype/benchmark.ts (macOS).
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, extname, join, resolve } from 'node:path';
import { build } from 'esbuild';
import sharp from 'sharp';
import { createRequire } from 'node:module';

const root = resolve(import.meta.dirname, '..');
const binary = join(import.meta.dirname, process.argv.includes('--rust') ? 'bin/rust' : 'bin', 'Tiny Assets.app/Contents/MacOS/tiny-assets');
const dir = await mkdtemp(join(tmpdir(), 'tiny-assets-'));
const env = { ...process.env, TINY_ASSETS_DATA: join(dir, 'profile'), NODE_PATH: join(root, 'node_modules') };
const output = join(dir, 'candidate');
function measure(label: string, command: string, args: string[]) {
  const start = performance.now();
  const run = spawnSync('/usr/bin/time', ['-l', command, ...args], {
    timeout: 90000, encoding: 'utf8', env,
  });
  const ms = performance.now() - start;
  if (run.error) throw run.error;
  assert.equal(run.status, 0, run.stderr + run.stdout);
  const rss = run.stderr.match(/(\d+)\s+maximum resident set size/);
  assert(rss, run.stderr);
  console.log(label, Math.round(ms), 'ms, peak RSS', (Number(rss[1]) / 2 ** 20).toFixed(1), 'MiB');
}

async function compare(input: Buffer, output: string) {
  const bytes = await readFile(output);
  const expected = await sharp(input).metadata();
  const actual = await sharp(bytes).metadata();
  assert.equal(actual.format, expected.format);
  assert.equal(actual.width, width);
  assert.equal(actual.height, height);
  const original = await sharp(input).ensureAlpha().raw().toBuffer();
  const result = await sharp(bytes).ensureAlpha().raw().toBuffer();
  assert.equal(original.length, result.length);
  let sum = 0;
  for (let i = 0; i < original.length; i++) sum += (original[i] - result[i]) ** 2;
  return { bytes: bytes.length, rgbaRMSE: Math.sqrt(sum / original.length).toFixed(3) };
}

try {
  // Compile before measuring to avoid charging the TypeScript loader to sharp.
  const electron = process.argv.includes('--electron');
  const worker = join(dir, 'sharp.cjs');
  await build({
    stdin: { contents: `
      import { compressFile } from './src/main/features/compression/compressor.ts';
      const app = process.versions.electron && require('electron').app;
      (async () => {
        if (app) {
          app.setPath('userData', __dirname);
          app.dock?.hide();
          await app.whenReady();
        }
        for (const file of process.argv.slice(2)) await compressFile(file, { quality: 80 });
        if (app) app.exit(0);
      })().catch(error => { console.error(error); if (app) app.exit(1); else process.exitCode = 1; });
    `, resolveDir: root },
    bundle: true, platform: 'node', external: ['sharp', 'electron'], outfile: worker,
  });
  await mkdir(output);
  const inputs = await fixtures(dir);
  const args = ['--quality', '80', '--output', output, ...inputs];
  const originals = await Promise.all(inputs.map(file => readFile(file)));
  const baselineOnly = process.argv.includes('--baseline');
  const first = process.argv.includes('--blood-first') && !baselineOnly;
  if (first) measure(process.argv.includes('--rust') ? 'Rust + libvips' : 'Blood + libvips', binary, args);
  if (electron) measure('Electron main + sharp', createRequire(import.meta.url)('electron'), [worker, ...inputs]);
  else measure('Node + sharp', process.execPath, [worker, ...inputs]);
  if (!baselineOnly && !first) measure(process.argv.includes('--rust') ? 'Rust + libvips' : 'Blood + libvips', binary, args);
  const rows = [];
  for (const [i, file] of inputs.entries()) {
    assert((await readFile(file)).equals(originals[i]), 'Source modified');
    const ext = extname(file);
    const baseline = await compare(originals[i], file.slice(0, -ext.length) + '-tinified' + ext);
    const candidate = baselineOnly ? null : await compare(originals[i], join(output, basename(file, ext) + '-tinified' + ext));
    if (candidate) {
      const reference = await readFile(file.slice(0, -ext.length) + '-tinified' + ext);
      assert(reference.equals(await readFile(join(output, basename(file, ext) + '-tinified' + ext))), 'Encoder outputs differ for ' + ext);
    }
    rows.push({ ext, input: originals[i].length, sharpBytes: baseline.bytes, sharpRMSE: baseline.rgbaRMSE,
      nativeBytes: candidate?.bytes, nativeRMSE: candidate?.rgbaRMSE });
  }
  console.table(rows);
  if (!baselineOnly) {
    const sentinel = join(output, basename(inputs[0], '.png') + '-tinified.png');
    await writeFile(sentinel, 'keep me');
    const before = await readdir(output);
    execFileSync(binary, ['--output', output, inputs[0]], { env });
    assert.equal(await readFile(sentinel, 'utf8'), 'keep me');
    const extra = (await readdir(output)).filter(name => !before.includes(name));
    assert.equal(extra.length, 1);
    await compare(originals[0], join(output, extra[0]));
    assert((await readFile(inputs[0])).equals(originals[0]));
    console.log('Collision and source preservation passed.');
  }
} finally {
  await rm(dir, { recursive: true, force: true });
}
