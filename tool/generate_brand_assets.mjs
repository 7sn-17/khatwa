#!/usr/bin/env node
//
// Khatwa brand-asset generator.
//
// Turns the single source artwork (assets/icon/app_icon.png) into every Android
// slot the app needs. The artwork is used exactly as drawn — it is only scaled,
// never cropped, cut apart or redrawn:
//
//   * legacy launcher icon (square + round) at every density,
//   * adaptive icon foreground (108dp canvas) + a monochrome layer for Android 13
//     themed icons,
//   * the FCM/status-bar notification icon (white silhouette),
//   * the native launch ground (the brand emerald — must match the Flutter
//     launch screen's flat background) and the system-bar tint,
//   * colours.xml + LaunchTheme styles for Android 12 and older.
//
// Dependency-free on purpose: only Node's built-ins (zlib). The CI runner and
// the maintainer's Termux checkout both have Node but not ImageMagick, so this
// stays runnable and reproducible everywhere the project builds.
//
// Usage:
//   node tool/generate_brand_assets.mjs            # write every asset
//   node tool/generate_brand_assets.mjs --preview  # write build/brand-previews
//
// Environment overrides (used by the local test harness):
//   BRAND_SOURCE  source artwork    (default assets/icon/app_icon.png)
//   ANDROID_RES   Android res dir   (default android/app/src/main/res)

import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

const ROOT = process.cwd();
const SOURCE = process.env.BRAND_SOURCE ?? 'assets/icon/app_icon.png';
const RES = process.env.ANDROID_RES ?? 'android/app/src/main/res';
const PREVIEW_DIR = 'build/brand-previews';
const previewOnly = process.argv.includes('--preview');

/* Brand palette — kept in step with lib/core/theme/app_theme.dart. */
// Launch ground: the brand emerald. It MUST stay equal to the flat background
// of `LaunchScreen` (lib/ui/screens/splash/launch_screen.dart) — the
// `KhatwaColors.hero` colour — so the native window hands off to the Flutter
// launch screen with no visible change. A gradient there would read as a
// second screen.
const HERO = '#0E4F45'; // brand emerald hero — the launch ground (day & night)
const BRAND_GREEN = '#2E5E4E'; // notification tint (theme primary)

/* Density buckets: name -> pixels per dp. */
const DENSITY = [
  ['mdpi', 1],
  ['hdpi', 1.5],
  ['xhdpi', 2],
  ['xxhdpi', 3],
  ['xxxhdpi', 4],
];

/* Adaptive layers are a 108dp canvas; the artwork is scaled to 74/108 so its
   own grounded edge falls just outside the visible mask (no seam), and the mark
   itself stays comfortably inside the guaranteed-visible 72dp. */
const ADAPTIVE = 108;
const SAFE = 72 / ADAPTIVE;
const ICON_CONTENT = 74 / ADAPTIVE;

/* ========================================================================== */
/* PNG codec (8-bit, non-interlaced RGB/RGBA, no external deps)               */
/* ========================================================================== */

function paeth(a, b, c) {
  const p = a + b - c;
  const pa = Math.abs(p - a);
  const pb = Math.abs(p - b);
  const pc = Math.abs(p - c);
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

const CRC = (() => {
  const table = new Int32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c;
  }
  return table;
})();

