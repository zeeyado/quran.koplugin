# Quran (`quran.koplugin`)

A Quran companion plugin for [KOReader](https://github.com/koreader/koreader),
built around the Quran EPUB library from the
[quran-ebook](https://github.com/zeeyado/quran-ebook) project.

> **Status: early beta (v0.1.x), work in progress.**
> This plugin just moved out of the quran-ebook monorepo into its own repo
> and restarted its version numbering. It is functional and in daily use,
> but menus, settings, and features are still being reshaped, and there is
> **no packaged release yet**: installing from this repo is for testers.
> If you previously installed a `1.x` (or `9.x` test) build, the version
> restart means the self-updater will not offer `0.x`: delete the old
> `quran.koplugin/` folder once and install fresh.

## What it does

- **Explorer**: a Quran library browser with surahs, juz', and per-ayah
  navigation, search, and reading-position restore.
- **Ayah card & quick panel**: hold an ayah marker for the translation,
  tafsir, word-by-word grammar, and cross-references; what a tap on a
  marker opens is a setting (off by default).
- **Tafsir reader** with multi-edition switching.
- **Word dictionary filtering**: dictionary popups automatically show the
  entry for the exact word at the current ayah position.
- **Grammar, surah-overview, and tafsir lookups** from StarDict packages.
- **Roots browser** (Lane's Lexicon), **similar-ayah and thematic
  connections**, and **phrase-occurrence views** (QUL data packages).
- **Juz'/hizb-aware header and footer**, Hafs/Warsh-aware ayah numbering.
- **Library & assets**: in-app downloads for books, dictionaries, and
  data packages.

## Install (testers)

1. Download this repo as ZIP (green **Code** button → Download ZIP) and
   unzip.
2. Rename the unzipped folder to exactly `quran.koplugin` (strip any
   `-main` suffix) and place it inside KOReader's `plugins/` folder:

| Platform | Path |
|----------|------|
| Android | `/sdcard/koreader/plugins/` |
| Kobo | `/mnt/onboard/.adds/koreader/plugins/` |
| Kindle | `/mnt/us/koreader/plugins/` |
| Desktop (Linux) | `~/.config/koreader/plugins/` |
| Desktop (macOS) | `~/Library/Application Support/koreader/plugins/` |

The structure must be `plugins/quran.koplugin/main.lua` (no nested
folder).

3. Restart KOReader, open a Quran book, and go to Top Menu → Tool icon →
   **Quran**.
4. Get books and companion assets from **Library & assets** (in the Quran
   Explorer, the quick panel, or the plugin menu): the EPUBs, StarDict
   dictionaries, and data packages install from there, no manual
   unzipping.

**Where the downloads come from.** There is no official release for this
plugin's books and packages yet. Until there is one, Library & assets
downloads from the **test build**: the newest test files, replaced
often. The last row of Library & assets ("Asset source") shows this and
lets you change it.

The books of the test build are also listed with direct links, with the
address for KOReader's OPDS catalog, on the
[`dev` branch of quran-ebook](https://github.com/zeeyado/quran-ebook/tree/dev).

One KOReader setting the plugin needs for footer juz' display:
Status bar → Status bar items → check **External content**.

**Setup** (Top Menu → Tool icon → Quran → Setup) looks after nine things.
When the plugin sets up a new Quran book it tells you once, in a short
list.

- **The book's own style and fonts.** A Quran book needs KOReader's
  "Embedded Style" and "Embedded Fonts" switched on. If they are off when
  you first open one (some readers make "off" their default), the plugin
  switches both on for that book and tells you. It does this once per
  book and never changes your defaults; switch them off again and it
  stays off.
- **The font weight.** The Quran fonts have one weight. If your default
  "Font Weight" is not 0, KOReader would draw a new Quran book with
  thinner or thicker lines than the font has. The plugin sets the weight
  to 0 for that book and tells you. A weight a book already has is never
  changed, and the Setup menu shows the open book's weight and sets it
  to 0 on a tap.
- **The margins.** The plugin's top bar is drawn inside the book's top
  margin, and KOReader's page numbers in the margin (stable page
  numbers) inside its side margins; at KOReader's usual margins both
  touch the text. A new Quran book that would open with margins too
  small for them gets margins that hold them, before it is laid out, and
  the plugin tells you. Margins a book already has are never changed.
  When you switch the top bar on, or give it a larger font, and the open
  book's top margin is too small, the plugin asks first. The Setup menu
  shows the open book's margins and sets what they need on a tap.
- **The page turns.** KOReader turns pages left to right unless you tell
  it otherwise; it does not read a book's own direction. A new Quran book
  gets right-to-left page turns (the next page is a tap on the left or a
  swipe to the right). A book that has its own setting keeps it. The
  Setup menu shows the open book's page turns and switches them on a tap.
- **The notes.** A book's notes stand in a part of their own at its end.
  KOReader counts that part's pages among the book's pages and turns
  into it after the last surah, unless its switch "Hide non-linear
  fragments" is on; in a fresh KOReader it is off. A new Quran book that
  has notes gets the switch on, before it is laid out, and the plugin
  tells you: the page count is then the count of the Quran's own pages,
  and the book ends with its last surah. The notes still open from a
  note's mark and from their entry in the contents list. A book that has
  its own setting keeps it. The Setup menu has a row for the switch,
  under KOReader's name for it, and a tap there does what a tap on
  KOReader's own row does: KOReader lays the book out again by its own
  steps (in the background, unless you switched its partial renderings
  off), and its page count follows when that is done. The switch only
  works in single-page mode, and not while your custom hidden flows are
  in use for the book; a tap on the row then says so.
- **The page numbers of the printed mushaf.** The Quran books carry the
  page numbers of their printed mushaf (KOReader calls them "stable page
  numbers"). A new Quran book shows them in the margin, where each
  printed page starts (KOReader's switch "Show stable page numbers in
  margin"), with side margins that hold them, before it is laid out, and
  the plugin tells you. A book that has its own setting keeps it, and no
  numbers are put into side margins of a book's own that are too small
  for them. Two rows of the Setup menu, under KOReader's names for its
  two switches, switch the numbers for the open book: "Use stable page
  numbers" lets KOReader use them wherever it shows a page number (its
  status bar, Go to, bookmarks; the plugin never sets that one by
  itself), "Show stable page numbers in margin" shows them in the
  margin. When the side margins are too small for the numbers, the
  plugin asks whether to raise them.
- **The fonts of popups.** KOReader draws a note popup, and a dictionary
  entry shown as HTML, with fonts of its own, whatever the book says:
  Arabic, Urdu, Persian, Bengali and Hindi letters come from a fallback
  font, and two Arabic signs of blessing show as empty boxes. While a
  Quran book is open the plugin gives those scripts the fonts KOReader
  ships for them (Noto Naskh Arabic, Noto Sans Bengali, Noto Sans
  Devanagari). On KOReader's older engine only the two signs of blessing
  are given a font, because a font change there cuts held words into
  pieces. A dictionary that brings its own stylesheet or its own resource
  folder keeps its own look. Untick the row in the Setup menu to get the
  popups as they were.
- **Notes in a popup.** Many of the Quran books show a translation or
  their notes in KOReader's note popup, at a tap on an ayah number or a
  note mark. KOReader has one switch for that, for all books ("Show
  footnotes in popup"), and it is off in a fresh KOReader: the tap then
  jumps to the notes page. While a Quran book is open the plugin lets
  the tap open KOReader's own popup whatever that switch says. It does
  not change KOReader's switch, and other books are not touched. Untick
  the row in the Setup menu to have it as KOReader alone does it.
- **Gestures.** Give the quick panel, go to ayah, the Explorer and the
  other actions a gesture, or remove one, without leaving the plugin.

**Set this book up again**, a row in the Setup menu, does the first six
anew for the open book, as for a new one. It also lowers a margin that is
larger than a new book would get, for instance after you made the top bar
smaller. It lists what it would change and asks first.

A row of the Setup menu that is a switch of KOReader's carries KOReader's
own name for it, so that you find the same words in KOReader's menus. A
long-press on a row says more, one sentence on a line.

## Feedback

Beta feedback is what this phase is for. Please
[open an issue](../../issues) for anything: crashes, popups showing the
wrong entry, navigation dead-ends, confusing menus/labels, or layout
problems on your device (mention device + KOReader version).

## Development

Repo root **is** the plugin (KOReader zipball convention). Dev tooling
lives in [`dev/`](dev/): test harness, CI, and the headless screenshot
rig. See [`dev/README.md`](dev/README.md). The plugin's asset builders
(dictionaries, data packages) live in the
[quran-ebook](https://github.com/zeeyado/quran-ebook) repo.

## License

[GPL-3.0](LICENSE). Data and font credits are listed in the
[quran-ebook README](https://github.com/zeeyado/quran-ebook#credits).
The plugin carries one font: King Fahd Hafs V22
(`fonts/UthmanicHafs_V22.ttf`, as the King Fahd Glorious Quran Printing
Complex publishes it), the face of the Quran text in the plugin's own
windows. Parts of the page builder and of the window (`quran_page.lua`,
`quran_window.lua`) follow
[KOAssistant](https://github.com/zeeyado/koassistant.koplugin) (GPL-3.0),
as each file says.

## Corrections and removal

This is a free, non-commercial project. If something the plugin carries
or installs is yours and you want it credited differently, corrected or
removed, [open an issue](../../issues). It will be done at once.
