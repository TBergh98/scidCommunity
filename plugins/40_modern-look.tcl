###
### 40_modern-look.tcl: proof of concept, a "modern look" as a plugin.
### Copyright (C) 2026 Tommaso Bergamasco
### SPDX-License-Identifier: GPL-2.0-or-later
###
### Adds two themes, "modern-light" and "modern-dark", to Options > Theme and
### nothing else: no existing theme, option or saved layout is changed, and a
### user who never picks one of them sees no difference. Everything is drawn
### at run time from the palettes below, so no image or font ships with it.
###
### While one of its themes is active:
###   - buttons and dock tabs have rounded, anti-aliased corners (small PNGs
###     generated in memory), plus an Accent.TButton style for primary actions;
###   - entries, scroll bars, tree headings, group boxes and sashes are flat,
###     with borders on anything you operate at 3:1 contrast or better;
###   - headings, group titles and the accent button are bold, tab labels
###     semibold where the platform has such a family, menus regular;
###   - the PGN and book text get a little line spacing, and colours (comments,
###     NAGs, book moves) that stay readable on the theme's page;
###   - comments the user typed stand out, the ones the review and the coach
###     wrote are quieter, and a colour picked by hand is shown lighter or
###     darker where the page would hide it (the game keeps its own colours);
###     selected text takes the selection colours whatever colour it has;
###   - the UI font is the first installed one of a short list (the user's own
###     font settings are saved untouched and put back on leaving the theme);
###   - the PGN window shows the game's players, ratings, result, event, date
###     and opening as a header band instead of [Tag "value"] lines
###     (::modernLook::pgnHeader 0 turns that off);
###   - the right-click menu of a dock tab gets arrows on its "Move to" entries.
###
### To try it, copy this file into the plugins folder of the user folder (see
### plugins/README.md) and pick a theme in Options > Theme. What it taught is in
### docs/restyle-poc-findings.md.
###

namespace eval ::modernLook {

  variable themes {modern-light modern-dark}

