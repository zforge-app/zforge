# iPad mockups

Visual exploration for the planned iPad version of Zforge (see "iOS and iPadOS versions — planned" in `Documentation/Requirements/PRODUCT-REQUIREMENTS.md`). Nothing here is implemented, and these pages do not change the current state. Interface text is in English, taken from the Mac String Catalog (translated from the first Brazilian Portuguese draft on 2026-12-09, when the user decided that docs and mockups use English); strings that do not exist there are marked "New" on the pages. The apps ship in the same 21 languages as the Mac.

Open the pages in a browser, in this order:

1. `ipad-mocks.html` — the approved style: landscape, portrait, keyboard and trackpad, resizable windows, compact width, Apple Pencil, and the Mac-to-iPad summary.
2. `ipad-mocks-browse.html` — the four view modes in both widths, search, Recents, Tags, first launch and "Add Location…", the sidebar over the content in portrait, context menus, Get Info, Edit Tags, empty states.
3. `ipad-mocks-operations.html` — password sheet, extraction, custom compression, compression profiles, split volumes, adding to archives (drag and drop between windows and from Files), write-back of inner archives, validation.
4. `ipad-mocks-system.html` — in-app Settings, the page in the system Settings, About, Acknowledgments, the Share action in Files, dark mode, the coverage table (Mac screen → iPad screen) and the open questions.

All pages share `mock-kit.css` and `mock-kit.js`, which hold the approved style and the HIG corrections. Change a shared component there, not in a page. Every colour of a mock is a CSS variable, so `.dark` redraws any mock in dark mode.

The iPhone mockups are in `../iPhoneMocks/`. The compact-width layouts of both sets are meant to match.
