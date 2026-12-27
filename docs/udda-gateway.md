# «عُدّة» — the gateway tab

The second bottom tab is «عُدّة», a small gateway screen that links to three
sections. It replaces the Mushaf tab; the Mushaf screen itself is **unchanged**
and is pushed above the gateway.

The design is the owner's approved simulation (`mhk-tbwyb-khtw-ljm`, arches
design) and is implemented as delivered in the `khatwa-udda-flutter` package —
match it, do not re-design it.

## What is on screen

- Cream page (`tokens.bg`) with one large faint ring arc behind the title, edge
  to edge.
- Title «عُدّة», then a small pill with today's Hijri date.
- **Three cards only**, no subtitles, no counters, no progress, no times and no
  hadith card (hadith is an unplanned future idea and must not appear anywhere,
  not even as "coming soon"):
  - المصحف — wide card on top;
  - مواقيت الصلاة and الأذكار — side by side underneath.
- Each card: the section's 3D icon floating inside a mihrab-arch pastel gradient
  panel, and the section name bold below the arch. The arch is a `CustomClipper`
  (`_MihrabArchClipper`), never an image.
- Dark mode uses the tokens' own gradients; the page scrolls, so a large system
  font wraps the names instead of clipping them.

## Routes and back behaviour

`lib/features/udda/presentation/udda_screen.dart` takes its navigation as
callbacks (`onOpenMushaf`, `onOpenPrayer`, `onOpenAdhkar`), so the screen never
knows a route:

| Card | Opens | Back returns to |
|---|---|---|
| المصحف | `MushafScreen` pushed on `KhatwaSubRoute` (the existing screen, untouched) | «عُدّة», exactly as it was left |
| مواقيت الصلاة | `PrayerEntryScreen` — the real prayer section (`docs/prayer-screen.md`) | «عُدّة» |
| الأذكار | `AdhkarLandingScreen` — the real adhkar landing, with all six categories wired to the reading screen (`docs/adhkar-screen.md`) | «عُدّة» |

The shell owns a **dedicated** `_uddaMushafScrollController` for the pushed
mushaf, because one `ScrollController` must never drive two mounted scrollables;
the gateway keeps `_scrollControllers[1]` for the bar's re-tap-to-top.

The gateway is a normal tab, so system back on it follows the shell's own rule
(a double press to exit). When a sub-screen (mushaf, prayer, adhkar) is open, back closes
that route first — no exit surprises.

All three cards open real screens: the existing mushaf, the prayer section
(`PrayerEntryScreen`, `docs/prayer-screen.md`), and the adhkar landing
(`AdhkarLandingScreen`, `docs/adhkar-screen.md`). Back from each returns to
«عُدّة» as it was left.

## Entry points — the mushaf is still opened directly

Every existing path that means "open the mushaf" still opens the mushaf, never
the gateway:

| Entry point | Where | Behaviour |
|---|---|---|
| «اقرأ الآن» / the wird card | `lib/ui/screens/wird/wird_screen.dart` → `openMushafReader(...)` | Opens the immersive reader at the wird's page |
| The bid's «اقرأ» | `wird_screen.dart` (bid) → `openMushafReader(context, initialPage: bid.startPage)` | Opens the reader at the bid's start page |
| A group's day/wird card | `lib/ui/screens/group/group_screen.dart` → `openMushafReader(...)` | Opens the reader |
| The mushaf tab's own entries (surah, juz, page grid, search results, read-now) | `lib/features/mushaf/presentation/mushaf_tab_screen.dart` → `openMushafReader(...)` | The tab screen is now the pushed `MushafScreen`; its entries are unchanged and open the reader |
| Push taps and reminders | `openTodayProvider` (`lib/ui/widgets/push_notifications.dart`, `reminder_provider.dart`, notifications screen) | Land on اليوم, never on the gateway |
| A suggestion notice | `openSuggestionProvider` | Opens «رأيك مسموع» |

