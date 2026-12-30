// Isolated AppKit pasteboard and CLI regression checks. No user photos or settings.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, readdir, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import sharp from 'sharp';
import { fixtures } from './fixtures.ts';

const binary = process.env.TINY_ASSETS_QA_BINARY || join(import.meta.dirname, process.argv.includes('--rust') ? 'bin/rust' : 'bin', 'Tiny Assets.app/Contents/MacOS/tiny-assets');
const dir = await mkdtemp(join(tmpdir(), 'blood-drop-'));
function run(file: string, drop = false, expected = 0, args: string[] = []) {
  const result = spawnSync(binary, drop ? [] : [...args, file], {
    env: { ...process.env, TINY_ASSETS_DATA: join(dir, 'profile'), TINY_ASSETS_QA_DROP: drop ? file : undefined },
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
  const output = (await readdir(dir)).find(name => name.endsWith('-tinified.jpeg'));
  assert(output);
  assert.equal((await readdir(dir)).filter(name => name.includes('-tinified')).length, 1);
  const meta = await sharp(join(dir, output)).metadata();
  assert.deepEqual([meta.width, meta.height], [90, 140]);
  assert((await readFile(file)).equals(bytes));
  const link = join(dir, 'link.jpeg');
  await symlink(file, link);
  run(link, false, 1);
  const wrong = join(dir, 'wrong.png');
  await writeFile(wrong, bytes);
  run(wrong, false, 0, ['--overwrite']);
  assert((await readFile(wrong)).equals(bytes));
  assert.equal((await sharp(join(dir, 'wrong-tinified.jpg')).metadata()).format, 'jpeg');
  const bad = join(dir, 'bad.jpg');
  await writeFile(bad, bytes.subarray(0, 20));
  assert.match(run(bad, true, 1), /1 failed/);
  const animated = join(dir, 'animation.webp');
  await sharp(Buffer.concat([Buffer.alloc(300), Buffer.alloc(300, 255)]),
    { raw: { width: 10, height: 20, channels: 3, pageHeight: 10 } }).webp().toFile(animated);
  assert.equal((await sharp(animated).metadata()).pages, 2);
  run(animated, false, 1);
  const small = join(dir, 'small.png');
  await sharp({ create: { width: 1, height: 1, channels: 3, background: 'white' } }).png().toFile(small);
  run(small);
  assert(!(await readdir(dir)).includes('small-tinified.png'));
  const folder = join(dir, 'images');
  const out = join(dir, 'out');
  await mkdir(folder);
  await mkdir(out);
  const png = join(folder, 'alpha.png');
  const source = await sharp({ create: { width: 200, height: 100, channels: 4, background: '#ff000000' } })
    .png({ compressionLevel: 0 }).toBuffer();
  await writeFile(png, source);
  await writeFile(join(folder, '.hidden.png'), source);
  await writeFile(join(folder, 'already-tinified.png'), source);
  await symlink(folder, join(folder, 'loop'));
  run(folder, false, 0, ['--output', out, '--format', 'jpeg', '--resize', 'fit', '--width', '80', '--height', '80']);
  assert.deepEqual(await readdir(out), ['alpha-resized-tinified.jpg']);
  const jpeg = sharp(join(out, 'alpha-resized-tinified.jpg'));
  const { data, info } = await jpeg.raw().toBuffer({ resolveWithObject: true });
  assert.deepEqual([info.width, info.height, info.channels], [80, 40, 3]);
  assert(data.every(value => value >= 250), 'JPEG should flatten transparent pixels onto white');
  for (const [method, height] of [['cover', 50], ['thumb', 50], ['scale', 30]] as const) {
    run(png, false, 0, ['--resize', method, '--width', '60', '--height', '50', '--format', 'webp', '--overwrite']);
    const result = join(folder, 'alpha-resized-tinified.webp');
    const meta = await sharp(await readFile(result)).metadata();
    assert.deepEqual([meta.width, meta.height, meta.format], [60, height, 'webp']);
    await rm(result);
    assert((await readFile(png)).equals(source), 'Format conversion must preserve source');
  }
  run(png, false, 0, ['--resize-percent', '50', '--overwrite']);
  const resized = await sharp(png).metadata();
  assert.deepEqual([resized.width, resized.height], [100, 50]);
  run(png, false, 2, ['--quality', '0']);
  const batch = join(dir, 'batch');
  const profile = join(dir, 'profile');
  await mkdir(batch);
  const seeds = join(dir, 'seeds');
  await mkdir(seeds);
  const [pngSeed] = await fixtures(seeds);
  const sample = await readFile(pngSeed);
  const probe = join(dir, 'mode.png');
  await sharp(sample).resize(240,160).png({ compressionLevel:0 }).toFile(probe);
  const balanced = new Map<string, Buffer>();
  for (const [quality,speedPriority] of [[95,false],[60,false],[80,false],[80,true]] as const) {
    await writeFile(join(profile,'settings.json'), JSON.stringify({ quality, speedPriority }));
    for (const format of ['jpeg','webp','png','avif']) {
      run(probe,false,0,['--format',format,'--output',out]);
      const file = join(out,'mode-tinified.' + (format === 'jpeg' ? 'jpg' : format));
      const bytes = await readFile(file);
      const decoded = await sharp(bytes).raw().toBuffer({ resolveWithObject:true });
      assert.deepEqual([decoded.info.width,decoded.info.height],[240,160]);
      if (format === 'png' && quality === 95)
        assert(decoded.data.equals(await sharp(probe).raw().toBuffer()));
      if (speedPriority) assert(!bytes.equals(balanced.get(format)!), format + ' speed matched balanced');
      else if (quality === 80) balanced.set(format,bytes);
      await rm(file);
    }
  }
  console.log('All four modes decoded in JPEG, PNG, WebP and AVIF');

  for (const name of ['first.png', 'second.png']) await writeFile(join(batch, name), sample);
  const settings = (autoParallel: boolean) => writeFile(join(profile, 'settings.json'),
    JSON.stringify({ autoParallel, notificationsEnabled: false, cornerEnabled: false }));
  await settings(false);
  assert.match(run(batch,true), /2 saved.*peak=1/);
  const reference = await readFile(join(batch,'first-tinified.png'));
  await settings(true);
  const auto = run(batch,true);
  assert.match(auto,/2 saved.*peak=[12]/);
  if (process.env.TINY_ASSETS_EXPECT_PAIR === '1') assert.match(auto, /peak=2/);
  assert((await readFile(join(batch,'first-tinified-1.png'))).equals(reference));
  const large = join(dir, 'large');
  await mkdir(large);
  await sharp({create:{width:3840,height:2160,channels:3,background:'#539cb5'}})
    .jpeg().toFile(join(large,'4k.jpg'));
  await writeFile(join(large,'small.png'),source);
  const serial = run(large,true);
  assert.match(serial,/0 failed.*peak=1/);
  console.log('Auto small files:',auto.trim(),'4K batch:',serial.trim());
  console.log('Passed drop, EXIF, Unicode, symlink, mismatch, corrupt, animated, skip, recursive collection, resize, conversion and overwrite checks.');
} finally {
  await rm(dir, { recursive: true, force: true });
}
