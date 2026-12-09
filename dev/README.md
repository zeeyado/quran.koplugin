# Dev tooling

Everything in `dev/` is excluded from the GitHub zipball via
`.gitattributes export-ignore`: only the plugin's runtime files ship.

## Helper harness

`dev/check_plugin_helpers.lua` is the plugin's test suite: it extracts
code **live** from the plugin sources (so tested code can't drift from
shipped code) and runs behavioral pins against mocked KOReader modules.
It must end with `ALL HELPER TESTS PASS`.

Run from the repo root:

```zsh
# Full run (macOS, KOReader installed, quran-ebook as sister checkout):
/Applications/KOReader.app/Contents/koreader/luajit dev/check_plugin_helpers.lua

# Anywhere with a stock LuaJIT (a part that needs KOReader's libraries or
# the book repository's data prints a skip line; this is what CI runs):
luajit dev/check_plugin_helpers.lua
```

A failed check prints `FAIL <what>` and the run goes on; a part that
cannot run prints `skip <what>`. At the end the run lists every skipped
part and every failure, then prints `N ok, M skipped, F failed` with the
floor for its kind of run, and `ALL HELPER TESTS PASS` only when nothing
failed and N reaches that floor; else it exits with an error. An error
that stops the run (a marker line missing from `main.lua`, a stand-in
reached by mistake, a runtime error) is listed as a failure with the
place where it stopped: the checks after it did not run.

The floors are in `dev/harness_floor.lua`, one per kind of run:
`with_data` (the book repository and KOReader's libraries found) and
`without_data` (anything less). On 2026-12-09: 3560 ok and 0 skipped
with both, on KOReader's LuaJIT; 3018 ok and 18 skipped on the LuaJIT of
Ubuntu 26.04 without data, as CI runs it. A change that adds checks
leaves the floors alone; one that takes checks away lowers its floor in
the same commit and says why.

Path resolution (all auto-detected, override via env), and the switches:

| Env | Default | Provides |
|-----|---------|----------|
| `QURAN_PLUGIN_DIR` | `.` (repo root) | the plugin sources under test |
| `QURAN_EBOOK_DIR` | `../quran-ebook` | `data/*.sqlite` + `output/` build artifacts for the real-db round trips (skip when absent; a folder named here that is not the book repository is a failure) |
| `KOREADER_DIR` | `/Applications/KOReader.app/Contents/koreader` | sqlite binding + CREngine for the real-document tests (skip when absent) |
| `QURAN_HARNESS_BOOKS` | `$QURAN_EBOOK_DIR/output` | the folder of the two real-data books (below) |
| `QURAN_HARNESS_STRICT=1` | off | a skipped part counts as a failure too |
| `QURAN_HARNESS_STOP=1` | off | stop at the first failure, as before (to debug) |

The real-document tests read two books that the book repository builds,
named once at the head of the harness:
`quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih.epub` and
`quran_hafs-uthmani_kfgqpc_flow_ar.epub`. One command in the book
repository builds both into its `output/`:
`quran-ebook build configs/bilingual/en_sahih.yaml configs/arabic/hafs_inline.yaml`.
Books built by the builder of 2026-12-09 fail four checks of the CREngine
part: at the top of page 1 the engine's xpointer is `.0`, with no element
path (the books of 2026-09-29 start with a table there). Until that is
looked into, leave the two books in the book repository's `output/` as
they are; to try other books, name their folder with `QURAN_HARNESS_BOOKS`.

Each run keeps its temporary files in a folder of its own (made from
`os.tmpname()`) and removes it at the end, so two runs at once do not meet;
no run reads a KOReader profile.

CI (`.github/workflows/check.yml`) runs on GitHub's `ubuntu-26.04` image,
pinned: a newer image is taken on purpose, by changing `runs-on`. It
parse-checks every Lua file, runs luacheck (below), and runs the harness on
that Ubuntu's LuaJIT, where the floor for a run without data applies.

**Not every LuaJIT answers alike.** KOReader's LuaJIT, and Homebrew's,
follow Lua 5.1: on the main thread `coroutine.running()` is nil. The
LuaJIT that Ubuntu 26.04 installs is built with the habits of Lua 5.2:
there it names the main thread and adds `true`. A check that passed here
failed in CI for that (2026-12-01). Code that asks "am I in a coroutine"
goes through `inCoroutine()` in `quran_assets.lua`, which reads both
forms. To run the harness on CI's LuaJIT before a push (it shows the
failures, the skipped parts and the summary, without the passed checks):

```zsh
docker run --rm -v "$PWD":/w:ro -w /w ubuntu:26.04 sh -c \
  'apt-get update -qq && apt-get install -y -qq luajit >/dev/null && luajit dev/check_plugin_helpers.lua | grep -v -E "^(ok|skip) "'
```