function crc32(buffer) {
  let c = 0xffffffff;
  for (let i = 0; i < buffer.length; i++) {
    c = CRC[(c ^ buffer[i]) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type, data) {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  const typeBuf = Buffer.from(type, 'ascii');
  const body = Buffer.concat([typeBuf, data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body));
  return Buffer.concat([length, body, crc]);
}

function decodePng(file) {
  const b = fs.readFileSync(file);
  if (b.toString('hex', 0, 8) !== '89504e470d0a1a0a') {
    throw new Error(`${file} is not a PNG`);
  }
  let offset = 8;
  let width = 0;
  let height = 0;
  let depth = 0;
  let color = 0;
  const idat = [];
  while (offset < b.length) {
    const length = b.readUInt32BE(offset);
    const type = b.toString('ascii', offset + 4, offset + 8);
    const data = b.subarray(offset + 8, offset + 8 + length);
    if (type === 'IHDR') {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      depth = data[8];
      color = data[9];
      if (data[12] !== 0) throw new Error('interlaced PNG is not supported');
    } else if (type === 'IDAT') {
      idat.push(data);
    } else if (type === 'IEND') {
      break;
    }
    offset += length + 12;
  }
  if (depth !== 8) throw new Error(`bit depth ${depth} is not supported`);
  const bpp = { 0: 1, 2: 3, 4: 2, 6: 4 }[color];
  if (!bpp) throw new Error(`colour type ${color} is not supported`);
  const stride = width * bpp;
  const raw = zlib.inflateSync(Buffer.concat(idat));
  const pixels = Buffer.alloc(width * height * bpp);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)];
    const rowIn = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    const rowOut = pixels.subarray(y * stride, (y + 1) * stride);
    const prev = y > 0 ? pixels.subarray((y - 1) * stride, y * stride) : null;
    for (let x = 0; x < stride; x++) {
      const a = x >= bpp ? rowOut[x - bpp] : 0;
      const up = prev ? prev[x] : 0;
      const left = x >= bpp && prev ? prev[x - bpp] : 0;
      let value = rowIn[x];
      if (filter === 1) value = (value + a) & 0xff;
      else if (filter === 2) value = (value + up) & 0xff;
      else if (filter === 3) value = (value + ((a + up) >> 1)) & 0xff;
      else if (filter === 4) value = (value + paeth(a, up, left)) & 0xff;
      else if (filter !== 0) throw new Error(`bad PNG filter ${filter}`);
      rowOut[x] = value;
    }
  }
  return { width, height, bpp, pixels };
}

function encodePng({ width, height, bpp, pixels }) {
  const color = bpp === 4 ? 6 : 2;
  const stride = width * bpp;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (stride + 1)] = 0;
    pixels.copy(raw, y * (stride + 1) + 1, y * stride, (y + 1) * stride);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = color;
  return Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

/* ========================================================================== */
/* Small image algebra (all in RGBA8)                                         */
/* ========================================================================== */

function toRgba(img) {
  if (img.bpp === 4) return { width: img.width, height: img.height, data: Buffer.from(img.pixels) };
  const { width, height, pixels } = img;
  const data = Buffer.alloc(width * height * 4);
  for (let i = 0; i < width * height; i++) {
    data[i * 4] = pixels[i * 3];
    data[i * 4 + 1] = pixels[i * 3 + 1];
    data[i * 4 + 2] = pixels[i * 3 + 2];
    data[i * 4 + 3] = 255;
  }
  return { width, height, data };
}

/** Area-average resample (RGBA), never aliasing on a downscale. */
function resize(src, width, height) {
  const { width: sw, height: sh, data } = src;
  const out = Buffer.alloc(width * height * 4);
  for (let y = 0; y < height; y++) {
    const y0 = (y * sh) / height;
    const y1 = ((y + 1) * sh) / height;
    for (let x = 0; x < width; x++) {
      const x0 = (x * sw) / width;
      const x1 = ((x + 1) * sw) / width;
      let r = 0;
      let g = 0;
      let b = 0;
      let a = 0;
      let total = 0;
      for (let sy = Math.floor(y0); sy < Math.ceil(y1); sy++) {
        const wy = Math.min(sy + 1, y1) - Math.max(sy, y0);
        for (let sx = Math.floor(x0); sx < Math.ceil(x1); sx++) {
          const wx = Math.min(sx + 1, x1) - Math.max(sx, x0);
          const w = wx * wy;
          const i = (sy * sw + sx) * 4;
          r += data[i] * w;
          g += data[i + 1] * w;
          b += data[i + 2] * w;
          a += data[i + 3] * w;
          total += w;
        }
      }
      const o = (y * width + x) * 4;
      out[o] = Math.round(r / total);
      out[o + 1] = Math.round(g / total);
      out[o + 2] = Math.round(b / total);
      out[o + 3] = Math.round(a / total);
    }
  }
  return { width, height, data: out };
}

