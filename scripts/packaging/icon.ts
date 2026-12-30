import fs from 'node:fs/promises';
import path from 'node:path';
import sharp from 'sharp';
import { APP_NAME } from '../../src/shared/app.ts';

const root = path.resolve(import.meta.dirname, '../..');

export async function buildIcon(destination: string): Promise<string> {
  const source = path.join(root, 'src/renderer/assets/dino-blood.png');
  if (!await fs.access(source).then(() => true, () => false)) throw new Error(`Thiếu artwork dino-blood.png cho ${APP_NAME}.`);
  // Keep the menu bar and in-app mascot transparent. Only the Dock gets a tile.
  const tile = Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024">
    <rect x="100" y="100" width="824" height="824" rx="186" fill="#5A2236"/>
  </svg>`);
  const head = await sharp(source).resize(828, 828).png().toBuffer();
  const artwork = await sharp(tile).composite([{ input: head, gravity: 'center' }]).png().toBuffer();
  const representations = [
    ['icp4', 16], ['ic11', 32], ['icp5', 32], ['ic12', 64], ['ic07', 128],
    ['ic13', 256], ['ic08', 256], ['ic14', 512], ['ic09', 512], ['ic10', 1024],
  ] as const;
  const chunks = await Promise.all(representations.map(async ([type, size]) => {
    const png = await sharp(artwork).resize(size, size, { fit: 'contain', background: { r: 0, g: 0, b: 0, alpha: 0 } }).ensureAlpha().png().toBuffer();
    const header = Buffer.alloc(8);
    header.write(type, 0, 4, 'ascii');
    header.writeUInt32BE(png.length + 8, 4);
    return Buffer.concat([header, png]);
  }));
  const header = Buffer.alloc(8);
  header.write('icns', 0, 4, 'ascii');
  header.writeUInt32BE(8 + chunks.reduce((total, chunk) => total + chunk.length, 0), 4);
  await fs.writeFile(destination, Buffer.concat([header, ...chunks]));
  return destination;
}
