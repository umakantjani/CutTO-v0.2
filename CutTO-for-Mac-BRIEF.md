# CutTO for Mac — Build Brief

*For Claude Code, working in this repo. Written 2026-12-01. Owner: Umakant.*

---

## 1. What CutTO is

CutTO is a minimal screenwriting app, currently shipping on iPhone Duo (this repo, `CutTO/` target, TestFlight). One writer, one opinion, zero settings. **The soul: the script is paper.** The app is not a program that displays scripts; it is a desk with pages on it. Every decision follows from taking that literally.

**This brief commissions the Mac target.** Decisions already made — do not reopen them:

- **Same Xcode project, a new native Mac target** (SwiftUI/AppKit). Not Catalyst, not "Designed for iPad."
- **Full scope**: editor, Shelf (library), Reader, Maker (PDF + .fdx), Table Read (AI), the paywall.
- **Same bundle-ID family** under the existing team (Yabego Studios LLC), so the one-time purchase can be a universal purchase later.
- **Files are the entire sync story.** Scripts are plain `.fountain` files in folders the writer pins. A desk pinned inside iCloud Drive syncs to the Duo by existing. No server, no account, no CloudKit.

## 2. The usage reality (drives every priority)

The owner **writes on the Mac** and uses the Duo to **read, edit lightly, and initiate scripts**. So the Mac app is the *writing* instrument:

- Typing is the first-class path. Every mouse action has a keyboard route.
- Long sessions: the page must be calm, print-true, and fast at 100+ pages.
- The Duo app is the reference implementation for behavior; the Mac is allowed to be *better at writing*, never different in doctrine.

## 3. Doctrine digest (the laws; the full design system lives in the owner's canvas)

**Three materials, never mixed:**
| Material | What | Text |
|---|---|---|
| Paper | pages, title pages, cards, chips — opaque, square corners | ink; Courier Prime only |
| Desk | grounds, panels, lists | chrome (system face, small) |
| Glass | floating tool clusters only — always fully round, blurred, never opaque | chrome |

- Ink never touches the desk; chrome never touches paper. Courier appears only on paper.
- **Color means revision.** Only colors: the production draft ladder — White, Blue, Pink, Yellow, Green, Goldenrod — as paper tints and marks. `accent` = revision blue. Never decorative color.
- **Zero settings.** No preferences window (macOS: the Settings menu item can open a window that states the doctrine and holds nothing). Appearance follows the system; night dims paper under a lamp — paper never black, ink never white.
- **Motion**: slide, lift, settle, turn, fold. 160ms small / 240ms sheet-scale, decelerate into rest. Nothing bounces.
- **Voice**: quiet and exact. "FADE IN:" is the new-script action. Confirmations state facts ("Exported. 38 pages."). No exclamation marks.
- **Drafts are versions**: a script is a folder; `Draft 1.fountain`, `Draft 2.fountain`… highest number is the working draft, earlier ones sealed read-only. Sealing = "handing out the next color."
- **Table Read law: the AI never writes in black.** Proposals land as `[[room: …]]` notes painted revision-blue; KEEP dries them into script, FLICK lifts them. Sessions live in a `.room` JSON sidecar beside the drafts — never inside the Fountain.
- **Foreign paper (v2)**: PDFs in a desk open in the Reader, rendered, never editable.
- **Pinned desks (v2)**: the library = folders the writer pinned (security-scoped bookmarks, an array). Unpinning never deletes. CutTO never owns a library.

## 4. What is shared vs. new

