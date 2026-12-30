// Isolated AppKit pasteboard and CLI regression checks. No user photos or settings.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtemp, readFile, readdir, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import sharp from 'sharp';

const binary = join(import.meta.dirname, 'bin/tiny-assets');
const dir = await mkdtemp(join(tmpdir(), 'blood-drop-'));
function run(file: string, drop = false, expected = 0) {
  const result = spawnSync(binary, drop ? [] : [file], {
    env: { ...process.env, TINY_ASSETS_QA_DROP: drop ? file : undefined },
    encoding: 'utf8', timeout: 30000,
  });
  if (result.error) throw result.error;
  assert.equal(result.status, expected, result.stdout + result.stderr);
  return result.stdout;
}

try {
  const file = join(dir, 'ảnh thử 日本語.jpeg');
  const bytes = await sharp({ create: { width: 140, height: 90, channels: 3, background: 'red' } })
    .withMetadata({ orientation: 6 }).jpeg({ quality: 99 }).toBuffer();
  await writeFile(file, bytes);
  assert.match(run(file, true), /1 saved/);
  const output = (await readdir(dir)).find(name => name.endsWith('.tiny.jpeg'));
  assert(output);
  const meta = await sharp(join(dir, output)).metadata();
  assert.deepEqual([meta.width, meta.height], [90, 140]);
  assert((await readFile(file)).equals(bytes));
  const link = join(dir, 'link.jpeg');
  await symlink(file, link);
  run(link, false, 2);
  const wrong = join(dir, 'wrong.png');
  await writeFile(wrong, bytes);
  run(wrong, false, 2);
  const bad = join(dir, 'bad.jpg');
  await writeFile(bad, bytes.subarray(0, 20));
  assert.match(run(bad, true, 1), /1 failed/);
  const animated = join(dir, 'animation.webp');
  await sharp(Buffer.concat([Buffer.alloc(300), Buffer.alloc(300, 255)]),
    { raw: { width: 10, height: 20, channels: 3, pageHeight: 10 } }).webp().toFile(animated);
  assert.equal((await sharp(animated).metadata()).pages, 2);
  run(animated, false, 2);
  const small = join(dir, 'small.png');
  await sharp({ create: { width: 1, height: 1, channels: 3, background: 'white' } }).png().toFile(small);
  assert.match(run(small), /skipped/);
  assert.equal((await readdir(dir)).filter(name => name.includes('.tiny.')).length, 1);
  console.log('Passed AppKit drop, EXIF, Unicode, symlink, mismatch, corrupt, animated and skip checks.');
} finally {
  await rm(dir, { recursive: true, force: true });
}
