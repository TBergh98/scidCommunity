# Restyle proof of concept: what it taught

`plugins/40_modern-look.tcl` adds two themes, `modern-light` and
`modern-dark`, to Options > Theme. It is a plugin on purpose: it changes no
file of the application, a user who never picks the theme sees nothing, and
deleting the file removes it. `tests/tcl/modern_look_tk.tcl` (223 checks, in
CI under Xvfb) covers it.

This page is the log of what came up while building it, written as rules:
"if we want X, the risk is Y, do Z".

## How it was checked, and what it was not

- Built on `origin/github` (`5c912dc`), which is behind upstream: the
  session could not reach `whelanh/scidCommunity`. Re-check on a fresh base.
- Linux, Xvfb. The first round of screenshots used a Tcl/Tk 8.6.15 built from
  source **without Xft**: bitmap fonts, no anti-aliasing, a "stair-step" look
  that is not what the plugin does and not what Windows shows. Later ones use
  conda-forge's `tk-8.6.13-xft` package (Tcl/Tk with Xft, relinked into Scid),
  with Inter as the UI font. The fonts still are not Segoe UI, so letter
  shapes and widths differ from Windows; the font *choice* code is tested with
  stand-in fonts.
- **Not tested**: Windows, macOS, Tcl 9.0, real HiDPI hardware, the Omarchy
  auto theme together with a saved modern theme.
- Screenshots and timings come from a throw-away driver (a plugin that opens
  windows and runs `import -window root`); it is not in the branch.

## Risk map

### Low risk: anything that is only `ttk::style`

Colours, padding, flat fields and headings, scroll bars, sashes, tab colours,
tree selection. All of it lives inside a theme, applies to every window at
once and is undone by choosing another theme. 78 checks build every ttk class
Scid uses (button, accent button, toolbutton, menubutton, entry, combobox,
spinbox, check, radio, scale, progress, scrollbar, separator, labelframe,
treeview, panedwindow, notebook) in both themes without an error.

- A saved `lookTheme` of ours is applied at start (the plugin runs after
  `start.tcl` first tried it): checked in the real app, dark icons included.
- `registerDarkTheme` is all it takes to get the light-on-dark toolbar icons.
- Name coupling: `board.tcl:3231` looks for the word "dark" in the theme name.
  `modern-dark` happens to satisfy it; the harness checks this.

### Medium risk, worth it: rounded corners (image elements)

Buttons and dock tabs are PNGs generated in memory (pure Tcl, a `zlib`
compressed RGBA image, so no asset and no licence question). Three traps, all
hit here:

1. **An image must be larger than two borders.** `-border {7 7 7 7}` on a
   14 px image leaves no stretchable middle and Tk draws nothing: only the
   four corner dots showed. `::modernLook::geometry` guards it; the harness
   checks the size and the centre pixel at three scales.
2. **An image element's padding defaults to its border.** Left alone, the 7 px
   border became 7 px of padding on every side: dialogs grew 10 to 17 %
   (Header Search 648x657 to 656x727, Material 578 to 678 wide). With
   `-padding 0` and the padding put in the style instead:

   | Dialog (96 dpi, Xvfb fonts) | stock `sand` | `modern-light` |
   | --- | --- | --- |
   | Header Search | 648 x 657 | 652 x 654 |
   | Board Search | 501 x 301 | 493 x 295 |
   | Material | 578 x 502 | 562 x 468 |
   | Game Finder | 526 x 427 | 567 x 418 |
   | Maintenance | 539 x 279 | 519 x 253 |

   Game Finder is 8 % wider; the cause was not looked for. Absolute numbers
   depend on the fonts; the point is that sizes must be re-measured after any
   padding change.
3. **Switching to a theme with image elements costs time per live button.**
   About 6 ms each, with 1 image or 5 in the element (measured both ways),
   so it is not the number of images. In the real app: 74 live buttons, 225
   ms; with the two search dialogs open (160), 0.9 to 1 s. Switching back to
   `sand` is 60 to 100 ms. Building 400 buttons: 331 ms against 49 ms.
   Treeview redraw is not affected (200 scrolls of 20 000 rows: 293 ms
   against 281). Startup: defining both themes takes 80 ms; the app already
   has `::deferredThemes` for image themes, which would remove that for
   people who never choose it. Not measured on Windows.