/** Draw `art` centred on a square canvas at `content` of it, over `ground`. */
function composeSquare(art, canvas, content, ground) {
  const out = Buffer.alloc(canvas * canvas * 4);
  if (ground) {
    for (let i = 0; i < canvas * canvas; i++) {
      out[i * 4] = ground[0];
      out[i * 4 + 1] = ground[1];
      out[i * 4 + 2] = ground[2];
      out[i * 4 + 3] = 255;
    }
  }
  const inner = Math.round(canvas * content);
  const scaled = resize(art, inner, inner);
  const offset = Math.floor((canvas - inner) / 2);
  for (let y = 0; y < inner; y++) {
    for (let x = 0; x < inner; x++) {
      const s = (y * inner + x) * 4;
      const d = ((y + offset) * canvas + x + offset) * 4;
      const sa = scaled.data[s + 3] / 255;
      const da = out[d + 3] / 255;
      const oa = sa + da * (1 - sa);
      if (oa === 0) continue;
      out[d] = Math.round((scaled.data[s] * sa + out[d] * da * (1 - sa)) / oa);
      out[d + 1] = Math.round((scaled.data[s + 1] * sa + out[d + 1] * da * (1 - sa)) / oa);
      out[d + 2] = Math.round((scaled.data[s + 2] * sa + out[d + 2] * da * (1 - sa)) / oa);
      out[d + 3] = Math.round(oa * 255);
    }
  }
  return { width: canvas, height: canvas, data: out };
}

function maskCircle(img, fraction) {
  const { width, height, data } = img;
  const out = Buffer.from(data);
  const radius = (width * fraction) / 2;
  const centre = width / 2;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const dx = x + 0.5 - centre;
      const dy = y + 0.5 - centre;
      if (Math.hypot(dx, dy) > radius) out[(y * width + x) * 4 + 3] = 0;
    }
  }
  return { width, height, data: out };
}

function roundMask(img) {
  return maskCircle(img, 1);
}

/**
 * The adaptive background colour. The artwork's lower edge is a dark-green
 * wave, so averaging every corner would muddy the colour; sample the light
 * upper band instead (the tone the mark sits on, and what a squircle mask may
 * reveal around the 72dp safe zone).
 */
function sampleGround(img) {
  const { width, height, data } = img;
  const band = Math.max(2, Math.round(height * 0.02));
  const sum = [0, 0, 0];
  let n = 0;
  for (let y = 0; y < band; y++) {
    for (let x = 0; x < width; x++) {
      const i = (y * width + x) * 4;
      sum[0] += data[i];
      sum[1] += data[i + 1];
      sum[2] += data[i + 2];
      n++;
    }
  }
  return sum.map((v) => Math.round(v / n));
}

/** Crop to the non-transparent bounding box. */
function trim(img) {
  const { width, height, data } = img;
  let minx = width;
  let miny = height;
  let maxx = 0;
  let maxy = 0;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      if (data[(y * width + x) * 4 + 3] === 0) continue;
      if (x < minx) minx = x;
      if (x > maxx) maxx = x;
      if (y < miny) miny = y;
      if (y > maxy) maxy = y;
    }
  }
  if (maxx < minx) return { width: 1, height: 1, data: Buffer.alloc(4) };
  const w = maxx - minx + 1;
  const h = maxy - miny + 1;
  const out = Buffer.alloc(w * h * 4);
  for (let y = 0; y < h; y++) {
    data.copy(out, y * w * 4, ((y + miny) * width + minx) * 4, ((y + miny) * width + minx + w) * 4);
  }
  return { width: w, height: h, data: out };
}

/** Fit a trimmed image into a transparent square with edge padding. */
function fitSquare(img, size, pad) {
  const inner = Math.max(1, Math.round(size * (1 - 2 * pad)));
  const trimmed = trim(img);
  const scale = Math.min(inner / trimmed.width, inner / trimmed.height);
  const w = Math.max(1, Math.round(trimmed.width * scale));
  const h = Math.max(1, Math.round(trimmed.height * scale));
  const scaled = resize(trimmed, w, h);
  const out = Buffer.alloc(size * size * 4);
  const ox = Math.floor((size - w) / 2);
  const oy = Math.floor((size - h) / 2);
  for (let y = 0; y < h; y++) {
    scaled.data.copy(out, ((y + oy) * size + ox) * 4, y * w * 4, (y + 1) * w * 4);
  }
  return { width: size, height: size, data: out };
}

/** Recolour the image to a flat colour, keeping its alpha (a silhouette). */
function solidFromAlpha(img, rgb) {
  const { width, height, data } = img;
  const out = Buffer.alloc(width * height * 4);
  for (let i = 0; i < width * height; i++) {
    const o = i * 4;
    out[o] = rgb[0];
    out[o + 1] = rgb[1];
    out[o + 2] = rgb[2];
    out[o + 3] = data[o + 3];
  }
  return { width, height, data: out };
}