  # Surfaces go from the window (bg) to the raised parts; "field" is the part
  # the user types into. Two kinds of line: "line" is decoration (panes, tab
  # outlines, separators) and "edge" is the border of something you operate
  # (buttons, entries, check boxes), which has to reach 3:1 against the surface
  # it sits on. "ring" is the focus colour, "card" the PGN header band.
  # "cardLine" outlines the panes and tabs against the backdrop ("well"): it
  # has to be darker than the backdrop in light, lighter in dark, or the panes
  # melt into it. comment/nag replace Scid's default PGN colours: comment is
  # the user's own text and the strongest colour after the moves, span* the
  # review's and the coach's, quieter. The dark theme's review green is a light
  # one on purpose: a muted green was hard to read there. book* the
  # colours of the book window's moves, pv*/evalScore the engine window's,
  # ht_<tag> the htext tags (help, game info, crosstable...), tr_<tag> the
  # tree window's; the light ones are Scid's own.
  # tests/tcl/modern_look_tk.tcl computes the contrast of every pair.
  variable palette
  set palette(modern-light) {
    bg #fbfcfd  raised #ffffff  field #ffffff  line #d5dbe3  edge #7d8799
    text #1b2230  muted #4a5468  accent #2563d9  accentHover #1d4fb8
    accentText #ffffff  ring #2563d9  card #f3f6fa
    tabIdle #cfd7e2  hover #e4eaf6  press #cfd9ee  disabledText #868e9c
    well #dce3ec  cardLine #a3adbc  lip #aab3c2  accentLip #1a469c  shadow 0.18
    comment #8a3f00  nag #b35900
    spanReview #3f8062  spanCoach #4f70b0
    bookRed #cd0000  bookGreen #008b00  bookBlue #0000cd  bookHdr #666666
    pvBest #1874cd  pvRule #bebebe  evalScore #0000ff
    ht_blue #3a5fcd  ht_darkblue #1874cd  ht_green #008000  ht_cyan #007000
    ht_maroon #990000  ht_red #ff0000
    tr_bluefg #1874cd  tr_greenfg #2e8b57  tr_redfg #ff0000
  }
  # GitHub-like: a slate blue, lighter than a near-black dark
  set palette(modern-dark) {
    bg #2c384b  raised #35445b  field #253144  line #425169  edge #93a1b7
    text #e8eef6  muted #b3c0d1  accent #3572d6  accentHover #2b62bd
    accentText #ffffff  ring #74bcff  card #324057
    tabIdle #222b3a  hover #3b4b64  press #465a7a  disabledText #8896ab
    well #1a2230  cardLine #5c6e8a  lip #151b26  accentLip #23539f  shadow 0.50
    comment #ffe07a  nag #f4aa5c
    spanReview #86e09a  spanCoach #8aa9dc
    bookRed #ffa198  bookGreen #86e09a  bookBlue #85c0ff  bookHdr #b3c0d1
    bookNext #2d4872
    pvBest #85c0ff  pvRule #8896ab  evalScore #85c0ff
    ht_blue #85c0ff  ht_darkblue #85c0ff  ht_green #86e09a  ht_cyan #86e09a
    ht_maroon #ffa198  ht_red #ffa198
    tr_bluefg #85c0ff  tr_greenfg #86e09a  tr_redfg #ffa198
  }
  # The colours Scid stores in the text of a generated comment
  # (tcl/tools/comment_colors.tcl), by the palette key that replaces them on
  # screen.
  variable scidSpans {spanReview #008000 spanCoach #3b82f6}
  # Scid's own PGN colours (tcl/options.tcl), put back outside these themes
  variable scidPgn {comment #008b00 nag #cf6403}
  # What earlier versions of these themes used: options.dat may hold one, and
  # it is no more the user's choice than the present ones
  variable pastPgn {comment {#1a7f37 #86e09a} nag {}}

  # UI and fixed fonts, first installed one wins. Nothing is bundled.
  variable uiFonts {{Segoe UI Variable Text} {Segoe UI} {SF Pro Text} Inter
    {Noto Sans} {DejaVu Sans}}
  variable fixedFonts {{Cascadia Mono} Consolas {SF Mono} Menlo
    {JetBrains Mono} {DejaVu Sans Mono}}

  variable semiFonts {{Segoe UI Semibold}}
  variable savedFonts {}
  # set to 0 to keep Scid's own PGN header lines under a modern theme
  variable pgnHeader 1
  # side margin of the moves when the header band runs edge to edge
  variable bodyMargin 14
  # left padding of a tab in pixels, not scaled (see settings)
  variable tabPadLeft 2

  ##############################################################################
  # Rounded shapes. Tk 8.6 photo images take only whole-pixel transparency from
  # `image put`, so anti-aliased corners are made as a PNG with an alpha channel
  # and handed to Tk as base64 data.
  ##############################################################################
  proc chunk {type data} {
    set body $type$data
    return [binary format Ia*I [string length $data] $body [zlib crc32 $body]]
  }

  # rgba is a flat list of bytes, 4 per pixel, row by row
  proc png {w h rgba} {
    set raw ""
    for {set y 0} {$y < $h} {incr y} {
      append raw \x00 [binary format c* [lrange $rgba [expr {4 * $w * $y}] \
          [expr {4 * $w * ($y + 1) - 1}]]]
    }
    return "\x89PNG\r\n\x1a\n[chunk IHDR [binary format IIccccc $w $h 8 6 0 0 0]][chunk IDAT [zlib compress $raw]][chunk IEND {}]"
  }

  proc rgb {c} {
    scan $c "#%2x%2x%2x" r g b
    return [list $r $g $b]
  }

  # A w x h image holding a rounded rectangle of radius r, filled with $fill and
  # outlined with a line bw px wide. The shape is $cut px taller than the image
  # when $cut > 0, so the bottom edge is open: that makes a tab. Coverage comes
  # from the signed distance to the shape at each pixel centre.
  #
  # With $lip (a colour) and $lipPx > 0 the bottom edge is thicker and darker,
  # the way a raised key is: the pixels within lipPx of the bottom edge take
  # the lip colour.
  #
  # With $top (a colour) and $topPx > 0 the topmost topPx rows take that
  # colour, following the rounded corners: a bar along the top edge.
  proc roundedImage {w h r fill line {cut 0} {bw 1} {lip ""} {lipPx 0} {top ""} {topPx 0}} {
    lassign [rgb $fill] fr fg fb
    lassign [rgb $line] lr lg lb
    if {$lip ne ""} { lassign [rgb $lip] pr pg pb }
    if {$top ne ""} { lassign [rgb $top] tr tg tb }
    set H [expr {$h + $cut}]
    set px {}
    for {set y 0} {$y < $h} {incr y} {
      for {set x 0} {$x < $w} {incr x} {
        set qx [expr {abs($x + 0.5 - $w / 2.0) - ($w / 2.0 - $r)}]
        set qy [expr {abs($y + 0.5 - $H / 2.0) - ($H / 2.0 - $r)}]
        set d [expr {hypot(max($qx, 0.0), max($qy, 0.0))
            + min(max($qx, $qy), 0.0) - $r}]
        set outer [expr {min(1.0, max(0.0, 0.5 - $d))}]
        set inner [expr {min(1.0, max(0.0, 0.5 - ($d + $bw)))}]
        set cr [expr {$lr + ($fr - $lr) * $inner}]
        set cg [expr {$lg + ($fg - $lg) * $inner}]
        set cb [expr {$lb + ($fb - $lb) * $inner}]
        if {$lip ne "" && $lipPx > 0} {
          # the shape moved up by lipPx: what it no longer covers is the lip
          set qy2 [expr {abs($y + 0.5 + $lipPx - $H / 2.0) - ($H / 2.0 - $r)}]
          set d2 [expr {hypot(max($qx, 0.0), max($qy2, 0.0))
              + min(max($qx, $qy2), 0.0) - $r}]
          set a [expr {min(1.0, max(0.0, 0.5 + $d2))}]
          set cr [expr {$cr + ($pr - $cr) * $a}]
          set cg [expr {$cg + ($pg - $cg) * $a}]
          set cb [expr {$cb + ($pb - $cb) * $a}]
        }
        if {$top ne "" && $topPx > 0} {
          set a [expr {min(1.0, max(0.0, $topPx - $y))}]
          set cr [expr {$cr + ($tr - $cr) * $a}]
          set cg [expr {$cg + ($tg - $cg) * $a}]
          set cb [expr {$cb + ($tb - $cb) * $a}]
        }
        lappend px [expr {int($cr + 0.5)}] [expr {int($cg + 0.5)}] \
            [expr {int($cb + 0.5)}] [expr {int(255 * $outer + 0.5)}]
      }
    }
    return [image create photo -format png \
        -data [binary encode base64 [png $w $h $px]]]
  }

  # The client area of a notebook (a dock pane) as a card standing on the
  # backdrop: a rectangle with square top corners (the tabs sit on them),
  # rounded bottom corners of radius rb, a 1 px line, and a soft shadow that
  # falls below it. It sits m px in from the left and right edges of the image
  # and mb px above the bottom one; the margins hold the backdrop and the
  # shadow, which is black with opacity $sh at its darkest.
  proc cardImage {w h m mb rb fill line sh} {
    lassign [rgb $fill] fr fg fb
    lassign [rgb $line] lr lg lb
    set x0 $m
    set x1 [expr {$w - $m}]
    set y1 [expr {$h - $mb}]
    set cx [expr {($x0 + $x1) / 2.0}]
    set cy [expr {$y1 / 2.0}]
    set hx [expr {($x1 - $x0) / 2.0}]
    set hy [expr {$y1 / 2.0}]
    set drop [expr {$mb * 0.3}]
    set blur [expr {$mb * 0.5}]
    set px {}
    for {set y 0} {$y < $h} {incr y} {
      for {set x 0} {$x < $w} {incr x} {
        # signed distance to the card, and to the card moved down by $drop
        foreach {name dyy} [list d 0.0 ds $drop] {
          set py [expr {$y + 0.5 - $dyy}]
          set r [expr {$py > $cy ? $rb : 0.0}]
          set qx [expr {abs($x + 0.5 - $cx) - ($hx - $r)}]
          set qy [expr {abs($py - $cy) - ($hy - $r)}]
          set $name [expr {hypot(max($qx, 0.0), max($qy, 0.0))
              + min(max($qx, $qy), 0.0) - $r}]
        }
        set outer [expr {min(1.0, max(0.0, 0.5 - $d))}]
        set inner [expr {min(1.0, max(0.0, 0.5 - ($d + 1)))}]
        set fall [expr {$ds <= 0 ? 1.0 : max(0.0, 1.0 - $ds / $blur)}]
        set shadow [expr {$sh * $fall * $fall}]
        set alpha [expr {$outer + $shadow * (1.0 - $outer)}]
        if {$alpha <= 0} {
          lappend px 0 0 0 0
          continue
        }
        set cr [expr {($lr + ($fr - $lr) * $inner) * $outer / $alpha}]
        set cg [expr {($lg + ($fg - $lg) * $inner) * $outer / $alpha}]
        set cb [expr {($lb + ($fb - $lb) * $inner) * $outer / $alpha}]
        lappend px [expr {int($cr + 0.5)}] [expr {int($cg + 0.5)}] \
            [expr {int($cb + 0.5)}] [expr {int(255 * $alpha + 0.5)}]
      }
    }
    return [image create photo -format png \
        -data [binary encode base64 [png $w $h $px]]]
  }

  # One step per 96 dpi, so the line stays one logical pixel on HiDPI screens.
  proc scale {} {
    return [expr {max(1, int(round([tk scaling] / 1.3333)))}]
  }

  ##############################################################################
  # The themes
  ##############################################################################

  # Corner radius, border (the part of a button image that does not stretch)
  # and image size for scale s. The stretchable middle is what is left of the
  # image after the borders: with no middle Tk draws nothing at all, so the
  # image is always larger than two borders.
  proc geometry {s} {
    set r [expr {6 * $s}]
    set b [expr {$r + $s}]
    return [list $r $b [expr {2 * $b + 4 * $s}]]
  }

  # Margins of the pane card (sides, bottom), its corner radius, and the
  # size of the image: the corners are the part that does not stretch.
  proc cardGeometry {s} {
    set m [expr {3 * $s}]
    set mb [expr {5 * $s}]
    set rb [expr {6 * $s}]
    # Tk tiles the stretchable middle of an image element; a big pane would
    # take thousands of tiles a redraw if the middle were a few pixels, so the
    # middle is 32 px.
    return [list $m $mb $rb [expr {2 * ($m + $rb) + 32 * $s}] \
        [expr {$s + $mb + $rb + 32 * $s}]]
  }

  proc define {name} {
    variable palette
    foreach {k v} $palette($name) { set c($k) $v }
    set s [scale]
    lassign [geometry $s] r b sz
    # raised buttons carry a darker lip along the bottom edge; pressed and
    # disabled ones are flat
    foreach {key fill line lip} [list \
        bn $c(raised) $c(edge) $c(lip)   ba $c(hover) $c(edge) $c(lip) \
        bp $c(press) $c(edge) {}         bd $c(bg) $c(line) {} \
        bf $c(raised) $c(ring) $c(lip) \
        an $c(accent) $c(accent) $c(accentLip) \
        aa $c(accentHover) $c(accentHover) $c(accentLip) \
        ad $c(raised) $c(line) {}] {
      set img($key) [roundedImage $sz $sz $r $fill $line 0 $s $lip [expr {2 * $s}]]
    }
    # a dock pane as a card on the backdrop
    lassign [cardGeometry $s] m mb rb cw ch
    set img(cl) [cardImage $cw $ch $m $mb $rb $c(bg) $c(cardLine) $c(shadow)]
    # The tab in front is the colour of the pane with an accent bar on top and
    # stands taller than the others. The ones behind are darker than the pane
    # and sunk: a dark band along their top edge.
    foreach {key fill topc topPx} [list ti $c(tabIdle) $c(lip) [expr {2 * $s}] \
        th $c(hover) $c(lip) [expr {2 * $s}] ts $c(bg) $c(ring) [expr {3 * $s}]] {
      set img($key) [roundedImage [expr {$sz + 4 * $s}] [expr {$sz + 4 * $s}] \
          $r $fill $c(cardLine) $r $s {} 0 $topc $topPx]
    }

    ttk::style theme create $name -parent clam
    ttk::style theme settings $name [list ::modernLook::settings $name \
        [array get c] [array get img] $b $s]
    if {$name eq "modern-dark"} { registerDarkTheme $name }
  }

  # Run inside `ttk::style theme settings`, so every ttk::style call below
  # belongs to the theme being defined.
  proc settings {name cl il b s} {
    array set c $cl
    array set img $il
    set bb [list $b $b $b $b]

    ttk::style configure . -background $c(bg) -foreground $c(text) \
        -bordercolor $c(line) -darkcolor $c(line) -lightcolor $c(line) \
        -troughcolor $c(raised) -fieldbackground $c(field) \
        -selectbackground $c(accent) -selectforeground $c(accentText) \
        -insertcolor $c(text) -focuscolor $c(ring) -arrowcolor $c(muted) \
        -insertbackground $c(text)
    # (ttk ignores -insertbackground; applyThemeStyle copies it onto the
    # classic text widgets, whose cursor would be black on a dark page)
    ttk::style map . -foreground [list disabled $c(disabledText)] \
        -background [list disabled $c(bg) active $c(bg)] \
        -selectbackground [list !focus $c(accent)] \
        -selectforeground [list !focus $c(accentText)]

    # Buttons: one rounded image element per state.
    ttk::style element create Modern.button image \
        [list $img(bn) disabled $img(bd) pressed $img(bp) active $img(ba) \
        focus $img(bf)] -border $bb -padding 0 -sticky nsew
    ttk::style element create Modern.accent image \
        [list $img(an) disabled $img(ad) pressed $img(aa) active $img(aa)] \
        -border $bb -padding 0 -sticky nsew
    foreach {style el} {TButton Modern.button Accent.TButton Modern.accent} {
      ttk::style layout $style [list $el -sticky nswe -children {
        Button.padding -sticky nswe -children {Button.label -sticky nswe}}]
    }
    ttk::style configure TButton -anchor center -width -9 -padding {10 4}
    ttk::style configure Accent.TButton -font ModernBold -foreground $c(accentText) \
        -anchor center -width -9 -padding {10 4}
    ttk::style map Accent.TButton -foreground [list disabled $c(muted)]
    ttk::style layout TMenubutton [list Modern.button -sticky nswe -children {
      Menubutton.padding -expand 1 -sticky we -children {
        Menubutton.indicator -side right
        Menubutton.label -side right -expand 1 -sticky we}}]
    ttk::style configure TMenubutton -padding {10 4} -arrowcolor $c(muted)

    # Toolbar buttons stay flat; only the hover and pressed states show.
    ttk::style configure Toolbutton -padding 3 -relief flat -borderwidth 1 \
        -bordercolor $c(bg) -lightcolor $c(bg) -darkcolor $c(bg)
    ttk::style map Toolbutton \
        -background [list pressed $c(press) selected $c(press) active $c(hover)] \
        -bordercolor [list pressed $c(edge) selected $c(edge) active $c(edge)] \
        -lightcolor [list pressed $c(press) selected $c(press) active $c(hover)] \
        -darkcolor [list pressed $c(press) selected $c(press) active $c(hover)] \
        -relief [list disabled flat selected flat pressed flat active flat]

    # Dock tabs and every other notebook. The tab image is open at the bottom
    # and the selected tab grows 2 px down over the pane's top line, so it
    # looks joined to the pane.
    ttk::style element create Modern.tab image \
        [list $img(ti) selected $img(ts) active $img(th)] \
        -border [list $b $b $b 0] -padding 0 -sticky nsew
    ttk::style layout TNotebook.Tab [list Modern.tab -children {
      Notebook.padding -side top -children {
        Notebook.focus -side top -children {
          Notebook.label -side top -sticky {}}}}]
    # The pane under the tabs is a card standing on the backdrop (`well`).
    lassign [cardGeometry $s] m mb rb cw ch
    ttk::style element create Modern.client image $img(cl) \
        -border [list [expr {$m + $rb}] $s [expr {$m + $rb}] [expr {$mb + $rb}]] \
        -padding [list [expr {$m + $s}] $s [expr {$m + $s}] [expr {$mb + $s}]] \
        -sticky nsew
    ttk::style layout TNotebook {Modern.client -expand 1}
    ttk::style configure TNotebook -background $c(well) -bordercolor $c(line) \
        -lightcolor $c(well) -darkcolor $c(well) -tabmargins [list [expr {$m + 2*$s}] \
        $s 0 0]
    # Tight vertically: the panes under the tabs get the height. The tab in
    # front still stands 4 px taller than the ones behind.
    # The left side is tight on purpose: ::docking::identify_tab_ takes the
    # first 20 px of a tab (4 + the 16 px icon, neither scaled) as the close
    # or menu icon. With tabPadLeft px, plus the 1 px focus element, the icon
    # sits wholly inside that at every scale; for the same reason the tab in
    # front grows up and down but not to the sides (that moved its icon
    # right by 2*s px).
    variable tabPadLeft
    ttk::style configure TNotebook.Tab -padding [list $tabPadLeft \
        [expr {2*$s}] [expr {12*$s}] [expr {2*$s}]] -foreground $c(muted) -font ModernTab
    ttk::style map TNotebook.Tab -foreground [list selected $c(text) \
        active $c(text)] -padding [list selected [list $tabPadLeft \
        [expr {4*$s}] [expr {12*$s}] [expr {2*$s}]]] \
        -expand [list selected [list 0 [expr {2*$s}] 0 [expr {2*$s}]]]

    # Fields.
    foreach w {TEntry TCombobox TSpinbox} {
      ttk::style configure $w -fieldbackground $c(field) -foreground $c(text) \
          -bordercolor $c(edge) -lightcolor $c(field) -darkcolor $c(field) \
          -padding {3 1} -insertcolor $c(text)
      ttk::style map $w -bordercolor [list focus $c(ring)] \
          -lightcolor [list focus $c(field)] -darkcolor [list focus $c(field)]
    }
    ttk::style configure TCombobox -arrowcolor $c(muted) -background $c(raised)
    ttk::style map TCombobox \
        -fieldbackground [list disabled $c(bg) readonly $c(field)] \
        -foreground [list disabled $c(disabledText) readonly $c(text)] \
        -background [list active $c(hover) pressed $c(press)] \
        -selectbackground [list readonly $c(field)] \
        -selectforeground [list readonly $c(text)]
    ttk::style configure TSpinbox -background $c(raised) -arrowcolor $c(muted)
    ttk::style map TSpinbox -background [list active $c(hover) pressed $c(press)]
    ttk::style configure ComboboxPopdownFrame -bordercolor $c(edge)

    # Check and radio buttons: flat box, accent fill when on.
    foreach w {TCheckbutton TRadiobutton} {
      ttk::style configure $w -indicatorbackground $c(field) \
          -indicatorforeground $c(accentText) -upperbordercolor $c(edge) \
          -lowerbordercolor $c(edge) -indicatormargin {1 1 4 1} -padding 2
      ttk::style map $w \
          -indicatorbackground [list disabled $c(bg) pressed $c(press) \
              selected $c(accent) alternate $c(accent)] \
          -indicatorforeground [list disabled $c(disabledText) \
              selected $c(accentText)] \
          -upperbordercolor [list selected $c(accent) alternate $c(accent)] \
          -lowerbordercolor [list selected $c(accent) alternate $c(accent)]
    }

    # Scroll bars, sliders, progress bars, sashes.
    ttk::style configure TScrollbar -troughcolor $c(bg) -background $c(line) \
        -bordercolor $c(bg) -lightcolor $c(line) -darkcolor $c(line) \
        -arrowcolor $c(muted) -arrowsize [expr {12*$s}] -gripcount 0
    ttk::style map TScrollbar -background [list pressed $c(muted) \
        active $c(muted)] -lightcolor [list pressed $c(muted) active $c(muted)] \
        -darkcolor [list pressed $c(muted) active $c(muted)]
    ttk::style configure TScale -background $c(raised) -troughcolor $c(line) \
        -bordercolor $c(line) -lightcolor $c(accent) -darkcolor $c(accent)
    ttk::style configure TProgressbar -background $c(accent) \
        -troughcolor $c(raised) -bordercolor $c(line) \
        -lightcolor $c(accent) -darkcolor $c(accent)
    # the gutter between panes is the backdrop, wide enough to grab for a resize
    ttk::style configure Sash -sashthickness [expr {6*$s}] -gripcount 0 \
        -background $c(well) -lightcolor $c(well) -darkcolor $c(well)
    ttk::style configure TPanedwindow -background $c(well)
    ttk::style configure TSeparator -background $c(line)

    # Tree views (game list, tree window) and their headings.
    ttk::style configure Treeview -background $c(field) -fieldbackground $c(field) \
        -foreground $c(text) -bordercolor $c(line) -lightcolor $c(field) \
        -darkcolor $c(field)
    ttk::style map Treeview -background [list disabled $c(bg) \
        selected $c(accent)] -foreground [list disabled $c(disabledText) \
        selected $c(accentText)]
    ttk::style configure Heading -font ModernBold -background $c(raised) -foreground $c(muted) \
        -relief flat -padding {6 4} -bordercolor $c(line) -lightcolor $c(raised) \
        -darkcolor $c(raised)
    ttk::style map Heading -background [list active $c(hover)] \
        -foreground [list active $c(text)]

    # Group boxes: a thin line and a quiet title instead of the raised frame.
    ttk::style configure TLabelframe -borderwidth 1 -relief solid \
        -bordercolor $c(line) -lightcolor $c(bg) -darkcolor $c(bg)
    ttk::style configure TLabelframe.Label -font ModernBold -foreground $c(muted)
    ttk::style configure Card.TFrame -background $c(raised) \
        -relief solid -borderwidth 1 -bordercolor $c(line)
    ttk::style configure Card.TLabel -background $c(raised)
    # the keys above the board (decorateNav): a small key, an icon
    ttk::style configure ModernNav.TButton -width 0 \
        -padding [list [expr {4*$s}] [expr {2*$s}]]

    # Menus and the text-like widgets that ttk does not style: Scid applies
    # these as X resources when the theme is chosen (see configure_style).
    ::styleOption $name *Menu.activeBackground $c(accent)
    ::styleOption $name *Menu.activeForeground $c(accentText)
    # the tick of a check or radio entry: on Windows it is SystemMenuText (black)
    # unless a theme says otherwise. The submenu arrow cannot be set: Windows
    # draws it itself, in the system menu text colour.
    ::styleOption $name *Menu.selectColor $c(text)
    ::styleOption $name *Menu.relief flat
    ::styleOption $name *Menu.borderWidth 1
    ::styleOption $name *Text.selectBackground $c(accent)
    ::styleOption $name *Text.selectForeground $c(accentText)
    ::styleOption $name *Listbox.selectBackground $c(accent)
    ::styleOption $name *Listbox.selectForeground $c(accentText)
    ::styleOption $name *Text.highlightThickness 1
    ::styleOption $name *Text.highlightBackground $c(line)
    ::styleOption $name *Text.highlightColor $c(accent)
    ::styleOption $name *Text.borderWidth 0
    ::styleOption $name *Text.insertBackground $c(text)
    ::styleOption $name *Entry.insertBackground $c(text)
  }

  ##############################################################################
  # Fonts. The user's own choices are in ::fontOptions and in saved options; we
  # change only the live font objects, so nothing is written to options.dat.
  ##############################################################################
  proc firstInstalled {candidates} {
    set have [string tolower [font families]]
    foreach f $candidates {
      if {[string tolower $f] in $have} { return $f }
    }
    return ""
  }

  # The families Scid starts with (InitDefaultFonts in tcl/options.tcl): Segoe UI
  # and Courier on Windows, the system fonts and Monaco on macOS, Droid Sans or
  # the system font on Linux. Any other family is the user's own choice and is
  # left alone; the saved options cannot tell a choice from a default.
  proc isStock {family fixed} {
    if {$fixed} {
      set stock [list courier monaco [font actual TkFixedFont -family]]
    } else {
      set stock [list "segoe ui" "droid sans" [font actual TkDefaultFont -family]]
    }
    return [expr {[string tolower $family] in [string tolower $stock]}]
  }

  proc applyFonts {} {
    variable savedFonts
    variable uiFonts
    variable fixedFonts
    set ui [firstInstalled $uiFonts]
    set fixed [firstInstalled $fixedFonts]
    foreach f [font names] {
      if {![string match font_* $f]} continue
      if {![dict exists $savedFonts $f]} {
        dict set savedFonts $f [font configure $f]
      }
      set was [dict get $savedFonts $f -family]
      set isFixed [expr {$f eq "font_Fixed"}]
      set want [expr {$isFixed ? $fixed : $ui}]
      # menus keep a regular weight: the menu bar is drawn by the system in
      # its regular font, and the entries below it should match
      if {$want ne "" && [isStock $was $isFixed]} {
        font configure $f -family $want
      }
    }
    updateDerivedFonts
  }

  # Fonts the styles name (ModernBold, ModernSemi) and the PGN header uses
  # (ModernHdr), derived from the UI font so they follow its family and size.
  # Tk has only normal and bold; "semibold" exists only as a family of its own
  # (Segoe UI Semibold on Windows), so without one the semibold slot is regular.
  proc updateDerivedFonts {} {
    variable semiFonts
    if {"font_Regular" ni [font names]} return
    set base [font configure font_Regular]
    set size [dict get $base -size]
    foreach n {ModernBold ModernSemi ModernTab ModernHdr ModernResult ModernPad ModernRule} {
      if {$n ni [font names]} { font create $n }
      font configure $n {*}$base
    }
    font configure ModernBold -weight bold
    # tab titles: bold, so the names of the windows have weight
    font configure ModernTab -weight bold
    font configure ModernResult -weight bold \
        -size [expr {$size < 0 ? $size - 7 : $size + 7}]
    # a thin blank line above and below the header, and a hairline under it
    font configure ModernPad -size [expr {$size < 0 ? -6 : 5}]
    font configure ModernRule -size [expr {$size < 0 ? -2 : 1}]
    font configure ModernHdr -weight bold \
        -size [expr {$size < 0 ? $size - 3 : $size + 3}]
    set semi [firstInstalled $semiFonts]
    if {$semi ne ""} { font configure ModernSemi -family $semi }
  }

  proc restoreFonts {} {
    variable savedFonts
    dict for {f opts} $savedFonts {
      if {$f in [font names]} { font configure $f {*}$opts }
    }
    set savedFonts {}
  }

  # Scid's default, or one of these themes': not a colour the user picked
  proc isThemePgn {key color} {
    variable themes
    variable palette
    variable scidPgn
    variable pastPgn
    return [expr {[string tolower $color] in [list [dict get $scidPgn $key] \
        {*}[dict get $pastPgn $key] {*}[lmap t $themes {dict get $palette($t) $key}]]}]
  }

  # An RTF file is a white page, and a comment in the default colour has to
  # be found again when it is read back under another theme: it gets Scid's
  # default, not the theme's.
  proc rtfComments {} {
    if {[info commands ::rtf::commentDefaultColor_] eq ""} return
    if {[info commands ::rtf::commentDefaultColor___modernLook] ne ""} return
    rename ::rtf::commentDefaultColor_ ::rtf::commentDefaultColor___modernLook
    proc ::rtf::commentDefaultColor_ {} {
      set color [::rtf::commentDefaultColor___modernLook]
      if {[::modernLook::isThemePgn comment $color]} {
        return [dict get $::modernLook::scidPgn comment]
      }
      return $color
    }
  }

  # Scid's default comment and NAG colours are made for a white page: on the
  # dark theme the comment green cannot be read. A colour still at Scid's
  # default (or at another modern theme's) becomes the active theme's; one the
  # user picked is left alone. Leaving the modern themes puts Scid's back, so
  # a value saved to options.dat while in modern-dark is undone the same way.
  proc pgnColours {} {
    variable themes
    variable palette
    variable scidPgn
    if {![info exists ::pgnColor(Comment)]} return
    set th [ttk::style theme use]
    set changed 0
    foreach {slot key} {Comment comment Nag nag} {
      if {![isThemePgn $key $::pgnColor($slot)]} continue
      set cur [string tolower $::pgnColor($slot)]
      set want [dict get [expr {$th in $themes ? $palette($th) : $scidPgn}] $key]
      if {$cur ne $want} {
        set ::pgnColor($slot) $want
        set changed 1
      }
    }
    if {$changed} { catch {::pgn::ResetColors} }
  }

  # The book window colours its moves with fixed red3/green4/blue3, which
  # vanish on a dark page; the panel with the book choosers and the buttons
  # sits flush on the window edge. Outside the modern themes Scid's own values
  # (the modern-light ones) come back.
  proc decorateBook {args} {
    variable themes
    variable palette
    set w .bookWin
    if {![winfo exists $w]} return
    set th [ttk::style theme use]
    set mine [expr {$th in $themes}]
    array set c $palette([expr {$mine ? $th : "modern-light"}])
    for {set b 1} {$b <= 3} {incr b} {
      set t $w.$b.booktext
      if {![winfo exists $t]} continue
      foreach {tag key} {obrRed bookRed obrGreen bookGreen obrBlue bookBlue obrHeader bookHdr} {
        $t tag configure $tag -foreground $c($key)
      }
      # the game's next move is marked with the board's highlight colour, a
      # light blue the dark theme's light move colours vanish on
      set next [expr {$mine && [info exists c(bookNext)] ? $c(bookNext) : $::highcolor}]
      $t tag configure nextmove -background $next
      # one pixel above and below each row: the columns of figures separate
      $t configure -spacing1 [expr {$mine ? 1 : 0}] -spacing3 [expr {$mine ? 1 : 0}]
    }
    catch {$w.main configure -padding [expr {$mine ? {10 8} : 0}]}
  }

  # Run hook (with the same arguments) after Scid's cmd. The original keeps its
  # namespace: a proc renamed into another namespace resolves its names there.
  proc wrap {cmd hook} {
    set orig ${cmd}__modernLook
    if {[info commands $cmd] eq "" || [info commands $orig] ne ""} return
    rename $cmd $orig
    proc $cmd {args} [format {
      set r [%s {*}$args]
      catch {%s {*}$args}
      return $r
    } [list $orig] [list $hook]]
  }

  # The engine window draws its best line DodgerBlue3, its depth rules grey
  # and the stored scores pure blue: the blues vanish on a dark page. The
  # stored-evaluation pane is a classic text widget that never took the theme,
  # so under the dark theme it stayed a white block.
  proc decorateEngine {args} {
    variable themes
    variable palette
    set th [ttk::style theme use]
    set mine [expr {$th in $themes}]
    array set c $palette([expr {$mine ? $th : "modern-light"}])
    set wins [lsearch -all -inline [winfo children .] .engineWin*]
    foreach pv [lsearch -all -inline [winfo children .] .pv*] {
      lappend wins {*}[lsearch -all -inline [winfo children $pv] $pv.engineWin*]
    }
    foreach w $wins {
      if {[winfo exists $w.display.pv_lines]} {
        $w.display.pv_lines tag configure blue -foreground $c(pvBest)
        $w.display.pv_lines tag configure gray -foreground $c(pvRule)
      }
      set t $w.stored_eval.text
      if {![winfo exists $t]} continue
      $t tag configure score -foreground $c(evalScore)
      # applyThemeStyle also binds <<ThemeChanged>>, as ttk_text does
      if {$mine} { ::applyThemeStyle Treeview $t }
    }
  }

  # The material difference sits in the player bar on a classic canvas. Tk
  # does not send <<ThemeChanged>> to it, so it keeps the colours of the theme
  # it was made under (a light box under the dark theme), framed by the
  # canvas's 1 px highlight ring. Under a modern theme it takes the bar's
  # colour and loses the ring; Scid picks the pieces' colour (white under a
  # "dark" theme) only when it redraws them, so they are redrawn.
  proc decorateMaterial {args} {
    variable themes
    variable materialOrig
    set mine [expr {[ttk::style theme use] in $themes}]
    if {![array exists ::board::_size]} return
    foreach b [array names ::board::_size] {
      set touched 0
      foreach s {W B} {
        set c $b.player$s.materialDiff
        if {![winfo exists $c]} continue
        if {$mine} {
          if {![info exists materialOrig($c)]} {
            set materialOrig($c) [list [$c cget -background] [$c cget -highlightthickness]]
          }
          $c configure -highlightthickness 0 \
              -background [ttk::style lookup fieldbg.TLabel -background]
        } elseif {[info exists materialOrig($c)]} {
          lassign $materialOrig($c) bg hl
          $c configure -background $bg -highlightthickness $hl
          unset materialOrig($c)
        } else continue
        set touched 1
      }
      if {$touched} { catch {::board::material $b} }
    }
  }

  # The tree window colours its lines DodgerBlue3/SeaGreen/red, too dark on
  # the dark page; its rows get the book's pixel of air.
  proc decorateTree {args} {
    variable themes
    variable palette
    set mine [expr {[ttk::style theme use] in $themes}]
    array set c $palette([expr {$mine ? [ttk::style theme use] : "modern-light"}])
    foreach w [lsearch -all -inline [winfo children .] .treeWin*] {
      set t $w.f.tl
      if {![winfo exists $t]} continue
      foreach k [array names c tr_*] {
        $t tag configure [string range $k 3 end] -foreground $c($k)
      }
      $t configure -spacing1 [expr {$mine ? 1 : 0}] -spacing3 [expr {$mine ? 1 : 0}]
    }
  }

  # htext (help, Game Info, crosstable, player info...) colours its tags for a
  # white page; Scid's configureColors already fixes grey, black and links on a
  # dark one, this does the rest. Runs after it, for each widget, on every
  # theme change.
  proc htextColours {w args} {
    variable themes
    variable palette
    if {![winfo exists $w]} return
    set mine [expr {[ttk::style theme use] in $themes}]
    array set c $palette([expr {$mine ? [ttk::style theme use] : "modern-light"}])
    foreach k [array names c ht_*] {
      $w tag configure [string range $k 3 end] -foreground $c($k)
    }
    $w tag configure menu -foreground $c(ht_cyan)
    set head [expr {$mine ? $c(ht_maroon) : $::htext::headingColor}]
    foreach tag {h1 h2 h3 h4 h5 term} { $w tag configure $tag -foreground $head }
  }

  ##############################################################################
  # Board window: the bookmark and previous/next game buttons are a strip above
  # the board that costs a row of height. Under a modern theme they become
  # keys just above the board: bookmarks at its left edge, previous and next
  # game side by side at its right edge, with no strip drawn around them.
  # Their icons are the 24 px tb_nav_* ones (img/icons_src), or Scid's 16 px
  # toolbar ones where those are missing.
  ##############################################################################
  proc decorateNav {args} {
    variable themes
    set b .main.board
    if {![winfo exists $b.bd]} return
    set mine [expr {[ttk::style theme use] in $themes}]
    set l $b.mlBkm
    set r $b.mlGame
    if {$mine && ![winfo exists $l]} {
      ttk::button $l -image [navImage bkm] -style ModernNav.TButton \
          -command [list ::modernLook::navBookmarks $l]
      catch {::utils::tooltip::Set $l [::toolbarHelp FileBookmarks]}
      ttk::frame $r
      foreach {k dir help} {gprev previous GamePrev gnext next GameNext} {
        ttk::button $r.$k -image [navImage $k] -style ModernNav.TButton \
            -command [list ::game::LoadNextPrev $dir]
        pack $r.$k -side left -padx 1
        catch {::utils::tooltip::Set $r.$k [::toolbarHelp $help]}
      }
    }
    set s [scale]
    if {$mine} {
      # row 2 is free, above the top player bar (row 3); spanning the
      # board's columns 3-10, the keys line up with its edges and take no
      # width that resizeAuto would take from the squares
      grid $l -in $b -row 2 -column 3 -columnspan 8 -sticky w -pady [list 0 [expr {2*$s}]]
      grid $r -in $b -row 2 -column 3 -columnspan 8 -sticky e -pady [list 0 [expr {2*$s}]]
    } elseif {[winfo exists $l]} {
      grid forget $l $r
    }
    # the strip loses (or gets back) the three buttons
    if {[winfo exists .main.tb.gnext] && $::windowsOS} {
      if {$mine} { navToolbar } elseif {[winfo manager .main.tb.gnext] eq ""} {
        catch {::redrawToolbar}
      }
    }
    after idle {catch resizeMainBoard}
  }

  # ::icon:: images follow the theme (start.tcl loads icons_light or icons_dark)
  proc navImage {k} {
    expr {"::icon::tb_nav_$k" in [image names] ? "::icon::tb_nav_$k" : "::icon::tb_$k"}
  }

  # after ::redrawToolbar: the strip keeps its other buttons, or goes away
  proc navToolbar {args} {
    variable themes
    if {[ttk::style theme use] ni $themes || ![winfo exists .main.board.mlBkm]} return
    pack forget .main.tb.bkm .main.tb.gprev .main.tb.gnext
    if {[pack slaves .main.tb] eq ""} { grid remove .main.tb }
  }

  proc navBookmarks {btn} {
    set m .main.tb.bkm.menu
    if {![winfo exists $m]} { set m .menubookmarks }
    if {![winfo exists $m]} return
    tk_popup $m [expr {[winfo rootx $btn] + [winfo width $btn]}] [winfo rooty $btn]
  }

  ##############################################################################
  # Translucent arrows. Scid draws each arrow as a canvas line (its colour,
  # width, head and end points); under a modern theme that line is replaced by
  # a lichess-shaped arrow in Scid's colour and end points at opacity 0.6. A Tk 8.6
  # canvas cannot draw transparent lines, so the shape is drawn into a photo
  # image with an alpha channel.
  #
  # The image is disabled: the canvas sends a click to the topmost item under
  # the pointer, and it hit-tests an image by its whole rectangle, transparent
  # pixels included. An enabled arrow image would swallow the clicks meant for
  # the squares under it (Alt+drag to draw the next arrow, moves, marks).
  ##############################################################################

  # Every arrow (marks, last move, engine, Woodpecker) is drawn by DrawArrowEx.
  # It is renamed within its namespace so its unqualified calls still resolve.
  proc wrapArrows {} {
    if {[info commands ::board::mark::DrawArrowEx] eq ""
        || [info commands ::board::mark::DrawArrowEx__modernLook] ne ""} return
    rename ::board::mark::DrawArrowEx ::board::mark::DrawArrowEx__modernLook
    proc ::board::mark::DrawArrowEx {args} { tailcall ::modernLook::arrow {*}$args }
  }

  proc arrow {w from to color thickness arrowshape tag} {
    variable themes
    variable varArrow
    variable palette
    set alpha 0.6
    set th [ttk::style theme use]
    set mine [expr {$th in $themes}]
    if {$mine && [set rank [varRank $w $from $to $color $tag]] >= 0} {
      set color [dict get $palette($th) accent]
      set thickness [expr {$thickness * max($varArrow(minWidth),
          1.0 - $varArrow(widthStep) * $rank)}]
      set alpha [expr {max($varArrow(minAlpha), $varArrow(alpha) - $varArrow(alphaStep) * $rank)}]
    }
    ::board::mark::DrawArrowEx__modernLook $w $from $to $color $thickness $arrowshape $tag
    if {$mine} { catch {translucent $w.bd $tag $alpha} }
  }

  # The move arrows (Show variation arrows): ::move::showVarArrows marks the
  # next move #0000ff and each variation #00aaff, in the order of the PGN, and
  # the board redraws its marks in that order (resize, flip). Under a modern
  # theme they take its accent; the next move is the widest and most opaque, each
  # variation after it thinner and fainter, down to a floor that still reads
  # on both square colours. The width is a share of Scid's 0.1 of a square.
  variable varArrow
  array set varArrow {
    alpha 0.8  alphaStep 0.15  minAlpha 0.4
    widthStep 0.25  minWidth 0.5
  }

  # 0 for the next move, 1.. for the variations in PGN order, -1 for any
  # other arrow. Marks are tagged mark<from>:<to>, engine and last-move
  # arrows are not (the third engine's line is #0000ff too); the user's marks
  # are named colours, never these two.
  proc varRank {w from to color tag} {
    if {$tag ne "mark$from:$to"} { return -1 }
    if {$color eq "#0000ff"} { return 0 }
    if {$color ne "#00aaff" || ![info exists ::board::_mark($w)]} { return -1 }
    set rank 0
    foreach m $::board::_mark($w) {
      if {[lindex $m 0] ne "arrow" || [lindex $m 3] ne "#00aaff"} continue
      incr rank
      if {[lindex $m 1] == $from && [lindex $m 2] == $to} { return $rank }
    }
    # ::board::mark::add draws an arrow before it lists it: the next one
    return [incr rank]
  }

  variable arrowCache {}

  proc translucent {c tag {alpha 0.6}} {
    variable arrowCache
    set line [$c find withtag $tag]
    if {[llength $line] != 1 || [$c type $line] ne "line"} return
    set key [list [$c coords $line] [$c itemcget $line -width] \
        [$c itemcget $line -arrowshape] [$c itemcget $line -fill] $alpha]
    # drawing one takes 10-100 ms: the same arrow again comes from the cache
    if {![dict exists $arrowCache $key]} {
      if {[dict size $arrowCache] > 200} { set arrowCache {} }
      lassign $key coords width shape fill
      lassign [winfo rgb $c $fill] r g b
      # Scid's mark is 0.1 of a square wide, lichess's 10/64: every arrow
      # grows by that ratio and keeps its width relative to the others
      dict set arrowCache $key [polygonPng [list [arrowShape {*}$coords [expr {$width * 1.5625}]]] \
          [list [expr {$r >> 8}] [expr {$g >> 8}] [expr {$b >> 8}]] $alpha]
    }
    lassign [dict get $arrowCache $key] png ox oy
    # one image per board and arrow: redrawing an arrow reuses its image
    set img ::modernLook::arrow$c/$tag
    image create photo $img -format png -data [binary encode base64 $png]
    set tags [$c gettags $line]
    $c delete $line
    $c create image $ox $oy -anchor nw -image $img -tags $tags -state disabled
  }

  # The outline of a lichess arrow (chessground's marker "M0,0 V4 L3,2 Z" on a
  # round-capped line) from x0,y0 to the tip at x1,y1, body width w: a
  # triangular head 4w wide and 3w long, no neck, a round tail.
  proc arrowShape {x0 y0 x1 y1 w} {
    set len [expr {hypot($x1 - $x0, $y1 - $y0)}]
    set ux [expr {($x1 - $x0) / $len}]
    set uy [expr {($y1 - $y0) / $len}]
    set h [expr {$w / 2.0}]
    # a short arrow (neighbouring occupied squares) keeps its whole head
    set hl [expr {min(3.0 * $w, $len)}]
    set bx [expr {$x1 - $hl * $ux}]
    set by [expr {$y1 - $hl * $uy}]
    set out [concat $x1 $y1 [aside $bx $by $ux $uy [expr {-2*$w}]] \
        [aside $bx $by $ux $uy -$h]]
    # the round tail, from one side round the back to the other
    for {set i -6} {$i <= 6} {incr i} {
      set t [expr {$i * acos(-1) / 12}]
      lappend out {*}[aside [expr {$x0 - $h*cos($t)*$ux}] \
          [expr {$y0 - $h*cos($t)*$uy}] $ux $uy [expr {$h*sin($t)}]]
    }
    return [concat $out [aside $bx $by $ux $uy $h] [aside $bx $by $ux $uy [expr {2*$w}]]]
  }

  # the point d to the side of x,y, square to the direction ux,uy
  proc aside {x y ux uy d} {
    list [expr {$x - $d*$uy}] [expr {$y + $d*$ux}]
  }

  # where the row y crosses the edges {ax ay bx by ...}, sorted
  proc crossings {edges y} {
    set xs {}
    foreach {ax ay bx by} $edges {
      if {($ay <= $y && $y < $by) || ($by <= $y && $y < $ay)} {
        lappend xs [expr {$ax + ($bx - $ax) * ($y - $ay) / double($by - $ay)}]
      }
    }
    return [lsort -real $xs]
  }

  # PNG of the polygons (lists of x y, filled even-odd) filled with rgb (bytes) at opacity alpha, anti-aliased. Returns
  # the PNG and the coordinates of its top-left corner.
  #
  # Row by row: a pixel more than 2 px from where this row and the ones a pixel
  # above and below cross an edge is wholly in or out; only the pixels near
  # the edges get the distance to the nearest edge, which is the slow part.
  proc polygonPng {polys rgb alpha} {
    set edges {}
    set xs {}
    set ys {}
    foreach p $polys {
      foreach {ax ay} $p {bx by} [concat [lrange $p 2 end] [lrange $p 0 1]] {
        lappend edges $ax $ay $bx $by
        lappend xs $ax
        lappend ys $ay
      }
    }
    set left [expr {int(floor([tcl::mathfunc::min {*}$xs])) - 2}]
    set top [expr {int(floor([tcl::mathfunc::min {*}$ys])) - 2}]
    set w [expr {int(ceil([tcl::mathfunc::max {*}$xs])) + 2 - $left}]
    set h [expr {int(ceil([tcl::mathfunc::max {*}$ys])) + 2 - $top}]
    lassign $rgb cr cg cb
    set full [binary format cccc $cr $cg $cb [expr {int(255 * $alpha + 0.5)}]]
    set none \0\0\0\0
    set raw ""
    for {set j 0} {$j < $h} {incr j} {
      set y [expr {$top + $j + 0.5}]
      set here [crossings $edges $y]
      # pixel columns near an edge, as merged ranges
      set near {}
      foreach yy [list [expr {$y - 1}] $y [expr {$y + 1}]] {
        foreach x [crossings $edges $yy] {
          lappend near [list [expr {max(0, int(floor($x)) - 2 - $left)}] \
              [expr {min($w - 1, int(floor($x)) + 2 - $left)}]]
        }
      }
      set ranges {}
      foreach r [lsort -integer -index 0 $near] {
        if {[llength $ranges] && [lindex $ranges end 1] >= [lindex $r 0] - 1} {
          lset ranges end 1 [expr {max([lindex $ranges end 1], [lindex $r 1])}]
        } else {
          lappend ranges $r
        }
      }
      # the edges that can be within 2 px of this row
      set close {}
      foreach {ax ay bx by} $edges {
        if {min($ay, $by) - 2 <= $y && $y <= max($ay, $by) + 2} { lappend close $ax $ay $bx $by }
      }
      set row ""
      set i 0
      lappend ranges [list $w $w]
      foreach r $ranges {
        lassign $r i0 i1
        if {$i0 > $i} {
          # a run with no edge in it: in or out as a whole
          set x [expr {$left + $i + 0.5}]
          set n 0
          foreach c $here { if {$c < $x} { incr n } }
          append row [string repeat [expr {$n % 2 ? $full : $none}] [expr {$i0 - $i}]]
        }
        if {$i0 >= $w} break
        for {set i $i0} {$i <= $i1} {incr i} {
          set x [expr {$left + $i + 0.5}]
          set d 1e9
          foreach {ax ay bx by} $close {
            set ex [expr {$bx - $ax}]
            set ey [expr {$by - $ay}]
            set t [expr {min(1.0, max(0.0, (($x - $ax) * $ex + ($y - $ay) * $ey)
                / max(1e-12, $ex * $ex + $ey * $ey)))}]
            set d [expr {min($d, hypot($x - $ax - $t * $ex, $y - $ay - $t * $ey))}]
          }
          set n 0
          foreach c $here { if {$c < $x} { incr n } }
          set cov [expr {$n % 2 ? min(1.0, 0.5 + $d) : max(0.0, 0.5 - $d)}]
          append row [binary format cccc $cr $cg $cb [expr {int(255 * $alpha * $cov + 0.5)}]]
        }
      }
      append raw \0 $row
    }
    set png "\x89PNG\r\n\x1a\n[chunk IHDR [binary format IIccccc $w $h 8 6 0 0 0]][chunk IDAT [zlib compress $raw]][chunk IEND {}]"
    return [list $png $left $top]
  }

  # The option database cannot drop our *Menu.selectColor: a theme without one
  # of its own would keep the modern tick colour (white ticks on a light menu
  # after leaving modern-dark). Put the theme's text colour back, as start.tcl
  # does on X11, and repaint the menus that exist.
  proc menuTickReset {} {
    set th [ttk::style theme use]
    foreach e $::themeOptions {
      if {[lindex $e 0] eq $th && [string match -nocase *Menu.selectColor [lindex $e 1]]} return
    }
    option add *Menu.selectColor [ttk::style lookup . -foreground] interactive
    catch configure_menus
  }

  # WCAG contrast of two {r g b} colours, 0-255
  proc contrast {a b} {
    foreach name {la lb} c [list $a $b] {
      set $name 0.05
      foreach v $c k {0.2126 0.7152 0.0722} {
        set v [expr {$v / 255.0}]
        set $name [expr {[set $name] + $k * ($v <= 0.03928 ? $v / 12.92 :
            pow(($v + 0.055) / 1.055, 2.4))}]
      }
    }
    return [expr {max($la, $lb) / min($la, $lb)}]
  }

  # $color as it is where it reads on $bg (4.5:1); otherwise mixed with just
  # enough white on a dark page, or black on a light one, which keeps the hue.
  # A long game asks for the same few colours over and over, hence the cache.
  variable readableCache {}
  proc readable {color bg} {
    variable readableCache
    if {[dict exists $readableCache $color $bg]} { return [dict get $readableCache $color $bg] }
    set c [lmap v [winfo rgb . $color] {expr {$v >> 8}}]
    set b [lmap v [winfo rgb . $bg] {expr {$v >> 8}}]
    set out $color
    if {[contrast $c $b] < 4.5} {
      set end [expr {[contrast $b {255 255 255}] > [contrast $b {0 0 0}] ? 255 : 0}]
      set from 0.0
      set to 1.0
      for {set i 0} {$i < 12} {incr i} {
        set m [expr {($from + $to) / 2}]
        set try [lmap v $c {expr {round($v + ($end - $v) * $m)}}]
        if {[contrast $try $b] >= 4.5} {
          set to $m
          set out [format #%02x%02x%02x {*}$try]
        } else {
          set from $m
        }
      }
    }
    dict set readableCache $color $bg $out
    return $out
  }

  # The colour a comment span stored as $color is shown in on widget $w: the
  # theme's for the ones Scid writes, the user's own if it can be read there.
  # The editor's palette green is the review's, so it is shown as the review's.
  proc spanColour {w color} {
    variable themes
    variable palette
    variable scidSpans
    set th [ttk::style theme use]
    if {$th ni $themes} { return $color }
    dict for {key stored} $scidSpans {
      if {[string equal -nocase $color $stored]} { return [dict get $palette($th) $key] }
    }
    return [readable $color [$w cget -background]]
  }

  # Only the look of the tag changes: the comment editor saves the style it
  # keeps for the tag, so the game keeps the stored colour. The tag remembers
  # that colour, for the next theme change, in the colour of a strike-through
  # line that no comment has.
  proc tintSpan {w tag {stored ""}} {
    if {$stored eq ""} { set stored [$w tag cget $tag -overstrikefg] }
    if {$stored eq ""} { set stored [$w tag cget $tag -foreground] }
    if {$stored eq ""} return
    $w tag configure $tag -overstrikefg $stored -foreground [spanColour $w $stored]
  }

  # After the procs that make a tag for a comment span: the PGN window and Game
  # Info (htext), the info bar, the comment editor. The editor can make one for
  # text that stays selected (Format > colour), above the selection.
  proc htextSpan {w args} { tintSpan $w span_$::htext::spanCounter }
  proc infoBarSpan {w color} {
    tintSpan $w $::windows::commenteditor::colorTags_([list $w $color]) $color
  }
  proc editorSpan {w style} {
    tintSpan $w [::windows::commenteditor::tagForStyle_ $style] [lindex $style 3]
    selectionLook $w
  }

  # A text tag outranks the ones made before it, and `sel` is the first: text
  # with a colour of its own keeps it over the selection's blue, where it cannot
  # be read. Under a modern theme `sel` goes on top, and a window without the
  # focus shows the selection in the same blue: Tk's light grey would hide the
  # white text. Other themes get Tk's order and grey back.
  proc selectionLook {w} {
    variable themes
    variable palette
    set th [ttk::style theme use]
    if {$th in $themes} {
      $w tag raise sel
      $w configure -inactiveselectbackground [dict get $palette($th) accent]
    } else {
      $w tag lower sel
      $w configure -inactiveselectbackground \
          [lindex [$w configure -inactiveselectbackground] 3]
    }
  }

  # Windows with a list or a text in fixed colours (Blue, Red, DodgerBlue3...)
  # and nothing else for the theme to change, with the proc that fills them.
  # Some configure their tags at every refresh, so the hook is on that proc.
  variable fixedText {
    ::updateMergeGame .mergeDialog.f.text
    ::file::finder::Refresh .finder.t.text
    ::tourney::refresh .tourney.t.text
    ::plist::refresh .plist.t.text
    ::windows::stats::refresh_wnd .statsWin.stats
    ::iccf::createWindow {.iccf.nb.yourturn.glist.tree .iccf.nb.waiting.glist.tree}
    ::lss::createWindow {.lss.nb.yourturn.glist.tree .lss.nb.waiting.glist.tree}
  }
  # Scid's colour of each tag changed below, and the one shown instead.
  variable fixedShown
  array set fixedShown {}

  # The tags of those widgets keep their colour where it reads and get a
  # readable tone of it where it does not; other themes show Scid's.
  proc fixedColours {args} {
    variable themes
    variable fixedText
    variable fixedShown
    set mine [expr {[ttk::style theme use] in $themes}]
    foreach w [concat {*}[dict values $fixedText]] {
      if {![winfo exists $w]} {
        array unset fixedShown $w,*
        continue
      }
      set tree [expr {[winfo class $w] eq "Treeview"}]
      set page [expr {$tree ? [ttk::style lookup Treeview -background] : [$w cget -background]}]
      foreach tag [$w tag names] {
        set now [expr {$tree ? [$w tag configure $tag -foreground] : [$w tag cget $tag -foreground]}]
        # the selection's text lies on the selection, not on the page
        if {$now eq "" || $tag eq "sel"} continue
        set scid $now
        # a colour this did not put there is Scid's, set again by a refresh
        if {[info exists fixedShown($w,$tag)] && [lindex $fixedShown($w,$tag) 1] eq $now} {
          set scid [lindex $fixedShown($w,$tag) 0]
        }
        set show [expr {$mine ? [readable $scid $page] : $scid}]
        set fixedShown($w,$tag) [list $scid $show]
        if {$show ne $now} { $w tag configure $tag -foreground $show }
      }
    }
  }

  # Every text widget there is, on a theme change. Later ones are reached by
  # the <<Selection>> binding (see install) and the span procs above.
  proc textWidgets {w} {
    if {[winfo class $w] eq "Text"} {
      catch {selectionLook $w}
      foreach tag [$w tag names] {
        if {[regexp {^(span_|commentcolor_|st)\d+$} $tag]} { catch {tintSpan $w $tag} }
      }
    }
    foreach child [winfo children $w] { textWidgets $child }
  }

  proc onThemeChanged {} {
    variable themes
    if {[ttk::style theme use] in $themes} {
      applyFonts
      # configure_style, which runs first, puts the regular font back on the
      # headings of whichever theme is current
      ttk::style configure Heading -font ModernBold
    } else {
      restoreFonts
      menuTickReset
    }
    catch {pgnColours}
    catch {decorateBook}
    catch {decorateEngine}
    catch {decorateTree}
    catch {decorateNav}
    catch {decorateMaterial}
    if {[array exists ::htext::updates]} {
      foreach w [array names ::htext::updates] { catch {htextColours $w} }
    }
    # when every widget has the theme's background, which the span colours are
    # measured against: "." hears of the change first
    after cancel ::modernLook::textWidgets .
    after idle ::modernLook::textWidgets .
    after cancel ::modernLook::fixedColours
    after idle ::modernLook::fixedColours
    # the PGN header is drawn with the theme's colours, or Scid's own
    if {[info commands ::pgn::Refresh] ne "" && [winfo exists .pgnWin]} {
      catch {::pgn::Refresh 1}
    }
  }

  ##############################################################################
  # PGN window header. Scid prints the PGN tags as lines of [Tag "value"]. Under
  # a modern theme the header becomes what a reader wants: the players facing
  # each other across the result, their ratings, the event and the opening. The
  # text still comes from the game (sc_game tags get, sc_eco), it just is not
  # shown as markup. The short-header option and a click on the header (which
  # toggles it) keep working: short leaves out the event and the opening.
  ##############################################################################
  proc ecoName {code} {
    if {$code eq "" || [catch {sc_eco summary [string range $code 0 2]} text]} {
      return ""
    }
    # an ECO tag may be C68 while the table lists C68a, C68b ...: take the first.
    # [^]]* and not a lazy .*?, because Tcl makes a whole expression greedy when
    # its first quantifier is.
    set re [format {(?:^|<br>)%s\w*\s*<tab>\[([^]]*)\]} $code]
    if {[regexp -- $re $text -> name]} {
      return $name
    }
    return ""
  }

  proc tagValue {name} {
    if {[catch {sc_game tags get $name} v]} { return "" }
    return [string trim $v]
  }

  # What the header shows, from the game: player names and ratings, result,
  # the event line (event, place, date, round) and the opening.
  proc headerData {} {
    set d [dict create]
    foreach {k tag} {white White black Black} {
      set v [tagValue $tag]
      dict set d $k [expr {$v eq "" ? "?" : $v}]
      set elo [tagValue ${tag}Elo]
      dict set d ${k}Elo [expr {$elo eq "" || $elo == 0 ? "" : $elo}]
    }
    if {[catch {sc_game info result} res] || $res eq ""} { set res * }
    dict set d result $res
    set meta {}
    foreach t {Event Site} {
      set v [tagValue $t]
      if {$v ne "" && $v ne "?"} { lappend meta $v }
    }
    set date [tagValue Date]
    if {$date ne "" && $date ne "????.??.??"} { lappend meta $date }
    set round [tagValue Round]
    if {$round ne "" && $round ne "?" && $round ne "-"} { lappend meta "Round $round" }
    dict set d meta [join $meta "  \u00b7  "]
    set eco [tagValue ECO]
    if {$eco eq "" && [catch {sc_eco game} eco]} { set eco "" }
    dict set d eco [string range $eco 0 2]
    dict set d ecoName [expr {$eco eq "" ? "" : [ecoName $eco]}]
    return $d
  }

  # The header is laid out in space, not listed. Wide: the players face each
  # other across the result (white's name ends at a right tab, the result is
  # centred, black's name starts at a left tab), ratings under the names; the
  # event and the opening centred below. Too narrow for that (a docked PGN pane
  # is about 350 px): everything centred, one under the other. Tab stops are
  # pixels, so the layout is redone when the window width changes.
  proc headerLayout {d short width} {
    set gap 28
    set half [expr {$width / 2}]
    set resW [font measure ModernResult [dict get $d result]]
    set room [expr {$half - $resW / 2 - $gap}]
    set nameW [expr {max([font measure ModernHdr [dict get $d white]],
                         [font measure ModernHdr [dict get $d black]])}]
    set wide [expr {$nameW <= $room - 12}]
    set parts {}
    lappend parts "\n" mlPad
    if {$wide} {
      set x1 [expr {$half - $resW / 2 - $gap}]
      set xc $half
      set x2 [expr {$half + $resW / 2 + $gap}]
      lappend parts "\t" mlRow [dict get $d white] {mlRow mlName} "\t" mlRow \
          [dict get $d result] {mlRow mlRes} "\t" mlRow \
          [dict get $d black] {mlRow mlName} "\n" mlRow
      if {[dict get $d whiteElo] ne "" || [dict get $d blackElo] ne ""} {
        lappend parts "\t" mlRow [dict get $d whiteElo] {mlRow mlSub} "\t\t" mlRow \
            [dict get $d blackElo] {mlRow mlSub} "\n" mlRow
      }
    } else {
      set x1 0; set xc 0; set x2 0
      lappend parts [dict get $d white] {mlCenter mlName}
      if {[dict get $d whiteElo] ne ""} {
        lappend parts "  ([dict get $d whiteElo])" {mlCenter mlSub}
      }
      lappend parts "\n" mlCenter [dict get $d result] {mlCenter mlRes} "\n" mlCenter \
          [dict get $d black] {mlCenter mlName}
      if {[dict get $d blackElo] ne ""} {
        lappend parts "  ([dict get $d blackElo])" {mlCenter mlSub}
      }
      lappend parts "\n" mlCenter
    }
    if {!$short} {
      if {[dict get $d meta] ne ""} {
        lappend parts [dict get $d meta] {mlCenter mlMeta} "\n" mlCenter
      }
      if {[dict get $d eco] ne ""} {
        lappend parts [dict get $d eco] {mlCenter mlEco}
        if {[dict get $d ecoName] ne ""} {
          lappend parts "  [dict get $d ecoName]" {mlCenter mlMeta}
        }
        lappend parts "\n" mlCenter
      }
    }
    lappend parts "\n" mlPad " \n" mlRule
    return [list $wide [list $x1 $xc $x2] $parts]
  }

  variable lastWidth 0
  variable relayouts 0

  proc decoratePgn {} {
    variable themes
    variable palette
    variable pgnHeader
    variable lastWidth
    variable bodyMargin
    set th [ttk::style theme use]
    set w .pgnWin.text
    # with the header band the text runs edge to edge and the moves get their
    # own margin; without it, plain padding
    padPgn [expr {$th in $themes}] $pgnHeader
    if {!$pgnHeader || $th ni $themes || ![winfo exists $w]} return
    set r [$w tag ranges tag]
    if {[llength $r] < 2} return
    lassign $r from to
    array set c $palette($th)
    set width [expr {max([winfo width $w], 200)}]
    set lastWidth $width
    lassign [headerLayout [headerData] $::pgn::shortHeader $width] wide tabs parts

    $w tag configure mlBand -background $c(card)
    $w tag configure mlPad -font ModernPad
    $w tag configure mlRule -font ModernRule -background $c(line)
    # (narrow layout has no tab stops, and Tk refuses a stop at 0)
    if {$wide} {
      $w tag configure mlRow -tabs [list [lindex $tabs 0] right [lindex $tabs 1] center \
          [lindex $tabs 2] left]
    } else {
      $w tag configure mlRow -tabs {}
    }
    $w tag configure mlCenter -justify center
    $w tag configure mlName -font ModernHdr -foreground $c(text)
    $w tag configure mlSub -font ModernBold -foreground $c(muted)
    $w tag configure mlRes -font ModernResult -foreground $c(ring)
    $w tag configure mlMeta -foreground $c(muted)
    $w tag configure mlEco -font ModernBold -foreground $c(text)
    $w tag configure mlBody -lmargin1 $bodyMargin -lmargin2 $bodyMargin \
        -rmargin $bodyMargin
    # below htext's ipN tags, or its margin would flatten every variation
    $w tag lower mlBody
    $w tag lower mlBand

    set args {}
    foreach {text tags} $parts {
      lappend args $text [concat tag mlBand $tags]
    }
    $w configure -state normal
    # Scid's player photos sit in the header; the band has no room for them
    foreach {k name idx} [$w dump -image 1.0 $to] { $w delete $idx }
    lassign [$w tag ranges tag] from to
    $w delete $from $to
    $w insert $from {*}$args
    lassign [$w tag ranges tag] from to
    $w tag remove mlBody 1.0 end
    $w tag add mlBody $to end
    $w configure -state disabled
    if {[string first ::modernLook::pgnResized [bind $w <Configure>]] < 0} {
      bind $w <Configure> +[list ::modernLook::pgnResized %W %w]
    }
    catch {::pgn::update_current_move}
  }

  # The window changed width: tab stops and the wide/narrow choice depend on it.
  # Only the header is redrawn, not the game, and at most twice per refresh
  # (a scroll bar appearing changes the width by itself).
  proc pgnResized {w width} {
    variable lastWidth
    variable relayouts
    if {abs($width - $lastWidth) < 4 || $relayouts >= 2} return
    after cancel ::modernLook::relayoutPgn
    after 120 ::modernLook::relayoutPgn
  }

  proc relayoutPgn {} {
    variable relayouts
    if {![winfo exists .pgnWin.text]} return
    incr relayouts
    if {[catch {decoratePgn} err]} { catch {puts stderr "modern-look: PGN header: $err"} }
  }

  proc wrapPgnRefresh {} {
    if {[info commands ::pgn::Refresh] eq "" ||
        [info commands ::modernLook::pgnRefreshOrig] ne ""} return
    rename ::pgn::Refresh ::modernLook::pgnRefreshOrig
    proc ::pgn::Refresh {{pgnNeedsUpdate 0}} {
      ::modernLook::pgnRefreshOrig $pgnNeedsUpdate
      if {$pgnNeedsUpdate} {
        set ::modernLook::relayouts 0
        if {[catch {::modernLook::decoratePgn} err]} {
          catch {puts stderr "modern-look: PGN header: $err"}
        }
      }
    }
  }

  # Start htext's ipN tags (variations and comments, N levels deep) at `margin`
  # instead of the window edge. The step between levels is read back from the
  # tags, so calling this again, or with 0 to undo it, never adds up.
  proc shiftIndents {w margin} {
    set names [$w tag names]
    if {"ip1" ni $names || "ip2" ni $names} return
    set step [expr {[$w tag cget ip2 -lmargin1] - [$w tag cget ip1 -lmargin1]}]
    foreach t $names {
      if {![regexp {^ip(\d+)$} $t -> level]} continue
      set x [expr {$margin + $level * $step}]
      $w tag configure $t -lmargin1 $x -lmargin2 $x
    }
  }

  # The text starts 1 px from the window edge in Scid. A modern theme either
  # gives the PGN text room around it (header off) or lets the header band run
  # edge to edge (header on); Scid's margins come back on leaving the theme.
  variable padSaved {}
  proc padPgn {on band} {
    variable padSaved
    variable bodyMargin
    set w .pgnWin.text
    if {![winfo exists $w]} return
    set opts {-padx -pady -spacing1 -spacing2 -spacing3}
    if {$on} {
      if {$padSaved eq ""} { set padSaved [lmap o $opts {$w cget $o}] }
      if {$band} { $w configure -padx 0 -pady 0 } else { $w configure -padx 10 -pady 6 }
      shiftIndents $w [expr {$band ? $bodyMargin : 0}]
      # a little air between lines (wrapped ones too): the moves and comments
      # read more easily, at the cost of a few lines in a small pane
      $w configure -spacing1 2 -spacing2 3 -spacing3 2
    } elseif {$padSaved ne ""} {
      foreach o $opts v $padSaved { $w configure $o $v }
      $w tag remove mlBody 1.0 end
      shiftIndents $w 0
      set padSaved ""
    }
  }

  ##############################################################################
  # Dock tab menu: arrows on the four "Move to" entries. The menu is built and
  # posted by ::docking::manage_rightclick_, so it is touched on its way to
  # tk_popup, which is one stable seam and leaves the original code alone.
  ##############################################################################
  proc decorateDockMenu {m} {
    if {[ttk::style theme use] ni $::modernLook::themes} return
    set last [$m index end]
    if {$last eq "none"} return
    for {set i 0} {$i <= $last} {incr i} {
      if {[$m type $i] ne "command"} continue
      set cmd [$m entrycget $i -command]
      set lbl [$m entrycget $i -label]
      if {[string match "::docking::move_tab_ *" $cmd]} {
        # a list, not braces: braces would keep the backslash escapes as text
        set arrow [dict get [list n \u2191 s \u2193 w \u2190 e \u2192] [lindex $cmd end]]
        $m entryconfigure $i -label "$arrow  $lbl"
      } elseif {[string match "::win::undockWindow *" $cmd]} {
        $m entryconfigure $i -label "\u2197  $lbl"
      } elseif {[string match "::win::closeWindow *" $cmd]} {
        $m entryconfigure $i -label "\u00d7  $lbl"
      }
    }
  }

  proc install {} {
    variable themes
    updateDerivedFonts
    foreach t $themes {
      if {$t ni [ttk::style theme names]} { define $t }
    }
    bind . <<ThemeChanged>> {+if {"%W" eq "."} ::modernLook::onThemeChanged}
    wrapPgnRefresh
    wrap ::book::open ::modernLook::decorateBook
    wrap ::enginewin::Open ::modernLook::decorateEngine
    wrap ::tree::make ::modernLook::decorateTree
    wrap ::htext::configureColors ::modernLook::htextColours
    wrap ::redrawToolbar ::modernLook::navToolbar
    wrap ::htext::spanTagFor ::modernLook::htextSpan
    wrap ::windows::commenteditor::colorTagFor_ ::modernLook::infoBarSpan
    wrap ::windows::commenteditor::ensureTag_ ::modernLook::editorSpan
    variable fixedText
    foreach cmd [dict keys $fixedText] { wrap $cmd ::modernLook::fixedColours }
    rtfComments
    bind Text <<Selection>> {+
      if {[ttk::style theme use] in $::modernLook::themes} {::modernLook::selectionLook %W}
    }
    wrapArrows
    if {[info commands ::tk_popup] ne "" && [info commands ::modernLook::tk_popup_orig] eq ""} {
      rename ::tk_popup ::modernLook::tk_popup_orig
      proc ::tk_popup {menu args} {
        if {$menu eq ".ctxtMenu"} { catch {::modernLook::decorateDockMenu $menu} }
        tailcall ::modernLook::tk_popup_orig $menu {*}$args
      }
    }
    # the Theme menu was built before plugins loaded
    catch { menuUpdateThemes }
    # a theme saved in options.dat was unknown when start.tcl first looked
    if {$::lookTheme in $themes} {
      catch {
        ttk::style theme use $::lookTheme
        configure_menus
      }
    }
  }
}

::modernLook::install
