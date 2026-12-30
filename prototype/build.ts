import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

process.chdir(import.meta.dirname);
const lib = '../node_modules/@img/sharp-libvips-darwin-arm64/lib';
const vips = readdirSync(lib).find(name => /^libvips-cpp\.[\d.]+\.dylib$/.test(name));
if (!vips) throw new Error('Run pnpm install --frozen-lockfile on Apple Silicon first.');
mkdirSync('bin/lib', { recursive: true });
copyFileSync('../src/renderer/assets/dino.png', 'bin/dino.png');
const dylib = join('bin/lib', vips);
copyFileSync(join(lib, vips), dylib);
execFileSync('blood', ['build', '--emit', 'staticlib', '--emit-header', 'bin/tiny.h', '-o', 'bin/tiny.a'], { stdio: 'inherit' });
execFileSync('xcrun', ['clang', '-O2', '-Wall', '-fblocks', '-Ibin', 'bridge.c', 'native.m', 'bin/tiny.a',
  dylib, '-Wl,-rpath,@loader_path/lib', '-framework', 'AppKit', '-framework', 'Foundation', '-o', 'bin/tiny-assets'], { stdio: 'inherit' });