## luacheck

The settings are in `.luacheckrc`: KOReader's own, then the warnings the
code had when luacheck first ran on it (2026-12-09), file by file, so that
only a new warning fails. Run it from the repo root before a push; CI runs
the same line, with luacheck 1.2.0 (the `lua-check` package of Ubuntu 26.04):

```zsh
luacheck -- *.lua dev/*.lua dev/patches/*.lua

# without a luacheck of your own:
docker run --rm -v "$PWD":/w:ro -w /w ubuntu:26.04 sh -c \
  'apt-get update -qq && apt-get install -y -qq lua-check >/dev/null && luacheck -- *.lua dev/*.lua dev/patches/*.lua'
```

The lists name a warning by its code and its variable, never by its line:
a new warning with a code and a name already listed for its file is not
reported.

## Headless screenshots (macOS)

KOReader can screenshot itself, so no screen-recording permission is needed.
`dev/patches/2-quran-shot.lua` is a KOReader
[userpatch](https://github.com/koreader/koreader/wiki/User-patches),
env-gated on `KO_MECHTEST`, that opens a plugin surface and captures it.

```zsh
KOHOME=/tmp/kohome            # isolated profile, never your real one
BOOK=/tmp/kobooks/book.epub   # a COPY of the book, never the original:
                              # KOReader writes the book's settings folder
                              # (book.sdr) next to the book it opens
mkdir -p $KOHOME/patches $KOHOME/plugins
ln -sfn "$(pwd)" $KOHOME/plugins/quran.koplugin
cp dev/patches/2-quran-shot.lua $KOHOME/patches/
# data packages (optional, for connection/text surfaces):
#   cp <quran-ebook>/data/{qul,text}-v1.sqlite $KOHOME/data/quran/
KO_HOME=$KOHOME KO_MECHTEST=1 KO_MECHTEST_MODE=panel \
  KO_MECHTEST_OUT=$PWD/shot.png \
  EMULATE_READER_W=1100 EMULATE_READER_H=1500 \
  SDL_VIDEODRIVER=dummy \
  /Applications/KOReader.app/Contents/MacOS/koreader $BOOK
```

`SDL_VIDEODRIVER=dummy` runs it without a window (the screenshot comes
from KOReader's own frame buffer); leave it out to watch the run.

Modes: `panel · goto · card · popup · browser · themes · themeflow ·
uap · phrases · similar · surahhub · dictindex · getbooks · marker ·
markertap · translations` (markertap drives the real patched onGotoLink;
layer via `KO_MECHTEST_MARKER`, "off" must show nothing; translations
takes `KO_MECHTEST_TRANSINDEX` = a built index.json injected as the
manifest and `KO_MECHTEST_TRANSLANG` to drill into one language). Gotchas: the book path must be
**absolute** (a
relative path silently opens the file manager); the first run of a fresh
KO_HOME shows a one-time color-rendering popup: run twice and use the
second shot.

## In-app check of the book style guard (macOS)

The style guard (`quran_setup.lua`) depends on the order in which KOReader
opens a book, which the harness can only imitate. This script runs the
real thing:

```zsh
dev/check_guard_in_app.sh            # about three and a half minutes
```

It starts the installed KOReader eleven times with throwaway profiles,
with no window, on copies of two sample books of the sister repo
(`../quran-ebook/tests/`; pass two EPUBs to use others), and checks the
log line that `dev/patches/2-quran-guard.lua` writes: a new book fixed
before loading, a silent second opening, a manual "off" respected, the
fix after loading with its single reopen, a waiting go-to that survives
that reopen, the guard's own switch, a book saved as off fixed from its
metadata, another book untouched, stock defaults only remembered. It
must end `ALL GUARD RUNS PASS`. Your real KOReader profile is never read
or written.

Plugin order matters and the script covers both orders. KOReader calls
plugins in the order of their folder paths, and its own `docsettingtweak`
plugin answers the `DocSettingsLoad` event and stops it there. On Kobo and
Kindle this plugin sits in KOReader's own `plugins/` folder and comes
after it, so the event never arrives; on macOS and Android the path is
absolute and comes first. That is why the guard also runs from the
plugin's `init`. Most runs use a plugin path that sorts like the e-reader
case; one uses the desktop order.

## Release / packaging

None yet (beta). Asset packages (dicts, data) are built by quran-ebook's
`tools/`. Their official home is this repo's rolling `assets` release,
which is filled at the first packaged release; until then they are
published on quran-ebook's rolling `test-build` pre-release, the plugin's
default source (`quran_assets.lua`). When the first
packaged release is cut: add the updates-manager fields (`update_url` +
version) to `_meta.lua`, and only then add the `koreader-plugin` GitHub
topic (it makes the repo discoverable/installable via appstore.koplugin;
that is the "promoted" switch).
