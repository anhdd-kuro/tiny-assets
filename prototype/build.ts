import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { APP_NAME, APP_ID, DATA_DIRECTORY } from '../src/shared/app.ts';
import { messages } from '../src/cli/messages.ts';
import { translations } from '../src/shared/locales.ts';
import { DEFAULT_SETTINGS } from '../src/main/features/settings/store.ts';

process.chdir(import.meta.dirname);
for (const locale of Object.keys(messages) as (keyof typeof messages)[]) Object.assign(translations[locale], messages[locale]);
const lib = '../node_modules/@img/sharp-libvips-darwin-arm64/lib';
const vips = readdirSync(lib).find(name => /^libvips-cpp\.[\d.]+\.dylib$/.test(name));
if (!vips) throw new Error('Run pnpm install --frozen-lockfile on Apple Silicon first.');
const qa = process.argv.includes('--qa');
const rust = process.argv.includes('--rust');
const bin = rust ? 'bin/rust' : 'bin';
const archive = rust ? '../rust/target/release/libtiny_assets_core.a' : 'bin/tiny.a';
const app = bin + '/' + APP_NAME + (qa ? ' QA' : '') + '.app';
const contents = app + '/Contents', mac = contents + '/MacOS', resources = contents + '/Resources';
const run = (tool: string, args: string[]) => execFileSync(tool, args, { stdio: 'inherit' });
mkdirSync(bin, { recursive: true });
if (rust) {
  run('cargo', ['build', '--manifest-path', '../rust/Cargo.toml', '--locked', '--release','--target-dir','../rust/target']);
} else run('blood', ['build', '--emit', 'staticlib', '--emit-header', 'bin/tiny.h', '-o', 'bin/tiny.a']);
mkdirSync(mac + '/lib', { recursive: true });
mkdirSync(resources, { recursive: true });
const dylib = join(mac, 'lib', vips);
copyFileSync(join(lib, vips), dylib);
for (const file of ['dino.png', 'dino-blood.png']) copyFileSync(join('../src/renderer/assets', file), join(resources, file));
copyFileSync('../scripts/resources/AppIcon.icns', resources + '/AppIcon.icns');
copyFileSync('../node_modules/@img/sharp-libvips-darwin-arm64/README.md', resources + '/libvips-README.md');
writeFileSync(resources + '/config.json', JSON.stringify({ translations, defaults: { ...DEFAULT_SETTINGS, theme:'classic', cornerMode:'nearby' }, directory: DATA_DIRECTORY }));
if (rust) {
  const metadata = JSON.parse(execFileSync('cargo',['metadata','--manifest-path','../rust/Cargo.toml','--format-version','1','--locked','--offline'],{ encoding:'utf8' }));
  for (const pkg of metadata.packages) {
    if (!pkg.source) continue;
    const source = join(pkg.manifest_path, '..');
    const dest = join(resources, 'licenses', pkg.name + '-' + pkg.version);
    mkdirSync(dest, { recursive:true });
    for (const file of readdirSync(source).filter(f => /^(LICENSE|NOTICE|COPYING)/i.test(f)))
      copyFileSync(join(source,file), join(dest,file));
  }
}
const version = JSON.parse(readFileSync('../package.json','utf8')).version;
writeFileSync(contents + '/Info.plist', `<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>tiny-assets</string>
<key>CFBundleName</key><string>${APP_NAME}</string>
<key>CFBundleIdentifier</key><string>${APP_ID}${qa ? (rust ? '.rust.qa' : '.blood.qa') : ''}</string>
<key>CFBundleVersion</key><string>${version}</string>
<key>CFBundleShortVersionString</key><string>${version}</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>`);
run('xcrun', ['clang', '-O2', '-Wall', '-Werror', '-fblocks', '-fobjc-arc', rust ? '-I../rust/include' : '-Ibin', 'vips.c', 'files.m', 'services.m', 'corner.m',
  ...(qa ? ['-DTA_UI_TEST','test-ui.m'] : []), 'native.m', 'settings.m', 'app.m', archive, '-Wl,-dead_strip', dylib, '-Wl,-rpath,@loader_path/lib',
  '-framework','QuartzCore','-framework','AppKit','-framework','Foundation','-framework','Security','-framework','UserNotifications','-lcurl','-o', mac + '/tiny-assets']);
run('codesign', ['--force','--deep','--sign','-',app]);
run('codesign', ['--verify','--strict','--deep',app]);
