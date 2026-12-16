#!/usr/bin/env node
// Builds the QCF layout pack: one JSON per printed page (lines -> words), the
// glyph stream in the QCF v2 encoding, the plain Uthmani text for search/copy,
// and the surah-header / basmala lines the printed page has.
//
// Data comes from the public Quran.com API v4 (no key). The pack is COMMITTED and
// validated offline, never regenerated in CI: 604 network calls in a build is a
// flaky build.
//
// IMPORTANT: `verses/by_page` straddles verses — a verse can be *served* on one
// page while its words say `v2_page` for the other (5:77: served by by_page/121,
// v2_page=120). So every word is grouped by its **own** `v2_page`/`line_v2`,
// deduplicated, and only then bucketed into pages. Grouping by the requested page
// would silently drop or duplicate a handful of words.
//
// Usage:  node tool/build_qcf_pack.mjs [--out assets/qcf] [--oracle path]
//                                     [--cache dir] [--refresh]
// Exit code is non-zero if any invariant fails; a wrong pack can never ship.

import { createHash } from 'node:crypto';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const API = 'https://api.quran.com/api/v4';
const PAGE_COUNT = 604;
const AYAH_COUNT = 6236;
const HEADER_LINES = 114;
const BASMALA_LINES = 112; // all surahs but Al-Fatiha (its basmala is 1:1) and
// At-Tawbah (none): 114 - 2.
const NON_WORD_LINES = HEADER_LINES + BASMALA_LINES; // 226
const EXPECTED_WORDS = 83665; // words + verse-end markers, measured from the API

const args = process.argv.slice(2);
const arg = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback;
};
const OUT = path.resolve(arg('--out', 'assets/qcf'));
const ORACLE = arg('--oracle', '');
const CACHE = path.resolve(
  arg('--cache', path.join(os.tmpdir(), 'khatwa-qcf-api-cache')),
);
const REFRESH = args.includes('--refresh');

const linesOf = (page) => (page <= 2 ? 8 : 15);
const pad3 = (n) => String(n).padStart(3, '0');

function fail(msg) {
  console.error(`\n✗ ${msg}`);
  process.exitCode = 1;
  throw new Error(msg);
}

async function fetchPage(page) {
  const cached = path.join(CACHE, `page-${pad3(page)}.json`);
  if (!REFRESH && existsSync(cached)) {
    const j = JSON.parse(await readFile(cached, 'utf8'));
    if (Array.isArray(j.verses)) return j.verses;
  }
  const url =
    `${API}/verses/by_page/${page}?words=true` +
    '&word_fields=text_uthmani,code_v2,line_number,line_v2,v2_page,char_type_name,position' +
    '&per_page=300&mushaf=2';
  for (let attempt = 1; attempt <= 4; attempt++) {
    try {
      const r = await fetch(url);
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      const j = await r.json();
      if (!Array.isArray(j.verses)) throw new Error('no verses');
      await mkdir(CACHE, { recursive: true });
      await writeFile(cached, JSON.stringify(j));
      return j.verses;
    } catch (e) {
      if (attempt === 4) throw e;
      await new Promise((res) => setTimeout(res, 400 * attempt));
    }
  }
}

async function pool(items, n, fn) {
  const out = new Array(items.length);
  let i = 0;
  await Promise.all(
    Array.from({ length: n }, async () => {
      while (i < items.length) {
        const k = i++;
        out[k] = await fn(items[k], k);
        if ((k + 1) % 100 === 0) console.error(`  …${k + 1}/${items.length}`);
      }
    }),
  );
  return out;
}

// ---- 1. fetch ----------------------------------------------------------------
console.error('== fetching 604 pages (cached locally after the first run) ==');
const raw = await pool(
  Array.from({ length: PAGE_COUNT }, (_, k) => k + 1),
  6,
  fetchPage,
);

