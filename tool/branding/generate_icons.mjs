#!/usr/bin/env node
// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Regenerates every platform app icon from a single piece of artwork plus the
// palette in brand.json, and re-syncs the Android/web chrome colours that have
// to repeat the brand background outside of Dart.
//
//   cd tool/branding && npm install && npm run icons
//
// Artwork source, highest priority first:
//   1. app_icon_mascot.png  — square, transparent; drop one in to replace the
//                             logo without touching any vector. This is the
//                             current master: the 2026 mascot was supplied as
//                             raster only, so there is no vector of it.
//   2. app_icon_mascot.svg  — vector master, if one is ever drawn. Nothing
//                             ships one today; the slot stays wired up so a
//                             future vector needs no code change.
//
// The artwork is mascot-only on transparency; this script owns the background,
// the per-platform padding, and the platform-specific shaping rules (iOS must
// be opaque, Android adaptive foregrounds must sit inside the 66% safe zone,
// maskable web icons inside the 80% circle, macOS inside a squircle, Windows
// as one multi-size .ico).
//
// Icons are committed, so CI never runs this — it is a local authoring tool.
import sharp from 'sharp';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '../..');
const p = (...parts) => path.join(ROOT, ...parts);

const brand = JSON.parse(fs.readFileSync(path.join(HERE, 'brand.json'), 'utf8'));
const BG = brand.blush;

// Master render size. Everything is downscaled from this one raster so SVG and
// PNG sources go through an identical path.
const MASTER = 1024;

// Fraction of the final canvas the mascot's (square, tight-cropped) box spans.
// These are the platform safe zones — see the header note.
const VARIANTS = {
  fullbleed: { bg: BG, content: 0.78 },
  maskable: { bg: BG, content: 0.56 },
  adaptiveFg: { bg: null, content: 0.61 },
  macos: { bg: BG, content: 0.645, squircle: true },
  // Android 13+ themed icons: a flat silhouette the launcher tints itself, so
  // it must be a single opaque colour on transparency — not the full-colour
  // artwork. Same safe zone as the adaptive foreground.
  monochrome: { bg: null, content: 0.61, silhouette: true },
};

function resolveSource() {
  const png = path.join(HERE, 'app_icon_mascot.png');
  const svg = path.join(HERE, 'app_icon_mascot.svg');
  if (fs.existsSync(png)) return { file: png, kind: 'png' };
  if (fs.existsSync(svg)) return { file: svg, kind: 'svg' };
  throw new Error('No app_icon_mascot.png or app_icon_mascot.svg in tool/branding.');
}

async function buildMaster() {
  const src = resolveSource();
  console.log(`artwork: ${path.relative(ROOT, src.file)}`);
  return sharp(src.file, { density: 600 })
    .resize(MASTER, MASTER, {
      fit: 'contain',
      background: { r: 0, g: 0, b: 0, alpha: 0 },
    })
    .png()
    .toBuffer();
}

function squircleCanvas(size) {
  // macOS Big Sur proportions: art sits in a rounded square inset from the
  // canvas, which is what gives macOS icons their consistent optical size.
  const inset = Math.round((size * 52) / 512);
  const side = size - inset * 2;
  const r = Math.round((size * 92) / 512);
  return Buffer.from(
    `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}">` +
      `<rect x="${inset}" y="${inset}" width="${side}" height="${side}" ` +
      `rx="${r}" ry="${r}" fill="${BG}"/></svg>`,
  );
}

async function render(master, size, variantName, dest, { opaque = false } = {}) {
  const v = VARIANTS[variantName];
  const inner = Math.max(1, Math.round(size * v.content));
  let art = await sharp(master).resize(inner, inner).png().toBuffer();

  if (v.silhouette) {
    // Flatten the artwork to a solid shape: 'dest-in' keeps the black square
    // only where the artwork is opaque, so the result is the mascot's outline
    // in one colour with its transparency intact.
    art = await sharp({
      create: { width: inner, height: inner, channels: 4, background: '#000000' },
    })
      .composite([{ input: art, blend: 'dest-in' }])
      .png()
      .toBuffer();
  }

  let base;
  if (v.squircle) {
    base = sharp(squircleCanvas(size));
  } else {
    base = sharp({
      create: {
        width: size,
        height: size,
        channels: 4,
        background: v.bg ?? { r: 0, g: 0, b: 0, alpha: 0 },
      },
    });
  }

  const composited = await base
    .composite([{ input: art, gravity: 'center' }])
    .png()
    .toBuffer();

  // Flatten in a second pass, not chained onto the composite above: sharp
  // applies flatten *before* composite in its fixed pipeline order, so chaining
  // would flatten the bare background and then layer the transparent art back
  // on top, leaving the alpha channel in place. The App Store rejects iOS icons
  // that have one, so this has to actually take effect.
  let out = sharp(composited);
  if (opaque) out = out.flatten({ background: BG }).removeAlpha();

  fs.mkdirSync(path.dirname(dest), { recursive: true });
  await out.png().toFile(dest);
}