/** Punch the enclosed highlight mask out of an image's alpha channel. */
function applyHoles(img, holes) {
  const { width, height, data } = img;
  const out = Buffer.from(data);
  for (let i = 0; i < width * height; i++) {
    if (holes[i]) out[i * 4 + 3] = 0;
  }
  return { width, height, data: out };
}

/** A preview-only helper: flatten transparency onto a solid ground. */
function overGround(img, rgb) {
  const { width, height, data } = img;
  const out = Buffer.alloc(width * height * 4);
  for (let i = 0; i < width * height; i++) {
    const o = i * 4;
    const a = data[o + 3] / 255;
    out[o] = Math.round(data[o] * a + rgb[0] * (1 - a));
    out[o + 1] = Math.round(data[o + 1] * a + rgb[1] * (1 - a));
    out[o + 2] = Math.round(data[o + 2] * a + rgb[2] * (1 - a));
    out[o + 3] = 255;
  }
  return { width, height, data: out };
}

/* ========================================================================== */
/* Emblem extraction — the mark, without the artwork's decorative ground      */
/* ========================================================================== */

function smoothstep(edge0, edge1, value) {
  const t = Math.min(1, Math.max(0, (value - edge0) / (edge1 - edge0)));
  return t * t * (3 - 2 * t);
}

/**
 * How much a pixel looks like the cream ground (or the soft shadow it casts):
 * 1 = background, 0 = ink. The mark's greens and gold all have a dark channel,
 * so "light * and * flat" separates them from the ground's green-grey shadow
 * (which is light but still slightly green) without eating the light page fill.
 */
function bgScore(r, g, b) {
  const min = Math.min(r, g, b);
  const sat = Math.max(r, g, b) - min;
  return Math.min(smoothstep(140, 205, min), 1 - smoothstep(20, 44, sat));
}

/** A pixel the flood fill may cross: clearly ground, never a soft edge. */
function isGround(r, g, b) {
  return bgScore(r, g, b) > 0.5;
}

/**
 * Isolate the central mark (crescent + dome + book + check).
 *
 * The artwork sits on a cream ground with a full-width green wave behind the
 * mark, so a colour threshold alone cannot separate them (the wave and the
 * mark share the same green). Instead the cream ground is flood-filled from
 * the border, then every connected blob that touches the image border (the
 * wave, the top-left arc) is dropped, leaving only the enclosed mark.
 */
