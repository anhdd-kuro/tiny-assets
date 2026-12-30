import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { APP_NAME, APP_ID, DATA_DIRECTORY } from '../src/shared/app.ts';
import { buildIcon } from '../scripts/packaging/icon.ts';
import { messages } from '../src/cli/messages.ts';
import { translations } from '../src/shared/locales.ts';
import { DEFAULT_SETTINGS } from '../src/main/features/settings/store.ts';

if (process.platform !== 'darwin' || process.arch !== 'arm64') throw new Error('Build Tiny Assets on Apple Silicon.');
process.chdir(import.meta.dirname);
const rust = process.argv.includes('--rust');
const minimum = '15.0';
for (const locale of Object.keys(messages) as (keyof typeof messages)[]) Object.assign(translations[locale], messages[locale]);
const lib = '../node_modules/@img/sharp-libvips-darwin-arm64/lib';
const vips = readdirSync(lib).find(name => /^libvips-cpp\.[\d.]+\.dylib$/.test(name));
if (!vips) throw new Error('Run pnpm install --frozen-lockfile on Apple Silicon first.');
const qa = process.argv.includes('--qa');
const bin = rust ? 'bin/rust' : 'bin';
const archive = rust ? '../rust/target/release/libtiny_assets_core.a' : 'bin/tiny.a';
const app = bin + '/' + APP_NAME + (qa ? ' QA' : '') + '.app';
const contents = app + '/Contents', mac = contents + '/MacOS', resources = contents + '/Resources';
const run = (tool: string, args: string[]) => execFileSync(tool, args, { stdio: 'inherit' });
mkdirSync(bin, { recursive: true });
if (rust) {
  run('cargo', ['build', '--manifest-path', '../rust/Cargo.toml', '--locked', '--release','--target-dir','../rust/target']);
} else {
  process.env.BLOOD_CPU = "generic";
  if (!execFileSync('blood', ['--version'], { encoding: 'utf8' }).startsWith('blood 0.0.27 ')) {
    throw new Error('Use the Blood 0.0.27 toolchain.');
  }
  run('blood', ['build', '--emit', 'staticlib', '--emit-header', 'bin/tiny.h', '-o', 'bin/tiny.a']);
}
rmSync(app, { recursive: true, force: true });
mkdirSync(mac + '/lib', { recursive: true });
mkdirSync(resources, { recursive: true });
const dylib = join(mac, 'lib', vips);
copyFileSync(join(lib, vips), dylib);
copyFileSync('../src/renderer/assets/dino-blood.png', join(resources, 'dino-blood.png'));
await buildIcon(resources + '/AppIcon.icns');
const licenses = join(resources, 'licenses');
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
} else {
  const toolchain = dirname(realpathSync(execFileSync('which', ['blood'], { encoding: 'utf8' }).trim()));
  mkdirSync(join(licenses, 'blood'), { recursive: true });
  for (const name of ['LICENSE', 'THIRD-PARTY-NOTICES.md', 'UNICODE-LICENSE.txt']) {
    copyFileSync(join(toolchain, name), join(licenses, 'blood', name));
  }
}
mkdirSync(join(licenses, 'libvips'), { recursive: true });
for (const name of ['README.md', 'versions.json', 'package.json']) {
  copyFileSync(join(lib, '..', name), join(licenses, 'libvips', name));
}
writeFileSync(resources + '/config.json', JSON.stringify({ translations, defaults: { ...DEFAULT_SETTINGS, theme:'blood', backgroundStyle:'solid', cornerMode:'nearby', autoParallel:true, speedPriority:false }, directory: DATA_DIRECTORY }));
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
<key>LSMinimumSystemVersion</key><string>${minimum}</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>ja</string><string>vi</string></array>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>`);
run('xcrun', ['clang', '-arch', 'arm64', `-mmacosx-version-min=${minimum}`, '-O2', '-Wall', '-Werror', '-fblocks', '-fobjc-arc', rust ? '-I../rust/include' : '-Ibin', 'vips.c', 'files.m', 'services.m', 'corner.m',
  ...(qa ? ['-DTA_UI_TEST','test-ui.m'] : []), 'native.m', 'settings.m', 'app.m', archive, ...(rust ? ['-Wl,-dead_strip'] : []), dylib, '-Wl,-rpath,@loader_path/lib',
  '-framework','QuartzCore','-framework','AppKit','-framework','Foundation','-framework','Security','-framework','UserNotifications','-lcurl','-o', mac + '/tiny-assets']);
for (const file of [dylib, join(mac, 'tiny-assets')]) {
  const build = execFileSync('xcrun', ['vtool', '-show-build', file], { encoding: 'utf8' });
  const version = build.match(/minos\s+(\d+\.\d+)/)?.[1];
  if (!version || Number(version) > Number(minimum)) throw new Error(`Unexpected deployment target for ${file}: ${version}`);
}
run('codesign', ['--force','--sign','-',dylib]);
run('codesign', ['--force','--sign','-',app]);
run('codesign', ['--verify','--strict','--deep',app]);

if (!qa && process.argv.includes('--dist')) {
  const target = join(rust ? '../dist/rust' : '../dist', `${APP_NAME}.app`);
  mkdirSync(dirname(target), { recursive: true });
  rmSync(target, { recursive: true, force: true });
  run('ditto', [app, target]);
  run('codesign', ['--verify','--strict','--deep',target]);
}
