#!/usr/bin/env node
// Builds the bundled tafsir pack from QuranEnc (https://quranenc.com).
//
// Two sources ship in the app, both **unmodified** as QuranEnc requires, each
// with the publisher and the edition shown in the reader's tafsir sheet and in
// About «المصادر والتراخيص»:
//
//   • التفسير الميسر          (arabic_moyassar)  — King Fahd Complex
//   • المختصر في التفسير       (arabic_mokhtasar) — Tafsir Center
//
// The corpus is validated against the **bundled layout pack**: every
// `surah:ayah` the printed pages carry must have exactly one tafsir here, and
// the pack must carry nothing this does not. That is what makes "an ayah
// straddling two printed pages shows its complete tafsir" true by construction
// — the lookup is by location, never by page.
//
// Output (committed to the repo, bundled in the APK):
//
//   assets/tafsir/manifest.json          the source registry
//   assets/tafsir/<id>/<sura:03d>.json   {"ayah": {"1": "…"}, "notes": {"1": "…"}}
//
// Adding a third source needs one entry in SOURCES below and its files — no
// app change: the sheet reads the registry, not a hard-coded list.
//
// Usage: node tool/build_tafsir_pack.mjs [--refresh] [--cache DIR]

import {existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync} from 'node:fs';
import {join, dirname} from 'node:path';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const pagesDir = join(root, 'assets', 'qcf', 'pages');
const outDir = join(root, 'assets', 'tafsir');

const SURE_COUNT = 114;
const QURAN_AYAHS = 6236;

/**
 * The sources this build bundles. `pubVersion` is the version the publisher
 * issues; a source without one is pinned by the date its snapshot was taken
 * instead — never by an invented number.
 */
const SOURCES = [
  {
    id: 'moyassar',
    book: 'arabic_moyassar',
    name: 'التفسير الميسر',
    nameEn: 'Al-Muyassar — The Easy Tafsir',
    shortName: 'الميسّر',
    shortNameEn: 'Al-Muyassar',
    publisher: 'مجمع الملك فهد لطباعة المصحف الشريف',
    publisherEn: 'King Fahd Complex for the Printing of the Holy Quran',
    pubVersion: '1.0.0',
    isDefault: true,
  },
  {
    id: 'mukhtasar',
    book: 'arabic_mokhtasar',
    name: 'المختصر في تفسير القرآن الكريم',
    nameEn: 'Al-Mukhtasar — The Concise Tafsir',
    shortName: 'المختصر',
    shortNameEn: 'Al-Mukhtasar',
    publisher: 'مركز تفسير للدراسات القرآنية',
    publisherEn: 'Tafsir Center for Quranic Studies',
    pubVersion: null,
    isDefault: false,
  },
];

const argv = process.argv.slice(2);
const refresh = argv.includes('--refresh');
const cacheFlag = argv.indexOf('--cache');
const cacheDir = cacheFlag >= 0
  ? argv[cacheFlag + 1]
  : join(tmpdir(), 'khatwa-tafsir-cache');

const API = 'https://quranenc.com/api/v1/translation/sura';

const fail = (message) => {
  console.error(`build_tafsir_pack: ${message}`);
  process.exit(1);
};

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/** Every `surah:ayah` the printed mushaf carries, from the bundled pack. */
function expectedLocations() {
  const files = readdirSync(pagesDir).filter((name) =>
    /^page-\d{3}\.json$/.test(name),
  );
  if (files.length !== 604) {
    fail(`expected 604 page files in assets/qcf/pages, found ${files.length}`);
  }
  const surahAyahs = new Map();
  for (const file of files) {
    const page = JSON.parse(readFileSync(join(pagesDir, file), 'utf8'));
    for (const line of page.lines ?? []) {
      for (const word of line.words ?? []) {
        if (word.e === 1) continue; // the verse-end medallion
        const [sura, aya] = String(word.l ?? '').split(':').map(Number);
        if (!sura || !aya) fail(`${file}: word with no location`);
        if (!surahAyahs.has(sura)) surahAyahs.set(sura, new Set());
        surahAyahs.get(sura).add(aya);
      }
    }
  }
  return surahAyahs;
}