// An .ico is a directory of images. Laid out the way Windows' own tools
// write one, because that is the layout nothing has to be lenient about:
// every size below 256 is a 32-bit BGRA bitmap (a BITMAPINFOHEADER whose
// height counts the colour rows AND the 1-bit mask rows after them, stored
// bottom-up), and 256 is a PNG with an alpha channel — the one size whose
// width does not fit the directory's single byte, written there as 0.
// All-PNG is smaller and modern shells read it, but rc.exe and the shell's
// small-icon path have both, at various times, not.
async function renderIco(master, sizes, variantName, dest) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'lb-ico-'));
  const images = [];
  for (const size of sizes) {
    const file = path.join(tmp, `${size}.png`);
    await render(master, size, variantName, file, { opaque: true });
    const rgba = sharp(file).ensureAlpha();
    if (size >= 256) {
      images.push({ size, data: await rgba.png().toBuffer() });
      continue;
    }
    const pixels = await rgba.raw().toBuffer();
    const head = Buffer.alloc(40);
    head.writeUInt32LE(40, 0); // biSize
    head.writeInt32LE(size, 4); // biWidth
    head.writeInt32LE(size * 2, 8); // biHeight: colour rows + mask rows
    head.writeUInt16LE(1, 12); // biPlanes
    head.writeUInt16LE(32, 14); // biBitCount
    const colour = Buffer.alloc(size * size * 4);
    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        const from = (y * size + x) * 4;
        const to = ((size - 1 - y) * size + x) * 4;
        colour[to] = pixels[from + 2]; // B
        colour[to + 1] = pixels[from + 1]; // G
        colour[to + 2] = pixels[from]; // R
        colour[to + 3] = pixels[from + 3]; // A
      }
    }
    // The mask: one bit per pixel, rows padded to 32 bits, all zero (opaque
    // — the alpha channel above is what a 32-bit icon is drawn from).
    const mask = Buffer.alloc((Math.ceil(size / 32) * 4) * size);
    images.push({ size, data: Buffer.concat([head, colour, mask]) });
  }
  fs.rmSync(tmp, { recursive: true });

  const header = Buffer.alloc(6);
  header.writeUInt16LE(0, 0); // reserved
  header.writeUInt16LE(1, 2); // type: icon
  header.writeUInt16LE(images.length, 4);
  const entries = [];
  let offset = 6 + 16 * images.length;
  for (const { size, data } of images) {
    const entry = Buffer.alloc(16);
    entry.writeUInt8(size >= 256 ? 0 : size, 0); // width
    entry.writeUInt8(size >= 256 ? 0 : size, 1); // height
    entry.writeUInt8(0, 2); // palette size: none
    entry.writeUInt8(0, 3); // reserved
    entry.writeUInt16LE(1, 4); // colour planes
    entry.writeUInt16LE(32, 6); // bits per pixel
    entry.writeUInt32LE(data.length, 8);
    entry.writeUInt32LE(offset, 12);
    offset += data.length;
    entries.push(entry);
  }
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.writeFileSync(dest, Buffer.concat([header, ...entries, ...images.map((x) => x.data)]));
}

// --- Platform size tables -------------------------------------------------

const IOS_DIR = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
const IOS = {
  'Icon-App-20x20@1x.png': 20, 'Icon-App-20x20@2x.png': 40, 'Icon-App-20x20@3x.png': 60,
  'Icon-App-29x29@1x.png': 29, 'Icon-App-29x29@2x.png': 58, 'Icon-App-29x29@3x.png': 87,
  'Icon-App-40x40@1x.png': 40, 'Icon-App-40x40@2x.png': 80, 'Icon-App-40x40@3x.png': 120,
  'Icon-App-60x60@2x.png': 120, 'Icon-App-60x60@3x.png': 180,
  'Icon-App-76x76@1x.png': 76, 'Icon-App-76x76@2x.png': 152,
  'Icon-App-83.5x83.5@2x.png': 167, 'Icon-App-1024x1024@1x.png': 1024,
};

const MAC_DIR = 'macos/Runner/Assets.xcassets/AppIcon.appiconset';
const MAC = [16, 32, 64, 128, 256, 512, 1024];

// GTK has no asset catalogue and no manifest: linux/CMakeLists.txt copies this
// directory into the bundle verbatim and linux/my_application.cc hands the
// files to gtk_window_set_default_icon_list() by name, so the file names below
// ARE the contract. Change one and change it there too — the loader logs a
// debug line and carries on with a generic window icon, which is a silent
// failure everywhere except a terminal with G_MESSAGES_DEBUG set.
//
// These are the freedesktop hicolor sizes, and the list is deliberately longer
// than the other platforms': a Linux desktop draws the same icon at 16px in a
// window list and much larger in an alt-tab overlay, picking per surface from
// whatever the app offers. Supplying only a large one leaves the WM to
// downscale it itself, which is where the muddy 16px icon in a taskbar comes
// from.
//
// The two ends of the range serve different consumers. GDK's X11 backend drops
// anything over 128px when it writes _NET_WM_ICON, so 256 exists purely for
// the hicolor theme that scripts/install-linux-desktop-entry.sh populates,
// where a GNOME overview does ask for it. 512 is left out: nothing on a
// desktop asks for one, and it is a quarter-megabyte in a directory that ships
// inside every Linux build.
const LINUX_DIR = 'linux/resources';
const LINUX = [16, 24, 32, 48, 64, 128, 256];