Also: the button is 19 px high with `{10 3}` against 29 for `clam`; `{10 4}`
was used. Corners are generated at an integer scale (`round(tk scaling / 1.33)`),
so 200 % is crisp, 150 % is approximate, and a DPI change after start leaves
stale images.

### Low risk: fonts, with one rule

Live `font_*` objects are changed and the saved ones are put back on leaving
the theme; nothing reaches `options.dat`. Rule: only a **stock** family is
replaced (`InitDefaultFonts` in `tcl/options.tcl`), because the options file
cannot tell a user's choice from a default. A user who set Calibri keeps
Calibri. Fonts are looked up by name, never bundled (licence, size).

### Low to medium risk: the dock tab menu

The arrows on "Move to ..." are added on the way to `tk_popup` (one global
wrapper that passes everything else through), so `::docking` is untouched.
It depends on the command strings of `::docking::manage_rightclick_`; the
harness fails if they change. Anything beyond that is **not low risk**:

- A drag-over **drop overlay** (drop zones at the four edges, as in VS Code)
  is the change that would make docking feel modern. It means new logic in
  `::docking::manage_motion_`, in the layout save and restore, and in a shared
  module. Medium to high risk, needs the maintainer first, and
  `layout_windows.tcl` already runs in CI to catch regressions.
- A **custom popup window** instead of the Tk menu: high risk. Focus, grab
  and placement differ per platform, and `tcl/hyprland-menus.tcl` exists
  because Tk menu windows already misbehave under a floating Hyprland.
- Title bars of undocked windows belong to the window manager. No Tk answer.

### Things that stay out of reach of a theme

- **Hard-coded colours**: 38 literals in 33 files under `tcl/`, plus the
  comment editor, which stays beige in `modern-dark` (seen in the dark
  screenshot). Each needs its own change, in the code, one by one.
- **Menus** take colours from the option database (done through
  `styleOption`), not shapes: on Windows and macOS the menu bar is native.
  Nothing here was tested on those.
- **Text and canvas widgets** (PGN, comment editor, board) ignore ttk
  styles.
- **Cards** (a framed, raised group) exist as `Card.TFrame` / `Card.TLabel`
  but nothing uses them yet; using them means touching each window's code.

## If this goes upstream

- The maintainer wants a Discussion first for anything that is not a bug.
  Screenshots with captions (before and after, light and dark, a dialog at
  800x480).
- Translations: this adds no strings. A restyle that changes labels or adds
  headings needs keys in all catalogues; German and Russian make tabs and
  buttons wider (8 tabs with such titles: notebook 794 px with `clam`, 830
  with `modern-light`).
- `plugins/README.md` says there is no stable plugin API. The plugin depends
  on `registerDarkTheme`, `styleOption`, `configure_menus`,
  `menuUpdateThemes`, the `font_*` names, `.ctxtMenu` and the commands of the
  dock menu. The harness reads the real sources and fails if any of them
  moves.
- Plugin files are sourced as UTF-8, a test file with `source` is not. Both
  are kept ASCII (`\uXXXX` escapes), and a check fails on any byte above 127.
- Inside braces Tcl does not turn `↑` into the arrow; a list or quotes
  does. The first draft of the menu code had this bug.
- Tk 9: only `zlib`, `binary encode base64`, `lmap`, `tailcall` and the
  usual ttk calls are used; CI's Tcl 9.0 run is the check, none was done
  here.

## Second round: contrast, weight, the main window, the PGN header

### The main window barely changes, and that is structural

A theme restyles ttk widgets. The main window is a canvas (the board), text
widgets (game info, PGN, comment), a tree view (game list) and a few toolbars:
the first three do not read ttk styles. What `modern-light` visibly changes
there is the tab strip, the toolbar buttons, the game list header and
selection, and the palette around the board. Anything more (the PGN header
below, a row style for the game list, a restyled game info panel) is code in
the window itself, one window at a time.

### Contrast, measured

