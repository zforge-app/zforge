# iPhone and iPhone Duo mockups

Visual exploration for the planned iPhone version of Zforge (see "iOS and iPadOS versions — planned" in `Documentation/Requirements/PRODUCT-REQUIREMENTS.md`). Nothing here is implemented, and these pages do not change the current state.

Open the pages in a browser, in this order:

1. `iphone-duo-mocks.html` — sizes, bar rules, the base screens on iPhone, Duo closed and Duo open. Self-contained.
2. `iphone-duo-browse.html` — locations, Recents, Tags, the four view modes, search, selection, context menus, Get Info, Edit Tags, empty states.
3. `iphone-duo-archives.html` — passwords, extraction, compression, profiles, split volumes, changing archives, write-back of inner archives, validation.
4. `iphone-duo-app.html` — Settings, About, Acknowledgments, the Share/Action extension in Files, dark mode.

Pages 2 to 4 share `mock-kit.css` and `mock-kit.js`, which hold the approved style of page 1: Liquid Glass only on the control layer, tab bar for navigation and toolbar for actions, and the iPhone Duo side strip. Change a shared component there, not in a page.

Point sizes of the iPhone Duo displays are not published by Apple; the mockups assume @3x (466 × 678 pt outer, 890 × 626 pt inner).

The iPad mockups are in `../iPadMocks/`. The compact-width layouts of both sets are meant to match.