// ---- 2. every word, deduplicated, grouped by ITS OWN page and line -----------
console.error('== grouping words by v2_page / line_v2 ==');
const byKey = new Map(); // dedupe key -> word
for (const verses of raw) {
  for (const v of verses) {
    const [s, a] = v.verse_key.split(':').map(Number);
    for (const w of v.words) {
      const page = w.v2_page;
      const line = w.line_v2 ?? w.line_number;
      if (page == null) fail(`word ${v.verse_key} has no v2_page`);
      if (line == null) fail(`word ${v.verse_key} has no line`);
      if (!w.code_v2) fail(`word ${v.verse_key} has no code_v2`);
      if (w.position == null) fail(`word ${v.verse_key} has no position`);
      const key = `${page}|${line}|${s}:${a}|${w.position}|${w.code_v2}`;
      if (byKey.has(key)) continue;
      byKey.set(key, {
        page,
        line,
        s,
        a,
        p: w.position,
        l: v.verse_key,
        g: w.code_v2,
        t: w.text_uthmani ?? '',
        end: w.char_type_name === 'end',
      });
    }
  }
}

const pages = Array.from({ length: PAGE_COUNT }, (_, k) => ({
  page: k + 1,
  total: linesOf(k + 1),
  byLine: new Map(),
}));
for (const w of byKey.values()) {
  if (w.page < 1 || w.page > PAGE_COUNT) fail(`word on page ${w.page}`);
  const pg = pages[w.page - 1];
  if (w.line < 1 || w.line > pg.total) {
    fail(`page ${w.page}: line ${w.line} outside 1..${pg.total}`);
  }
  if (!pg.byLine.has(w.line)) pg.byLine.set(w.line, []);
  pg.byLine.get(w.line).push(w);
}
for (const pg of pages) {
  if (pg.byLine.size === 0) fail(`page ${pg.page}: no words`);
  for (const words of pg.byLine.values()) {
    words.sort((x, y) => x.s - y.s || x.a - y.a || x.p - y.p);
  }
}

// Reading order: pages in order, lines in order, words in order.
const ayahOrder = [];
const seen = new Set();
const lineNums = (pg) => [...pg.byLine.keys()].sort((a, b) => a - b);
for (const pg of pages) {
  for (const line of lineNums(pg)) {
    for (const w of pg.byLine.get(line)) {
      if (!seen.has(w.l)) {
        seen.add(w.l);
        ayahOrder.push(w.l);
      }
    }
  }
}

// ---- 3. validate -------------------------------------------------------------
console.error('== validating ==');
if (ayahOrder.length !== AYAH_COUNT) {
  fail(`ayahs: ${ayahOrder.length}, expected ${AYAH_COUNT}`);
}
for (let i = 1; i < ayahOrder.length; i++) {
  const [ps, pa] = ayahOrder[i - 1].split(':').map(Number);
  const [s, a] = ayahOrder[i].split(':').map(Number);
  const ok = s === ps ? a === pa + 1 : s === ps + 1 && a === 1;
  if (!ok) fail(`ayah order breaks at ${ayahOrder[i - 1]} -> ${ayahOrder[i]}`);
}
if (byKey.size !== EXPECTED_WORDS) {
  fail(`words: ${byKey.size}, expected ${EXPECTED_WORDS}`);
}
for (const pg of pages) {
  const last = lineNums(pg).at(-1);
  if (!pg.byLine.get(last).some((w) => w.end)) {
    fail(`page ${pg.page}: last line has no verse-end marker`);
  }
}

// ---- 4. place the header / basmala lines -------------------------------------
console.error('== placing header/basmala lines ==');
const slots = [];
for (const pg of pages) {
  for (let line = 1; line <= pg.total; line++) {
    if (!pg.byLine.has(line)) slots.push({ page: pg.page, line });
  }
}
const firstAyah = new Map(); // surah -> {page,line}
for (const pg of pages) {
  for (const line of lineNums(pg)) {
    for (const w of pg.byLine.get(line)) {
      if (w.a === 1 && !firstAyah.has(w.s)) firstAyah.set(w.s, { page: pg.page, line });
    }
  }
}
const items = [];
for (let s = 1; s <= 114; s++) {
  const at = firstAyah.get(s);
  if (!at) fail(`surah ${s}: no first ayah`);
  items.push({ kind: 'header', surah: s, at });
  if (s !== 1 && s !== 9) items.push({ kind: 'basmala', surah: s, at });
}
if (slots.length !== NON_WORD_LINES) {
  fail(`empty lines: ${slots.length}, expected ${NON_WORD_LINES}`);
}
if (items.length !== NON_WORD_LINES) fail(`items: ${items.length}`);
const placement = new Map();
for (let i = 0; i < items.length; i++) {
  const slot = slots[i];
  const item = items[i];
  const before =
    slot.page < item.at.page || (slot.page === item.at.page && slot.line < item.at.line);
  if (!before) fail(`${item.kind} of ${item.surah} lands after its first ayah`);
  placement.set(`${slot.page}:${slot.line}`, { type: item.kind, surah: item.surah });
}