WCAG 2.1: text 4.5:1, the border of a control 3:1 against what it sits on.
First palette, light: body text 14:1 (fine), but button face against window
1.10:1, entry against window 1.09:1, control border 1.49:1; dark: white on the
accent button 3.3:1. That is the "low contrast" feel, and it is not the text.
Fixed with two kinds of line: `line` (decoration) and `edge` (anything you
operate, 3.1 to 4.8:1 now), a darker accent for filled buttons (white on it
4.9 to 5.4:1) and a separate `ring` for focus and for accent-coloured text.
The harness computes every pair for both themes and fails below the limits.

### Weight

Tk fonts are normal or bold. Semibold exists only as a family of its own
(Segoe UI Semibold on Windows), so: headings, group titles and the accent
button are bold; tab labels use a semibold slot that is regular where no such
family is installed; menus use semibold where it exists and bold elsewhere.
**On Windows the menu bar and menus are drawn by the system and may ignore
`font_Menu`; not tested.** Bold was not applied to the general button text on
purpose (the whole UI turns heavy; the Xft screenshots read fine at regular
weight), a one-line change in `settings` if wanted.

### A PGN header that reads the game (ChessBase-like)

Scid prints the tags as `[Event "..."]` lines. Under a modern theme the header
is replaced after every `::pgn::Refresh 1` by a band that is laid out in
space instead of listed:

- **Wide window**: the players face each other across the result. White's
  name ends at a right tab stop, the result (large, accent colour) is
  centred, black's name starts at a left tab stop; the ratings sit under the
  names; the event line (event, place, date, round) and the opening (ECO code
  and name) are centred below. Tab stops are pixels from the window width,
  so they are recomputed on resize (only the header is redrawn, at most twice
  per refresh, never the game).
- **Narrow window** (a docked PGN pane, about 350 px): the names do not fit
  on either side of the result, so everything is centred and stacked: white,
  result, black, event line, opening. Decided by measuring the names.
- The band runs edge to edge (the text widget's own padding is 0, the moves
  get side margins from a tag), with a thin blank line above and below and a
  one-pixel hairline under it, so it reads as the head of the window and not
  as a box dropped into it. The band colour is the window colour nudged,
  not a contrasting panel.
- That margin tag has to sit below htext's `ipN` tags, which indent the
  variations: a Tk text tag made later wins, so at first it put every level of
  variations on the main line's left edge. The `ipN` margins are shifted by the
  body margin while the band is shown, and put back afterwards.
- Short header (the existing option, or a click on the header) leaves out the
  event line and the opening. `::modernLook::pgnHeader 0` gives Scid's lines
  back (with plain 10 px padding).

It is text, not widgets: an embedded frame would need its width kept equal to
the text's by hand, and it would stop being selectable and clickable.

Why it is feasible as a plugin: `::htext::display` puts the header in the
first range of the text tag `tag`, so it can be replaced without touching the
moves, whose `m_N` tags (click to navigate, current-move highlight) are
unaffected. Costs and limits:

- It wraps `::pgn::Refresh` (rename + new proc), the most fragile kind of
  plugin hook. Two things it relies on that no test can check without the C++
  side: the header is the first `tag` range, and `sc_game pgn -format color`
  still returns it as `<tag>...</tag>`. Seen working in the real app; the
  harness uses a stand-in for the markup.
- The opening name is cut out of `sc_eco summary` markup
  (`C68a <tab>[Name]`): the first entry for the code, which for a 3-letter
  ECO tag is not necessarily the name of the game's variation. Parsing markup
  is the weak point; a real `sc_eco` subcommand returning the name would fix it
  and is a C++ change.
- Player photos: Scid puts them in the header; the band has no room for them,
  so while it is on they are not shown (the option is untouched). Showing
  them in the band is possible and not done.
- The PGN viewer windows (`::pgnviewer`) are not covered.
- The comment colour in the dark theme is Scid's own PGN comment green and is
  hard to read on the dark background; it is a user option (Colors menu), not
  a theme matter.