**Shared with the iOS target as-is (move to a shared group/target membership; they are UIKit-light or pure):**
- `Fountain/FountainParser.swift`, `Fountain/SampleScript.swift` — parsing, the bundled sample
- `Editor/PreviewView.swift`'s `Paginator` + `Maker` (PDF via UIGraphicsPDFRenderer → on Mac use `CGContext`/`NSPrintOperation`-free PDF context; isolate with `#if` or a small renderer protocol; keep metrics identical: US Letter, 12pt Courier, 108/66 margins, 55 lines, (MORE)/(CONT'D) logic untouched)
- `Room/RoomEngine.swift` — Claude API + FoundationModels chairs, Keychain key (`cutto.tableread` service — same Keychain API on macOS), `.room` sidecar
- `Store/ProStore.swift` — StoreKit 2, product `cutto.pro`
- `Design/Tokens.swift` — port UIColor/UIFont to NSColor/NSFont behind `#if canImport(UIKit)`; values identical; Courier Prime TTFs registered at launch exactly as `CutTOApp.registerBundledFonts()` does
- `Library/LibraryStore.swift` logic (scan, seal, draft numbering) — file-coordination code is platform-neutral

**New for Mac (`CutTOMac/` or platform folders):**
- `MacPageTextView` — the editor, an `NSTextView` twin of `Editor/PageTextView.swift`. This is the one real port. Reproduce: element styling pass (indents in Courier cells: character +22, paren +16, dialogue +10 at 35 measure, transitions flush right; bold skeleton), Fountain element inference, blue `[[room:]]` painting, Tab element cycling.
- The window (see §5): sidebar, page, companion.
- Menus + shortcuts (see §6).

**Rules while building:** never change iOS behavior to make Mac compile — extract, don't edit semantics. No new dependencies. Keep files plain Fountain; anything CutTO writes, anything can open.

## 5. The window (per the approved "CutTO for Mac" board)

Three panes, the desk in the middle:

- **Sidebar = the Shelf**: pinned desks as section headers, scripts beneath, the working script's Reel chips under its row. Bottom: `+ PIN A FOLDER` (NSOpenPanel → security-scoped bookmark, stored in the bookmark array). Context menu on a script: The Reel · Seal & start Draft N+1 · Reveal in Finder.
- **Center = the page**, at the full 61-column measure and never wider; paper on desk, `shadow-sheet`. Pinch/⌘± brings the page closer (zoom, not font setting).
- **Right = the companion** (desk-dark): Scenes / CROW / Table Read, tabs on the pane per the Mail rule (pane controls live with their pane).
- **Toolbar**: symbol-only, few: read-as-pages, AI Pen, share/export. Title shows `SCRIPT — Blue draft`.
- **Status strip** (bottom): `p. 12 of 14 · Blue draft · saved just now` — facts, no chrome.
- **Full (⌘⇧F)**: the page alone on the desk. The companion and sidebar fold away; this is the writing posture.

## 6. Keyboard (the Mac's native tongue)

