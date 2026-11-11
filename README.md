# CutTO v0.2 — the Ulysses-grade build

A screenplay app for the iPhone Duo. One writer, one opinion, zero settings.
Scripts are plain `.fountain` files; the library is one real folder; the design
follows the CutTO Design System (paper / desk / glass).

## What v0.2 adds over v0.1

- **Three sliding panes** (`NavigationSplitView`): the Stack (library) ▸ the
  Companion (Scenes / Drafts / CROW) ▸ the Page. Unfolded: Companion + Page
  split at the hinge; folded: the Page takes the whole display.
- **The Stack** — an in-app library: point CutTO at one folder once (your
  iCloud folder where reMarkable drafts land); scripts render as title-page
  cards; **FADE IN:** creates a new file in that folder. Everything stays a
  plain file on disk.
- **The glass Margin** — a real material capsule at the page's right edge:
  library, find (system find-in-text), share the file, the blue draft chip.
- **The quiet page** — start typing and the Margin folds to a disc; it
  returns when the keyboard drops or you tap the disc.
- **Pinch to zoom** the page (0.75×–1.8×) — zoom is physical, not a setting.
- **CROW cards** — Character / Relationship / Objective / Where per scene,
  pinned as a Fountain note under the slugline (`[[CROW | …]]`). Plain text,
  round-trips through the reMarkable, never prints.
- **UIDocument under the hood** — coordinated, autosaving, iCloud-safe.

Still to come (v0.3+): sealing + the Reel, pagination + PDF/FDX (the Maker),
the element bar, true US-Letter page geometry.

## Build it

1. Unzip, open `CutTO.xcodeproj` in Xcode 16+ (27.1 for the Duo simulator).
2. Target **CutTO → Signing & Capabilities → Team** = your Apple ID
   (your *Personal Team* if a shared team is full). Change a letter in the
   bundle id if it collides.
3. Optional: drop the four **Courier Prime** TTFs into `CutTO/Fonts/`
   (names in the note there). Falls back to Courier New without them.
4. Run ⌘R on the Duo simulator; then on the device (Developer Mode on,
   trust the cert under VPN & Device Management).
5. First launch: **Choose your scripts folder** → pick the iCloud folder
   with your `.fountain` files. That choice is the whole setup.

## If the project file won't open (fallback)

Xcode → New → iOS App (SwiftUI), name CutTO, delete the template sources,
drag the `CutTO/` folder in (Copy items), set Build Settings → Info.plist
File = `CutTO/Info.plist`, Generate Info.plist = No. Run.

## Where things live

```
CutTO/
  CutTOApp.swift              app entry
  RootView.swift              the three panes; folded = full-screen Page
  Library/LibraryStore.swift  the folder bookmark + scan (titles, authors, dates)
  Library/StackView.swift     the Stack — title-page cards, FADE IN:
  Document/EditorModel.swift  UIDocument (coordinated autosave) + observable model
  Fountain/FountainParser.swift  element classifier + scene index
  Fountain/FountainCrow.swift    CROW notes under sluglines
  Editor/EditorScreen.swift   PageContainer — page + glass Margin + quiet fold
  Editor/PageTextView.swift   the page: live formatting, pinch zoom, find, keyboard
  Editor/CompanionPane.swift  Scenes / Drafts / CROW tabs
  Editor/SceneRail.swift      the Scenes list
  Design/Tokens.swift         colors, Courier, metrics — mirrors the design system
  Fonts/                      drop Courier Prime TTFs here
  Info.plist                  document types, fonts
```