- The menu bar of a secondary window (the PGN window's File/Display/Colors)
  keeps the old colours: `configure_menus` only updates `.menu`.
- Tcl regexp: a lazy quantifier is made greedy if the first quantifier of the
  expression is greedy. The ECO regexp uses `[^]]*` for that reason.

### Dark palette

The first dark theme was near black (window `#1f2229`, fields `#16181d`). It
is now after GitHub's "dimmed" dark: window `#22272e`, raised `#2d333b`, fields
`#1c2128`, text `#cdd9e5`, accent `#316dca` / `#539bf5`. Every pair still
passes the contrast limits (text 10.5:1, control borders 3.9:1, white on the
accent button 5.0:1).

## Third round: depth

The flat look came from three things: panes were drawn on the same colour as
the window, the lines between them were hairlines, and a key looked the same
pressed or not. All three are `ttk::style`, so a plugin can change them.

- **Panes as cards on a backdrop.** The new palette entry `well` is the
  colour of the backdrop (darker than `bg` in both themes). Every dock pane is
  a notebook, so its client area is now an image element (`Modern.client`): a
  1 px line, square top corners (the tabs sit on them), rounded bottom
  corners and a soft shadow below, generated at run time like the buttons.
  The margins that hold the backdrop and the shadow are the element's
  padding, so the pane's contents are inset by exactly that much. The sashes
  and `TPanedwindow` use `well`, so the gutter between two panes is the
  backdrop too. Preferences-style notebooks in dialogs get the same card.
- **Raised keys.** A button image can carry a lip: the 2 px along its bottom
  edge are a darker colour (`lip`, `accentLip`). Pressed and disabled buttons
  have none, so a press reads as the key going down.
- **The tab in front.** It is the colour of the pane, taller than the others
  (it grows up, not to the sides: see the close icon below), has a 3 px
  accent bar on top and bold
  full-contrast text. The tabs behind are darker than the pane, with a dark
  band along their top edge so they look sunk, and muted text. With two
  windows in one dock pane (Notation / Comment Editor) the front one is
  unmistakable at a glance.
- **Tab titles.** Bold (`ModernTab`, same size as the UI font so the labels
  do not get wider than the docked panes can take) with more padding.
- **The close icon of a dock tab.** `::docking::identify_tab_` takes the
  first 20 px of a tab (4 + the 16 px icon, neither scaled) as the icon. A
  12*scale px left padding put most of the icon outside that, and the front
  tab growing 2*scale px to the left moved it further. The left padding is
  now 2 px, unscaled, and the front tab does not grow sideways: the icon
  starts 3 px in at every scale. Cost: a tab with text and no icon (the
  Board tab, tabs in dialogs) has its text close to its left edge.

### What a plugin cannot do

- **The title bar of an undocked window belongs to the window manager** (or
  Windows, or macOS). Tk can ask for a title, not draw it. Redrawing it means
  `overrideredirect` plus a hand-made title bar, move/resize/snap/maximise
  logic and per-platform behaviour: high risk, not attempted.
- **Drop shadows of top-level windows** are the compositor's. Windows 11 and
  most Linux compositors already draw them; X without a compositor draws none
  and Tk cannot add one.
- **Inside a window** depth is possible, as above, but it is a cost: each
  card is a nine-patch the size of the pane.

### Measured: the cost of a card, and a trap

Tk tiles the stretchable middle of an image element. With a 4 px middle (what
the buttons use) a 500 px pane took thousands of tiles per redraw: switching
to the theme went from 5.0 s to 10.9 s in the same Xvfb session (software
rendering, 74 buttons live; the absolute numbers belong to that machine, the
ratio does not). With a 32 px middle it is 5.3 s against 5.0 s without cards.
The rule for any large image element: make the middle big, not the image
small.

Tests: 223 checks (`depth: ...` section: lip pixels at scales 1-3, card
pixels and shadow, palette relations, the pane inset by the card margins in
both themes). Not checked: Windows, macOS, Tcl 9.0, HiDPI hardware.

## Fourth round: windows that paint their own colours

A ttk theme reaches only ttk widgets. Many Scid windows draw with classic
`text`/`canvas` widgets and fixed colour names chosen for a white page
(`DodgerBlue3`, `blue`, `gray20`, `SeaGreen`...), so on the dark theme they
fall below 3:1 or disappear. A classic `text` created without `ttk_text` or
`applyThemeStyle` also keeps the system white background. The plugin fixes
these by wrapping the proc that builds the window (`::modernLook::wrap`, which
keeps the original in its own namespace) and re-colouring on every theme
change; outside the modern themes Scid's own colours come back.

Done so far (tested in `tests/tcl/modern_look_tk.tcl`):

- **Engine window**: best line, depth rules, stored scores; the stored
  evaluations pane takes the theme's field instead of staying white.
- **htext** (help, Game Info, crosstable, player info, reports, ECO): the
  colour tags and headings that `::htext::configureColors` does not already
  handle.
- **Lists in fixed colours** (Merge Game preview, file finder, tournament and
  player finders, statistics, ICCF and LSS): Blue, Red, DodgerBlue3 and the
  like, down to 1.3:1 on the dark page. One table names the widgets and the
  procs that fill them; a colour below 4.5:1 gets a readable tone of the same
  hue, also after a refresh, and Scid's comes back with another theme.
- **Tree window**: its line colours, and the book window's pixel of air
  between rows.
- **Board window**: the bookmark and previous/next game buttons (16 px, black
  on the dark theme because they use `img/buttons` instead of the per-theme
  `::icon::` set) become 24 px keys just above the board, in row 2 of its
  grid: bookmarks at its left edge, previous and next at its right edge, and
  Scid's strip goes away. A first version put them in side columns:
  `::board::resizeAuto` subtracts every column, so in a pane narrower than
  tall the board lost about 140 px that the classic themes keep. A row costs
  height instead, the strip's own row given back.

- **Comments** (Notation, Comment Editor, info bar, Game Info): the user's
  own text is amber (`comment`, 10.1:1 dark, 7.5:1 light), the review's
  green (`spanReview`, 8.2:1 dark, 4.7:1 light) and the coach's a muted blue
  (`spanCoach`, 5.5:1 and 4.9:1). A muted green (5.5:1) was tried on the dark
  page and was hard to read. Amber stays apart from both under simulated red,
  green and blue colour blindness; amber and the dark theme's green are
  closest for red-blind readers. The review and
  the coach write their colour into the comment as a span; it is replaced on
  screen only and the game keeps Scid's. Any other span colour is the user's:
  shown as picked where it reaches 4.5:1 on that widget, otherwise mixed with
  just enough white or black.
  Limits: the editor's palette green is the review's `#008000`, so it is shown
  as the review's. Generated text that Scid writes without a span (engine
  names and copied lines, threat probe, exercise marks, merge details, mask
  text, tournament notes) cannot be told from typed text and is amber too.
