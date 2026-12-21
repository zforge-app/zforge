# iPhone and iPhone Duo mockups

Visual exploration for the iPhone version of Zforge (see "iOS and iPadOS versions" in `Documentation/Requirements/PRODUCT-REQUIREMENTS.md`).

**Current direction (user decision, 2026-12-10):** `archive-centric-iphone-mock.html`, a self-contained interactive mock of the archive-centric model: the system document launch scene branded for Zforge with the system browser embedded, Zforge's actions in the browser's menus, and Zforge's own archive screen. The experimental branch implements its core. `in-app-settings-iphone-mock.html` is the reviewed mock of Zforge's own Settings sheet (2026-12-10). The pages below explored a file-manager model that iOS cannot support without showing other apps' folders as “Documents”; keep them for components and styling, not for structure.

[Selection actions](selection-actions-iphone-mock.html) compares the current browser controls with a single Zforge button on iPhone and iPad. Design exploration only: the user then chose a Zforge button that opens a sheet, plus the long-press menu (ZF-119, 2026-12-21; see CURRENT-STATE).

Open the pages in a browser, in this order:

1. `iphone-duo-mocks.html` — sizes, bar rules, the base screens on iPhone, Duo closed and Duo open. Self-contained.
2. `iphone-duo-browse.html` — locations, Recents, Tags, the four view modes, search, selection, context menus, Get Info, Edit Tags, empty states.
3. `iphone-duo-archives.html` — passwords, extraction, compression, profiles, split volumes, changing archives, write-back of inner archives, validation.
4. `iphone-duo-app.html` — Settings, About, Acknowledgments, the Share/Action extension in Files, dark mode.

Pages 2 to 4 share `mock-kit.css` and `mock-kit.js`, which hold the approved style of page 1: Liquid Glass only on the control layer, tab bar for navigation and toolbar for actions, and the iPhone Duo side strip. Change a shared component there, not in a page.

Point sizes of the iPhone Duo displays are not published by Apple; the mockups assume @3x (466 × 678 pt outer, 890 × 626 pt inner).

The iPad mockups are in `../iPadMocks/`. The compact-width layouts of both sets are meant to match.