function extractEmblem(src) {
  const { width, height, data } = src;
  const total = width * height;
  const ground = new Uint8Array(total);
  const stack = [];
  const visit = (x, y) => {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    const i = y * width + x;
    if (ground[i]) return;
    const o = i * 4;
    if (!isGround(data[o], data[o + 1], data[o + 2])) return;
    ground[i] = 1;
    stack.push(i);
  };
  for (let x = 0; x < width; x++) {
    visit(x, 0);
    visit(x, height - 1);
  }
  for (let y = 0; y < height; y++) {
    visit(0, y);
    visit(width - 1, y);
  }
  while (stack.length) {
    const i = stack.pop();
    const x = i % width;
    const y = (i - x) / width;
    visit(x + 1, y);
    visit(x - 1, y);
    visit(x, y + 1);
    visit(x, y - 1);
  }

  // Label the remaining blobs; keep the enclosed ones (never touching a border).
  const seen = new Uint8Array(total);
  const kept = new Uint8Array(total);
  for (let seed = 0; seed < total; seed++) {
    if (ground[seed] || seen[seed]) continue;
    let touches = false;
    const group = [seed];
    seen[seed] = 1;
    for (let head = 0; head < group.length; head++) {
      const i = group[head];
      const x = i % width;
      const y = (i - x) / width;
      if (x === 0 || y === 0 || x === width - 1 || y === height - 1) touches = true;
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const nx = x + dx;
        const ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
        const k = ny * width + nx;
        if (ground[k] || seen[k]) continue;
        seen[k] = 1;
        group.push(k);
      }
    }
    if (touches) continue;
    for (const i of group) kept[i] = 1;
  }

  // Erode by [ERODE] px so the anti-aliased rim — which still carries a little
  // of the old ground colour — is dropped. That rim is what reads as a grey
  // "trace" once the mark sits on a different background.
  const ERODE = 2;
  const solid = new Uint8Array(total);
  for (let i = 0; i < total; i++) {
    if (!kept[i]) continue;
    const x = i % width;
    const y = (i - x) / width;
    let rim = false;
    for (let dy = -ERODE; dy <= ERODE && !rim; dy++) {
      for (let dx = -ERODE; dx <= ERODE; dx++) {
        const nx = x + dx;
        const ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= width || ny >= height || !kept[ny * width + nx]) {
          rim = true;
          break;
        }
      }
    }
    if (!rim) solid[i] = 1;
  }

  // Rebuild the mark from the eroded shape, feathering the outer edge by how
  // background-like each rim pixel is.
  const out = Buffer.alloc(total * 4);
  for (let i = 0; i < total; i++) {
    if (!solid[i]) continue;
    const x = i % width;
    const y = (i - x) / width;
    let rim = false;
    for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
      const nx = x + dx;
      const ny = y + dy;
      if (nx < 0 || ny < 0 || nx >= width || ny >= height || !solid[ny * width + nx]) {
        rim = true;
        break;
      }
    }
    const o = i * 4;
    out[o] = data[o];
    out[o + 1] = data[o + 1];
    out[o + 2] = data[o + 2];
    out[o + 3] = rim ? Math.round(255 * (1 - bgScore(data[o], data[o + 1], data[o + 2]))) : 255;
  }

  // Light pixels the border flood could not reach are enclosed inside the mark
  // (the white check stroke, the book's page highlights). Turning them into
  // holes keeps the check readable in a single-colour silhouette.
  const holes = new Uint8Array(total);
  for (let i = 0; i < total; i++) {
    if (!solid[i]) continue;
    const o = i * 4;
    if (isGround(out[o], out[o + 1], out[o + 2])) holes[i] = 1;
  }
  return { width, height, data: out, holes };
}

/* ========================================================================== */
/* Writers                                                                    */
/* ========================================================================== */

function writePng(file, img) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, encodePng({ width: img.width, height: img.height, bpp: 4, pixels: img.data }));
}

function write(file, text) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text);
}

/* ========================================================================== */
/* Android resources                                                          */
/* ========================================================================== */

function writeLauncherIcons(source, ground) {
  const rgb = ground;
  for (const [density, scale] of DENSITY) {
    // Legacy (API < 26): the artwork full-bleed, exactly as drawn.
    const legacy = Math.round(48 * scale);
    const square = composeSquare(source, legacy, 1, rgb);
    writePng(`${RES}/mipmap-${density}/ic_launcher.png`, square);
    writePng(`${RES}/mipmap-${density}/ic_launcher_round.png`, roundMask(square));
  }
  for (const [density, scale] of DENSITY) {
    const size = Math.round(ADAPTIVE * scale);
    // Adaptive: the same artwork, scaled only, so the launcher mask crops the
    // canvas — never the logo.
    writePng(
      `${RES}/mipmap-${density}/ic_launcher_foreground.png`,
      composeSquare(source, size, ICON_CONTENT, rgb),
    );
  }
}

function writeAdaptiveXml() {
  const xml = `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
`;
  write(`${RES}/mipmap-anydpi-v26/ic_launcher.xml`, xml);
  write(`${RES}/mipmap-anydpi-v26/ic_launcher_round.xml`, xml);
  // A stale bitmap left by a previous run would shadow the XML on some tools.
  fs.rmSync(`${RES}/mipmap-anydpi-v26/ic_launcher_background.png`, { force: true });
}

function writeNotificationIcon(silhouette) {
  for (const [density, scale] of DENSITY) {
    const size = Math.round(24 * scale);
    writePng(`${RES}/drawable-${density}/ic_notification.png`, fitSquare(silhouette, size, 0.08));
  }
}

function writeColors(rgb) {
  const xml = `<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- Adaptive launcher background, sampled from the artwork's upper band. -->
    <color name="ic_launcher_background">${hex(rgb)}</color>
    <!-- Launch ground: the brand emerald. Must match LaunchScreen's flat
         background (lib/ui/screens/splash/launch_screen.dart) exactly. -->
    <color name="splash_background">${HERO}</color>
    <color name="splash_background_night">${HERO}</color>
    <!-- Status-bar tint the system applies to the notification icon. -->
    <color name="notification_color">${BRAND_GREEN}</color>
</resources>
`;
  write(`${RES}/values/colors.xml`, xml);
}