async function fetchSura(book, sura) {
  const cached = join(cacheDir, book, `${String(sura).padStart(3, '0')}.json`);
  if (!refresh && existsSync(cached)) {
    return JSON.parse(readFileSync(cached, 'utf8'));
  }
  let lastError;
  for (let attempt = 0; attempt < 4; attempt += 1) {
    if (attempt > 0) await sleep(600 * 2 ** (attempt - 1));
    try {
      const response = await fetch(`${API}/${book}/${sura}`, {
        headers: {'accept': 'application/json'},
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const body = await response.json();
      if (!Array.isArray(body?.result)) throw new Error('no result array');
      mkdirSync(dirname(cached), {recursive: true});
      writeFileSync(cached, JSON.stringify(body));
      return body;
    } catch (error) {
      lastError = error;
    }
  }
  fail(`fetch ${book}/${sura} failed: ${lastError}`);
}

/** Arabic-Indic digits, so an Arabic edition line reads as Arabic. */
function arabicDigits(value) {
  const digits = '٠١٢٣٤٥٦٧٨٩';
  return String(value).replace(/[0-9]/g, (digit) => digits[Number(digit)]);
}

function editionOf(source, snapshot) {
  if (source.pubVersion) {
    return {
      edition: `إصدار ${arabicDigits(source.pubVersion)}`,
      editionEn: `Version ${source.pubVersion}`,
    };
  }
  return {
    edition: `نسخة ${snapshot}`,
    editionEn: `Snapshot ${snapshot}`,
  };
}

async function buildSource(source, expected, snapshot) {
  const folder = join(outDir, source.id);
  mkdirSync(folder, {recursive: true});

  let ayahCount = 0;
  let noteCount = 0;

  for (let sura = 1; sura <= SURE_COUNT; sura += 1) {
    const body = await fetchSura(source.book, sura);
    const rows = body.result;
    const wanted = expected.get(sura) ?? new Set();
    const ayah = {};
    const notes = {};

    for (const row of rows) {
      const aya = Number(row.aya);
      const text = typeof row.translation === 'string' ? row.translation.trim() : '';
      if (!wanted.has(aya)) {
        fail(`${source.id} ${sura}:${aya} is not in the printed pack`);
      }
      if (!text) fail(`${source.id} ${sura}:${aya} is empty`);
      if (/[<>]/.test(text)) {
        fail(`${source.id} ${sura}:${aya} carries markup`);
      }
      if (ayah[aya] != null) fail(`${source.id} ${sura}:${aya} is duplicated`);
      ayah[aya] = text;
      const note = normaliseNotes(row.footnotes);
      if (note) {
        notes[aya] = note;
        noteCount += 1;
      }
    }

    const missing = [...wanted].filter((aya) => ayah[aya] == null);
    if (missing.length > 0) {
      fail(`${source.id} ${sura}: missing ${missing.slice(0, 5).join(',')}`);
    }
    ayahCount += rows.length;

    // Ordered keys, so a diff of the committed file reads as a diff of text.
    const ordered = {};
    for (const key of Object.keys(ayah).map(Number).sort((a, b) => a - b)) {
      ordered[key] = ayah[key];
    }
    const orderedNotes = {};
    for (const key of Object.keys(notes).map(Number).sort((a, b) => a - b)) {
      orderedNotes[key] = notes[key];
    }

    const payload = Object.keys(orderedNotes).length > 0
      ? {ayah: ordered, notes: orderedNotes}
      : {ayah: ordered};
    writeFileSync(
      join(folder, `${String(sura).padStart(3, '0')}.json`),
      JSON.stringify(payload),
    );
  }

  if (ayahCount !== QURAN_AYAHS) {
    fail(`${source.id}: ${ayahCount} ayahs, expected ${QURAN_AYAHS}`);
  }
  return {ayahCount, noteCount};
}

/** QuranEnc's `footnotes` field: a string, an array or an object of strings. */
function normaliseNotes(value) {
  if (value == null) return '';
  if (typeof value === 'string') return value.trim();
  const parts = [];
  if (Array.isArray(value)) {
    for (const item of value) parts.push(String(item ?? '').trim());
  } else if (typeof value === 'object') {
    for (const item of Object.values(value)) parts.push(String(item ?? '').trim());
  }
  return parts.filter(Boolean).join('\n');
}

function directorySize(dir) {
  let total = 0;
  for (const entry of readdirSync(dir, {withFileTypes: true})) {
    const path = join(dir, entry.name);
    total += entry.isDirectory() ? directorySize(path) : readFileSync(path).length;
  }
  return total;
}

async function main() {
  const expected = expectedLocations();
  const snapshot = new Date().toISOString().slice(0, 10);
  mkdirSync(outDir, {recursive: true});

  const sources = [];
  for (const source of SOURCES) {
    const built = await buildSource(source, expected, snapshot);
    if (built.noteCount > 0) {
      console.log(
        `${source.id}: ${built.ayahCount} ayahs, ${built.noteCount} notes`,
      );
    } else {
      console.log(`${source.id}: ${built.ayahCount} ayahs`);
    }
    const {edition, editionEn} = editionOf(source, snapshot);
    sources.push({
      id: source.id,
      book: source.book,
      name: source.name,
      nameEn: source.nameEn,
      shortName: source.shortName,
      shortNameEn: source.shortNameEn,
      publisher: source.publisher,
      publisherEn: source.publisherEn,
      version: source.pubVersion,
      snapshot,
      edition,
      editionEn,
      ayahCount: built.ayahCount,
      default: source.isDefault,
    });
  }

  const manifest = {
    version: 1,
    language: 'ar',
    attribution: 'QuranEnc.com',
    sources,
  };
  writeFileSync(
    join(outDir, 'manifest.json'),
    `${JSON.stringify(manifest, null, 2)}\n`,
  );

  const bytes = directorySize(outDir);
  console.log(
    `pack: ${sources.length} sources, ` +
      `${(bytes / (1024 * 1024)).toFixed(2)} MiB on disk`,
  );
}

await main();