There is no `_onTap(1)` anywhere and no deep link that selects tab 1. The only
way to reach the gateway is the second tab itself.

## Tab icon

`kUddaTabIcon` in `lib/ui/widgets/navigation_and_feedback.dart` is the single
constant to swap. The default is `HugeIcons.strokeRoundedBackpack01` (a
backpack), verified present in hugeicons 4.4.0. The comment beside it lists the
verified alternatives (`strokeRoundedBackpack02/03`, `strokeRoundedCompass`,
`strokeRoundedDoor01/02`, `strokeRoundedMoon01`) and the unverified ideas, which
must be checked against the package source before use — never assume a name.

## Assets and licences (verified 2026-12-18)

The three 3D icons are bundled **verbatim** in `assets/images/udda/` and are
never redrawn, recoloured, cropped or substituted. They come from Vecteezy; the
file metadata names the contributor and the resource page.

| Asset | Vecteezy resource | Contributor | Licence on the page | Attribution |
|---|---|---|---|---|
| `udda_mushaf.png` (495×350) | `78498071` — Holy Quran Book on Wooden Stand 3D Icon | Shiva SJ (`shiva.sj`) | **Free License** — "Free Download · Attribution Required" | Required |
| `udda_prayer.png` (350×350) | `76537277` — 3D Mosque Icon … | SABINA YEASMIN (`saddamh.samrat001707335`) | **Pro Standard License** — "Pro Download · No Attribution Required" | Not required |
| `udda_adhkar.png` (350×350) | `77801927` — Tasbih Prayer Beads 3D Icon | Adrian Adam (`adamdesign89155164`) | **Pro Standard License** — "Pro Download · No Attribution Required" | Not required |

Vecteezy's Free License requires crediting the author **and** naming
"Vecteezy.com" in a digital product (their support: *"add Vecteezy.com to your
design and link to vecteezy.com where possible"*), and a Pro download requires an
active Pro subscription or credits and then needs no attribution.

The app therefore credits all three, which satisfies the free icon and
over-credits the Pro ones harmlessly — the wording lives in
`aboutSourceUddaIconsTitle` / `aboutSourceUddaIconsDetail` (the in-app About
sources section was removed for the website copy):

> أيقونات ثلاثية الأبعاد من Vecteezy.com: المصحف لـ Shiva SJ، والمسجد لـ SABINA
> YEASMIN، والمسبحة لـ Adrian Adam.

**Owner decision (2026-12-18): keep the three icons unchanged — do not replace
them.** The two Pro-only licences are recorded above for transparency; the owner
has decided to keep the current assets as they are. No icon is swapped, redrawn
or recoloured.

## Tests

`test/udda_screen_test.dart` holds the gateway down: exactly three cards and
three images, icon + name only (no subtitles, no «قريباً» on the gateway, no
hadith), each card fires only its own callback, dark mode at 2× text scale does
not overflow, and the Hijri label is right for a known date.

## Hijri pill

`uddaHijriLabel` is a local tabular (Kuwaiti) computation — no calendar package.
It can differ by one day from Umm al-Qura around month starts (on 2026-12-18 it
reads ٨ رجب ١٤٤٨ while the official calendar reads ٩). That is accepted for now;
when prayer times land with their own calendar source, pass
`UddaScreen.hijriLabel` from it so the pill and the prayer screen agree.

## Release

New bundled assets ship in a **full APK release, never an OTA patch**. The
branch is for testing only (owner, 2026-12-18); on release: bump
`version: X.Y.Z+N` in `pubspec.yaml`, write the Arabic «ما الجديد» notes in
`release_notes/ar.txt`, and keep the owner's icon decision recorded above.

## 2026-12-27 — adhkar arch merges at the bottom

The adhkar card's arch gradient now ends in `tokens.card` (same as the
mushaf and prayer-times cards) instead of `tokens.card2`, so its arch opens
and merges into the card at the bottom exactly like the other two. Only the
adhkar card changed; the mushaf and prayer cards are untouched.