- **RTF export** writes the default comment colour as Scid's own green, not
  the theme's: the page is white.
- **Selection in every text widget**: Tk ranks `sel` below any tag made after
  it, so coloured text kept its colour on the selection's blue (1.11:1 for the
  review's green). `sel` now goes on top under both modern themes: white on
  the accent, 4.64:1 dark, 5.43:1 light, the same without the focus. Scid's
  own themes have the same defect and are left as they are.

Still open, by likely impact on a training layout (all checked in the source,
none fixed):

1. **Game list** (`tcl/windows/gamelist.tcl:810`): current row `steelBlue`,
   sort arrows `DodgerBlue3`.
2. **Graphs** (`tcl/tools/graphs.tcl:364, 552, 1028, 1326...`): fixed
   `lightYellow`/`white` backgrounds, a light block on the dark theme.
3. **Filter statistics** (`tcl/windows/stats.tcl:262`), **player finder** and
   **tournament finder** (`pfinder.tcl:49-52`, `tourney.tcl:56-61`), **file
   finder** (`tcl/file/finder.tcl:55-61`): fixed blues, greens,
   `firebrick3`, `lightSteelBlue` headings.
4. **Opening trainer and tactics** (`tcl/tools/opening.tcl:478-481, 699`;
   `tcl/tools/tactics.tcl:277, 335`): `green/yellow/red/white/linen` labels,
   a `text` forced white.
5. **Progress bars** drawn on `-bg white` canvases (maint, spellchk, import,
   board and material search, optable, misc): short-lived, low priority.
6. **Classic `text` widgets that never take the theme** (lichess_eval,
   lichess_puzzles, CQL query, ICCF/LSS messages, maint): white blocks.
7. **htext highlight backgrounds** (`bgYellow`, `bgLightBlue`...) and the
   link hover (yellow): left as they are, rare.