/** A transparent drawable so Android 12 shows only the launch ground and does
 * not paint an app icon over it. */
function blankDrawable() {
  return `<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <solid android:color="@android:color/transparent" />
</shape>
`;
}

/** The conventional launch-ground drawable, kept equal to the launch theme.
 *
 * Nothing points at it — `LaunchTheme` names the colour directly — but the
 * Flutter template ships this file painting `@android:color/white`, and a white
 * `launch_background` is exactly how the flash this project removed comes back
 * the day a template change (or a human) points the theme at the drawable
 * again. Writing it as the same flat emerald keeps the two definitions from
 * disagreeing; night mode needs no variant, because `splash_background_night`
 * is deliberately the same colour.
 */
function writeLaunchBackground() {
  const xml = `<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="@color/splash_background" />
</layer-list>
`;
  write(`${RES}/drawable/launch_background.xml`, xml);
  write(`${RES}/drawable-v21/launch_background.xml`, xml);
}

function styles({ android12, ground }) {
  // The launch ground is the brand emerald (a dark hero), so the system bars
  // use LIGHT icons — the native frame then hands off seamlessly to the
  // Flutter launch screen's flat emerald background.
  const bars = `        <item name="android:statusBarColor">@color/${ground}</item>
        <item name="android:navigationBarColor">@color/${ground}</item>
        <item name="android:windowLightStatusBar">false</item>
        <item name="android:windowLightNavigationBar">false</item>
`;
  const splash = android12
    ? `        <item name="android:windowSplashScreenBackground">@color/${ground}</item>
        <item name="android:windowSplashScreenAnimatedIcon">@drawable/splash_blank</item>
        <item name="android:windowSplashScreenIconBackgroundColor">@color/${ground}</item>
`
    : '';
  return `<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- The app background, so there is no separate splash screen. -->
    <style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowBackground">@color/${ground}</item>
${bars}${splash}    </style>
    <!-- After the first Flutter frame the app owns the window chrome. -->
    <style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowBackground">?android:colorBackground</item>
    </style>
</resources>
`;
}

function writeSplashResources() {
  write(`${RES}/drawable/splash_blank.xml`, blankDrawable());
  writeLaunchBackground();
  write(`${RES}/values/styles.xml`, styles({ android12: false, ground: 'splash_background' }));
  write(`${RES}/values-night/styles.xml`, styles({ android12: false, ground: 'splash_background_night' }));
  write(`${RES}/values-v31/styles.xml`, styles({ android12: true, ground: 'splash_background' }));
  write(`${RES}/values-night-v31/styles.xml`, styles({ android12: true, ground: 'splash_background_night' }));
}

function hex([r, g, b]) {
  return `#${[r, g, b].map((v) => v.toString(16).padStart(2, '0').toUpperCase()).join('')}`;
}

/* ========================================================================== */
/* Main                                                                       */
/* ========================================================================== */

const source = toRgba(decodePng(SOURCE));
const ground = sampleGround(source);

// The notification small icon is the only derived asset: Android requires a
// flat white shape there. Every launcher/splash asset uses the artwork as-is.
const emblem = extractEmblem(source);
const silhouette = solidFromAlpha(applyHoles(emblem, emblem.holes), [255, 255, 255]);

console.log(`source ${source.width}x${source.height} · ground ${hex(ground)}`);

if (previewOnly) {
  fs.mkdirSync(PREVIEW_DIR, { recursive: true });
  writePng(`${PREVIEW_DIR}/legacy.png`, composeSquare(source, 192, 1, ground));
  writePng(
    `${PREVIEW_DIR}/adaptive.png`,
    maskCircle(composeSquare(source, 432, ICON_CONTENT, ground), SAFE),
  );
  writePng(
    `${PREVIEW_DIR}/notification.png`,
    overGround(fitSquare(silhouette, 192, 0.08), [13, 26, 45]),
  );
  console.log(`previews written to ${PREVIEW_DIR}/`);
  process.exit(0);
}

writeLauncherIcons(source, ground);
writeAdaptiveXml();
writeNotificationIcon(silhouette);
writeColors(ground);
writeSplashResources();
console.log('brand assets written');