// ---- 5. write the pack -------------------------------------------------------
console.error('== writing the pack ==');
await rm(OUT, { recursive: true, force: true });
await mkdir(path.join(OUT, 'pages'), { recursive: true });

const files = {};
let totalBytes = 0;
for (const pg of pages) {
  const lines = [];
  for (let line = 1; line <= pg.total; line++) {
    const words = pg.byLine.get(line);
    if (words) {
      lines.push({
        n: line,
        type: 'text',
        words: words.map((w) => ({
          l: w.l,
          g: w.g,
          t: w.t,
          ...(w.end ? { e: 1 } : {}),
        })),
      });
      continue;
    }
    const placed = placement.get(`${pg.page}:${line}`);
    if (!placed) fail(`page ${pg.page} line ${line}: empty and unplaced`);
    lines.push({ n: line, type: placed.type, surah: placed.surah });
  }
  const text = JSON.stringify({ page: pg.page, lines });
  const name = `pages/page-${pad3(pg.page)}.json`;
  await writeFile(path.join(OUT, name), text);
  files[pg.page] = {
    bytes: Buffer.byteLength(text),
    sha256: createHash('sha256').update(text).digest('hex'),
  };
  totalBytes += Buffer.byteLength(text);
}

await writeFile(
  path.join(OUT, 'manifest.json'),
  `${JSON.stringify(
    {
      pack: 'qcf-v2',
      layout: 'qcf_v2_1421h',
      glyphs: 'code_v2',
      pages: PAGE_COUNT,
      linesPerPage: { default: 15, opening: 8 },
      ayahs: AYAH_COUNT,
      words: EXPECTED_WORDS,
      nonWordLines: NON_WORD_LINES,
      source: 'Quran.com API v4 (mushaf=2) via tool/build_qcf_pack.mjs',
      files,
    },
    null,
    2,
  )}\n`,
);

// ---- 6. the independent oracle (optional) ------------------------------------
if (ORACLE && existsSync(ORACLE)) {
  console.error('== checking the oracle (re-vendored quran_data page ranges) ==');
  let src = await readFile(ORACLE, 'utf8');
  src = src.replace(/^[\s\S]*?=\s*/, '').replace(/;\s*$/, '');
  const oracle = JSON.parse(src);
  if (oracle.length !== PAGE_COUNT) fail(`oracle: ${oracle.length} pages`);
  for (const pg of pages) {
    const mine = [];
    for (const line of lineNums(pg)) {
      for (const w of pg.byLine.get(line)) {
        const last = mine.at(-1);
        if (last && last.surah === w.s) last.end = w.a;
        else mine.push({ surah: w.s, start: w.a, end: w.a });
      }
    }
    const theirs = oracle[pg.page - 1].map((r) => ({
      surah: r.surah,
      start: r.start,
      end: r.end,
    }));
    const a = JSON.stringify(mine);
    const b = JSON.stringify(theirs);
    if (a !== b) fail(`page ${pg.page}: oracle disagrees\n  ours   ${a}\n  theirs ${b}`);
  }
  console.error('  oracle agrees on all 604 pages');
}

console.log(
  `\n✓ pack written to ${path.relative(process.cwd(), OUT)} — ` +
    `${PAGE_COUNT} pages, ${AYAH_COUNT} ayahs, ${EXPECTED_WORDS} words, ` +
    `${NON_WORD_LINES} header/basmala lines, ${(totalBytes / 1048576).toFixed(2)} MB`,
);