- ⌘N new script (action reads **FADE IN:**) · ⌘S save (autosave anyway; ⌘S states a fact in the status strip)
- Tab cycles the caret line's element; the inference still does most of the work, Fountain-style
- ⌘1/⌘2/⌘3 companion tabs (Scenes/CROW/Table Read) · ⌘0 toggle sidebar · ⌘⇧F Full
- ⌘F find · ⌘R read as pages (Reader) · ⌘E export sheet (the Maker: PDF / .fdx)
- ⌘K ask the table (focus Table Read's composer)
- Seal: menu item "Seal Blue · Begin PINK" under a `Script` menu — wears the next color's name, exactly like iOS

## 7. Phases (small, verifiable; one commit each)

1. **Target + paper**: Mac target builds; Tokens ported; fonts register (DEBUG prints the same "Courier Prime registered: true" line); sample script parses; read-only page renders print-true.
2. **The editor**: `MacPageTextView` with styling, inference, Tab cycling, zoom. Acceptance: typing *The Paperweight* from scratch styles identically to the Duo.
3. **The Shelf**: pinned desks (bookmark array), scripts, drafts, seal-and-copy-forward, the Reel. Acceptance: a desk pinned in iCloud Drive shows the same scripts the Duo sees.
4. **Reader + Maker**: 55-line pages, title page business block, PDF + .fdx export (byte-comparable output to iOS for the same Fountain in — same Paginator, so same pages).
5. **Table Read + Pro**: both chairs, blue-ink pipeline, `.room` sidecar, paywall (honest copy unchanged), `cutto.pro` via StoreKit 2.
6. **Night + polish**: system appearance, motion rules, empty states ("Nothing on the desk.").

After each phase: build, run, and stop for the owner's review. He presses run and judges on his machine — follow his "Shipped ✓ then ⌘R" handshake.

## 8. Platform specifics

- macOS 26 (Tahoe) minimum; App Sandbox ON with user-selected read/write; every pinned desk is a security-scoped bookmark resolved at launch (`startAccessingSecurityScopedResource` balanced).
- `.fountain` document type claims as on iOS (`org.fountain-format.fountain`, Editor role); double-clicking a Fountain file in Finder opens it as a loose script.
- No UIRequiresFullScreen analogs, no touch-only affordances; the Mac never shows the Pendant/Column — those are the Duo's hardware-datum objects. The Mac's chrome is the toolbar + sidebar, which is its native grammar.
- Encryption exempt (HTTPS only), same as iOS: `ITSAppUsesNonExemptEncryption = NO`.

## 9. Deliberately missing (do not add)

Settings. Theme pickers. Font choices. Tabs-in-window. Multiple windows per script (one script, one window; multiple scripts, multiple windows is fine). Word-count cheerleading. Red/green diffs. An AI that writes in black ink.

---

*Questions that find a gap in this brief: choose the smallest answer consistent with "the script is paper," note the choice in the commit message, and keep going.*

---

## Addendum A — Approved Mac UI (2026-12-01)

The owner approved the three Mac boards ("the page, day", "night — the lamp", "the Reader — flip-book rail") plus the Stamp. Phases 2 and 4 build against these, not improvised Mac conventions.

### Phase 2 (the editor) — additions
- **Title-page keys whisper**: `Title:`, `Credit:` etc. render in ink-soft (the chrome-soft gray), their values in ink. The Fountain text itself is untouched — this is styling only.
- **Production scene numbers** ride the sheet's own margins beside every slugline — bare number left, `N.` right — ink-soft Courier, always on. No toggle.
- **Zoom**: ⌘＋ / ⌘− / ⌘0 (reset) AND trackpad pinch. Zoom scales the whole sheet (print metrics never change), roughly 60%–200%. This is "leaning into the paper," the one blessed gesture.
- **Full posture (⌘⇧F)**: the page alone on the desk. Corner glyphs only — top-left: shelf, find; top-right: read, AI pen, export — plus the status strip. esc or ⌘0 returns the desk.
- **Night**: follow system appearance, no toggle. The desk darkens first; the paper dims warm beneath it (the tokens' night values). Paper never black, ink never white; draft tints survive dimmed.

### Phase 4 (Reader + Maker) — additions
- **The flip-book rail**, left edge of the Reader: every page a thumbnail sheet; the open page lifted with an accent ring; page numbers beneath in Courier; the title page unnumbered; PDFs in the desk appear dog-eared. Clicking a thumb *turns* the page — discrete, 240ms, never a scroll-smear. Arrow keys rifle. The rail is desk furniture — matte, square — never glass.
- **The Stamp**: the Maker sheet gains exactly one field, "Stamp this draft." It writes or updates a `Watermark:` key on the working draft's title page. The Reader and the PDF render it diagonally (≈ −28°), ink at ~15% opacity, on every page, beneath the text. Because it lives in the Fountain, it seals with drafts and follows the file to the Duo.
- **No other print toggles.** Scene numbers always print. Revision marks follow draft doctrine. There is no viewer-settings popover, deliberately.

### Housekeeping (commit with Phase 2)
- Phase 1 accepted 2026-12-01 (title page and pages render print-true; appearance follows the system).
- The working tree holds restored release settings — bundle ID `com.yabegostudios.cutto` (matches the App Store Connect record; the old ID is dead), `MARKETING_VERSION 0.2`, `ITSAppUsesNonExemptEncryption` — commit them, and track this brief file.

---

## Addendum B — Phase 3 rulings + Writersblock (2026-12-01)

### Phase 3 accepted, with rulings
- **No sample on the Mac**: correct, keep. **"The Reel" menu item opening the script**: keep.
- **Last-writer-wins**: accepted for v1 — but never silent. When the desk watcher sees an outside change while unsaved edits exist, the status strip states the fact: "changed elsewhere — this page wins on save."
- **The sheet tints by draft color.** This is core doctrine ("a colored draft wears its paper on the whole page"). Day values are the Tokens ladder; night values, dimmed onto the night paper base:

| Draft | Day | Night |
|---|---|---|
| White | FCFCFA | EAE7DD |
| Blue | CFDEED | BCCADB |
| Pink | F2D4DA | E1C2C1 |
| Yellow | F5ECC0 | E4D8AA |
| Green | D9E6D4 | CAD3BB |
| Goldenrod | EFE0BE | DECDA8 |

Night rule (corrected 12.01, after Phase 4): each tint is its day value dimmed by the paper's own day-to-night ratio (FCFCFA to EAE7DD); ink never changes. The first table shipped here was wrong and is superseded by these values.

### File > Open
- ⌘O: open panel accepting `.fountain` (and `.pdf` once Phase 4 lands — it opens in the Reader). A loose `.fountain` opens as a loose script, exactly like the Finder double-click path.
- File > Open Recent, maintained manually (we are not NSDocument).

### Writersblock (approved board: "Mac · Writersblock — the lamp follows the line")
One mode, no options inside it. Enter with **⌘⇧W** (also ⌘⇧F pressed again from Full). The window goes full screen; Shelf, companion, corners, and status strip are all gone. Then:
- **The lamp follows the line**: the caret's line renders in full ink; every other line falls to ink-soft. The emphasis moves with the caret — 160ms, decelerating, a lamp swiveling, never a snap.
- **Typewriter scroll**: the caret line rides at ~45% of the visible page height; the paper moves, not the eye.
- Mouse movement fades the corner glyphs in (160ms); 2 seconds of stillness fades them out.
- Esc → Full; esc again → the desk. ⌘⇧W toggles out from anywhere.
- Day and night: the lamp only ever *dims the other lines* — it never brightens the page. Draft tint persists.
- Sequencing: take it with Phase 4 if it fits the sprint, else as its own Phase 4.5 before Table Read.

### Already satisfied
- "Hide the sidebar" — ⌥⌘S (Phase 3). No further work.

---

## Addendum C — The Cut: pages in the editor (2026-12-01)

Approved board: "Mac · the Cut — pages in the editor". The editor stops being one endless sheet. Do this as its own step (Phase 4.6) before Phase 5.

### The rule
- **Where the printed page ends, the paper ends.** A band of desk shows through, and the next sheet begins with its page number top right ("4."), ink-soft, where print sets it. The first script page carries no number, as in print.
- **The cuts are the shared Paginator's.** Same 55 lines, same never-orphan-a-slugline and keep-a-speech-together logic that makes the PDF. The editor's page N is the PDF's page N. Never a second, approximate pagination.
- **Print ghosts.** A speech cut across pages shows `(MORE)` at the foot of the upper sheet and `NAME (CONT'D)` at the head of the lower one — ink-soft, uneditable, unselectable, and never written into the file or the text storage.
- **Honest heights.** Notes, CROW cards and waiting `[[room:]]` ink do not print, so a sheet carrying them runs longer on screen. Do not hide those lines to equalise heights; the cut position is what must be truthful.
- **The cut waits.** Repaginate off the keystroke path, about 300ms after the keys go quiet. The page must never jump mid-word, and keystroke cost must stay where Phase 3 left it.
- **Status strip**: the page number comes from the real cuts — exact, no longer estimated from the caret.
- **Writersblock** keeps the cut and dims it with everything else. The typewriter scroll still holds the caret line at ~45%.
- **Title page**: its Fountain keys stay as they are at the top of the first sheet; the first cut falls after page 1 of the script body, per the Paginator.

### Building it
- The text stays one continuous Fountain document in one text storage. The cut is drawn, not typed: paragraph spacing before the first line of each page plus custom drawing of the desk band, sheet shadows, page number and ghosts. Nothing about the cut may enter the saved file.
- Caret movement, selection and find must cross a cut as if it were not there.
- Zoom scales the band with the sheet.

### Acceptance
- For The Paperweight and for an 80+ page script: every cut in the editor matches the exported PDF's page breaks, and the ghosts appear exactly where the PDF prints (MORE)/(CONT'D).
- 600 random edits: saved file byte-identical to the same edits without the cut.
- Keystroke processing unchanged from Phase 3's figure.

### Scope
- Mac only in this step. The Duo editor gets the same law with a lighter mark (a hairline and the page number in the margin) in a later Duo sprint — leave `CutTO/Editor/PageTextView.swift` alone here.

---

## Addendum D — The Shelf's two tabs: Pinned and Recent (2026-12-01)

The owner writes across many scripts a day and loses track of them. The Shelf sidebar gains two tabs. Do this as a small step of its own (Phase 4.7) after the Cut and before Phase 5.

### The tabs
- Two tabs at the top of the Shelf: **PINNED** and **RECENT**. Courier, like every other tab in CutTO; the active one in ink with an accent underline, the other ink-soft.
- The last active tab is remembered across launches. This is state, not a setting.
- ⌥⌘1 shows PINNED, ⌥⌘2 shows RECENT.

### PINNED
- The sidebar exactly as Phase 3 built it: pinned desks, their scripts, the Reel chips. No change.

### RECENT
- Every script CutTO knows about, newest first, one row per script (its working draft — never one row per draft). PDFs do not appear.
- **What makes a script recent:**
  - a script in a pinned desk — by the file's modification time, so a script edited on the Duo today shows up here too;
  - a loose `.fountain` opened on this Mac (⌘O, Finder, drag) — by last opened or last modified, whichever is later.
- **Day headers**, plain and ink-soft: TODAY, YESTERDAY, EARLIER THIS WEEK, EARLIER. Newest first inside each.
- **A row**: the script's title; beneath it in ink-soft, where it lives (the desk's name, or the containing folder's name for a loose file) and the time ("10:42 pm" today, the date otherwise); the working draft's colour chip.
- **Limit**: the last 30 days or 50 rows, whichever is fewer.
- **Click** opens it. Opening a script from either tab moves it to the top of RECENT.
- **Context menu**: Reveal in Finder · Remove from Recent · and, for a loose file, Pin Its Folder.
  - Remove from Recent never touches the file. A pinned-desk script comes back the next time it changes.
- **Missing files** (moved or deleted) drop off silently.
- **Empty state**: "Nothing recent."

### Plumbing
- Loose files need security-scoped bookmarks to reopen after a relaunch. Use one store for both this tab and File > Open Recent, so the two are always the same list.

### Acceptance
- Open three loose files from three different folders, quit, relaunch: all three are listed under TODAY and open.
- Change a pinned-desk script from another process: it moves to the top of TODAY without a relaunch.
- Remove from Recent leaves the file byte-identical on disk.

### Scope
- Mac only. The Duo's front door keeps its own rule (the script you were writing, on top; no recents list).

---

## Addendum E — Phase 5: Table Read and Pro on the Mac (2026-12-02)

The last build phase. The Mac gets the same Table Read the Duo has, behind the same single purchase.

### Decisions the owner made
- **The key is pasted once per device.** The Mac asks for the writer's Anthropic key the first time and keeps it in the Mac's Keychain (service `cutto.tableread`, account `anthropic`), not synchronizable. **Do not change how the iOS app stores its key.**
- **Never ask the owner for his key, never write any key into a file, a log, a test or a commit.** He pastes it himself on ⌘R.
- The house model answers when there is no key or no network. If the on-device model is unavailable on this Mac, the table says so plainly instead of failing silently.

### The table (same behaviour as iOS; reuse the shared RoomEngine)
- **Two chairs, never a picker.** Key and network: Claude answers. Otherwise: the house model. Every reply whispers which chair spoke: "via Claude · your key" or "on-device".
- **Context**: the script's title and the active scene's last ~1800 characters, exactly as iOS sends. Never the whole file.
- **Model, prompts, error handling**: whatever the shared RoomEngine does today. A refused key reads "That key was refused. Reseat Claude…"; any other failure falls back to the house chair.
- **The companion's Table Read tab** carries what the Duo's does: the seat card (secure paste field, SEAT CLAUDE / NOT NOW, a seated row with REMOVE), the conversation, pitch cards with KEEP (a kept pitch lands as the CROW card's objective), proposal cards with LAY ON PAGE / FLICK AWAY, the two quick actions THREE TURNS and PROPOSE A BEAT, the composer "Ask the table…", CLEAR THE TABLE, and the footer line with "N of 10 free asks left" until Pro.
- **⌘K** opens the companion on Table Read and focuses the composer, from the desk, Full or Writersblock.

### The blue-ink law
- A proposal laid on the page is written as a `[[room: …]]` Fountain note and painted revision blue at full script size. The table never writes in black.
- **KEEP** dries it: the wrapper is removed and the words become script. **FLICK** lifts it: the line is deleted.
- On the Mac, with the caret on waiting blue ink: **⌘↩ keeps, ⌘⌫ flicks**, and a small ✓ and ✕ in ink-soft sit in the sheet's margin beside the line for the mouse.
- Blue ink never prints and never counts toward a page. The Cut already treats it as a non-printing line.

### The sidecar
- Sessions live in a `.room` file beside the drafts (`Script.room` in a script's folder, `<name>.room` beside a loose file), in the same JSON the iOS app writes, so the Duo and the Mac open the same conversation. Last writer wins, as with scripts.

### Pro
- StoreKit 2, the one non-consumable product `cutto.pro`. Price from the product, falling back to "$4.99".
- Ten free asks on this Mac before the paywall (the counter is per device; that is accepted for now).
- **The paywall's words are the iOS paywall's words**, unchanged, with ENABLE and NOT NOW at equal weight and a Restore link. Keep the copy in one shared place so the two platforms cannot drift.
- **`.fdx` export moves behind Pro** on the Mac: without Pro, the Maker's Final Draft button opens the paywall. PDF export stays free.
- Use the repo's `CutTO.storekit` configuration for local testing on the Mac scheme.

### Acceptance
- No key, or offline: the house chair answers, or the table states that it cannot.
- A laid proposal appears in the saved file as a `[[room: …]]` note. KEEP leaves a plain script line; FLICK removes the line; the rest of the file is byte-identical either way.
- The `.room` file written by the Mac loads in the shared RoomStore unchanged (round trip).
- The eleventh ask without Pro raises the paywall; after a StoreKit test purchase, asks continue and `.fdx` export works.
- A search of logs and files for the key's prefix finds nothing.
- The real Claude call cannot be tested without the owner's key; say so in the report rather than faking it.

### After Phase 5
- Stop for review. The Mac is then feature-complete against this brief.
- **Next, not now — do not build:** "the open table". CutTO would offer its script to the writer's own AI app over MCP (read the scene, read the CROW card, propose a line as blue ink), so the writer's subscription does the talking. The owner will scope this separately.
