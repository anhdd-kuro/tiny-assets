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
const binary = join(import.meta.dirname, 'bin/Tiny Assets.app/Contents/MacOS/tiny-assets');
const dir = await mkdtemp(join(tmpdir(), 'tiny-assets-'));
const env = { ...process.env, TINY_ASSETS_DATA: join(dir, 'profile'), NODE_PATH: join(root, 'node_modules') };
const output = join(dir, 'candidate');
const width = 960, height = 640;

async function fixtures() {
  const pixels = Buffer.alloc(width * height * 3);
  let seed = 123;
  for (let i = 0; i < pixels.length; i++) {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    const x = Math.floor(i / 3) % width, y = Math.floor(i / (3 * width));
    pixels[i] = ((x + y * (1 + i % 3)) % 210) + (seed >>> 27);
  }
  const image = sharp(pixels, { raw: { width, height, channels: 3 } });
  const files = ['png', 'jpg', 'webp', 'avif'].map(ext => join(dir, 'Ảnh thử.' + ext));
  await image.clone().png({ compressionLevel: 0 }).toFile(files[0]);
  await image.clone().jpeg({ quality: 99 }).toFile(files[1]);
  await image.clone().webp({ lossless: true }).toFile(files[2]);
  await image.clone().avif({ quality: 95, effort: 3 }).toFile(files[3]);
  return files;
}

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
  const inputs = await fixtures();
  const args = ['--quality', '80', '--output', output, ...inputs];
  const originals = await Promise.all(inputs.map(file => readFile(file)));
  const baselineOnly = process.argv.includes('--baseline');
  const first = process.argv.includes('--blood-first') && !baselineOnly;
  if (first) measure('Blood + libvips', binary, args);
  if (electron) measure('Electron main + sharp', createRequire(import.meta.url)('electron'), [worker, ...inputs]);
  else measure('Node + sharp', process.execPath, [worker, ...inputs]);
  if (!baselineOnly && !first) measure('Blood + libvips', binary, args);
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
      bloodBytes: candidate?.bytes, bloodRMSE: candidate?.rgbaRMSE });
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
