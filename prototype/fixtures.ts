import { join } from 'node:path';
import sharp from 'sharp';

export const width = 960, height = 640;

export async function fixtures(dir: string) {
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