// Windows wants one .ico holding every size the shell draws: 16 in a title
// bar, 24-48 on the taskbar and in Explorer's lists, 256 in its large-icon
// views. windows/runner/Runner.rc names this file as IDI_APP_ICON, and the
// window class in win32_window.cpp loads it from there, so the one file is
// the executable's icon and the window's.
const WINDOWS_ICO = 'windows/runner/resources/app_icon.ico';
const WINDOWS = [16, 24, 32, 48, 64, 128, 256];

const ANDROID_RES = 'android/app/src/main/res';
// Legacy launcher icons are in dp-scaled buckets; adaptive foregrounds are the
// same buckets at 108dp instead of 48dp.
const ANDROID = {
  'mipmap-mdpi': { legacy: 48, fg: 108 },
  'mipmap-hdpi': { legacy: 72, fg: 162 },
  'mipmap-xhdpi': { legacy: 96, fg: 216 },
  'mipmap-xxhdpi': { legacy: 144, fg: 324 },
  'mipmap-xxxhdpi': { legacy: 192, fg: 432 },
};

// --- Chrome colours that live outside Dart --------------------------------

function writeAndroidBackground() {
  const dest = p(ANDROID_RES, 'values/ic_launcher_background.xml');
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.writeFileSync(
    dest,
    '<?xml version="1.0" encoding="utf-8"?>\n' +
      '<!-- Generated by tool/branding/generate_icons.mjs from brand.json. -->\n' +
      '<resources>\n' +
      `    <color name="ic_launcher_background">${BG}</color>\n` +
      '</resources>\n',
  );
  console.log('synced android ic_launcher_background.xml');
}

function syncWebManifest() {
  const dest = p('web/manifest.json');
  const manifest = JSON.parse(fs.readFileSync(dest, 'utf8'));
  manifest.background_color = BG;
  manifest.theme_color = BG;
  fs.writeFileSync(dest, `${JSON.stringify(manifest, null, 4)}\n`);
  console.log('synced web/manifest.json colours');
}

// --- Main -----------------------------------------------------------------

async function main() {
  const master = await buildMaster();
  const jobs = [];

  for (const [file, size] of Object.entries(IOS)) {
    jobs.push(render(master, size, 'fullbleed', p(IOS_DIR, file), { opaque: true }));
  }
  for (const size of MAC) {
    jobs.push(render(master, size, 'macos', p(MAC_DIR, `app_icon_${size}.png`)));
  }
  // Flattened like iOS, for a different reason: GTK composites the window icon
  // against whatever the compositor draws behind an alt-tab overlay, and a
  // stray alpha edge from the downscale shows up there as a halo. The fullbleed
  // variant already paints the brand ground across the whole square, so nothing
  // is lost by dropping the channel.
  for (const size of LINUX) {
    jobs.push(render(master, size, 'fullbleed', p(LINUX_DIR, `app_icon_${size}.png`), { opaque: true }));
  }
  for (const [bucket, { legacy, fg }] of Object.entries(ANDROID)) {
    jobs.push(render(master, legacy, 'fullbleed', p(ANDROID_RES, bucket, 'ic_launcher.png')));
    jobs.push(render(master, fg, 'adaptiveFg', p(ANDROID_RES, bucket, 'ic_launcher_foreground.png')));
    jobs.push(render(master, fg, 'monochrome', p(ANDROID_RES, bucket, 'ic_launcher_monochrome.png')));
  }
  // Flattened like Linux, and for its reason: the taskbar composites the icon
  // over whatever accent colour the user picked.
  jobs.push(renderIco(master, WINDOWS, 'fullbleed', p(WINDOWS_ICO)));
  jobs.push(render(master, 192, 'fullbleed', p('web/icons/Icon-192.png')));
  jobs.push(render(master, 512, 'fullbleed', p('web/icons/Icon-512.png')));
  jobs.push(render(master, 192, 'maskable', p('web/icons/Icon-maskable-192.png')));
  jobs.push(render(master, 512, 'maskable', p('web/icons/Icon-maskable-512.png')));
  jobs.push(render(master, 32, 'fullbleed', p('web/favicon.png'), { opaque: true }));
  // Human-readable reference copy of the current icon.
  jobs.push(render(master, 1024, 'fullbleed', path.join(HERE, 'app_icon_preview.png'), { opaque: true }));

  await Promise.all(jobs);
  console.log(`rendered ${jobs.length} icon files`);

  writeAndroidBackground();
  syncWebManifest();
  console.log('\nDone. Remember to run `flutter test` — brand_test.dart checks');
  console.log('lib/core/theme.dart still matches brand.json.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
