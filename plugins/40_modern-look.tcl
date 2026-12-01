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
###     semibold where the platform has such a family, menus semibold or bold;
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
  # tests/tcl/modern_look_tk.tcl computes the contrast of every pair.
  variable palette
  set palette(modern-light) {
    bg #f1f3f6  raised #ffffff  field #ffffff  line #d3d8e0  edge #808a9b
    text #1b2230  muted #465064  accent #2563d9  accentHover #1d4fb8
    accentText #ffffff  ring #2563d9  card #f4f6fa
    tabIdle #e2e6ec  hover #e4eaf6  press #cfd9ee  disabledText #868e9c
  }
  # after GitHub's dimmed dark: a lighter dark than a near-black one
  set palette(modern-dark) {
    bg #22272e  raised #2d333b  field #1c2128  line #373e47  edge #768390
    text #cdd9e5  muted #9aa7b5  accent #316dca  accentHover #265aa8
    accentText #ffffff  ring #539bf5  card #2a3038
    tabIdle #2a3038  hover #373e47  press #444c56  disabledText #768390
  }

  # UI and fixed fonts, first installed one wins. Nothing is bundled.
  variable uiFonts {{Segoe UI Variable Text} {Segoe UI} {SF Pro Text} Inter
    {Noto Sans} {DejaVu Sans}}
  variable fixedFonts {{Cascadia Mono} Consolas {SF Mono} Menlo
    {JetBrains Mono} {DejaVu Sans Mono}}

  variable semiFonts {{Segoe UI Semibold}}
  variable savedFonts {}
  # set to 0 to keep Scid's own PGN header lines under a modern theme
  variable pgnHeader 1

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
  proc roundedImage {w h r fill line {cut 0} {bw 1}} {
    lassign [rgb $fill] fr fg fb
    lassign [rgb $line] lr lg lb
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
        lappend px [expr {int($lr + ($fr - $lr) * $inner + 0.5)}] \
            [expr {int($lg + ($fg - $lg) * $inner + 0.5)}] \
            [expr {int($lb + ($fb - $lb) * $inner + 0.5)}] \
            [expr {int(255 * $outer + 0.5)}]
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

  proc define {name} {
    variable palette
    foreach {k v} $palette($name) { set c($k) $v }
    set s [scale]
    lassign [geometry $s] r b sz
    foreach {key fill line} [list \
        bn $c(raised) $c(edge)   ba $c(hover) $c(edge) \
        bp $c(press) $c(edge)    bd $c(bg) $c(line) \
        bf $c(raised) $c(ring) \
        an $c(accent) $c(accent) aa $c(accentHover) $c(accentHover) \
        ad $c(raised) $c(line)] {
      set img($key) [roundedImage $sz $sz $r $fill $line 0 $s]
    }
    foreach {key fill} [list ti $c(tabIdle) th $c(hover) ts $c(bg)] {
      set img($key) [roundedImage [expr {$sz + 4 * $s}] [expr {$sz + 4 * $s}] \
          $r $fill $c(line) $r $s]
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
        -insertcolor $c(text) -focuscolor $c(ring) -arrowcolor $c(muted)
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
    ttk::style configure TNotebook -background $c(bg) -bordercolor $c(line) \
        -lightcolor $c(bg) -darkcolor $c(bg) -tabmargins [list [expr {4*$s}] \
        [expr {4*$s}] 0 0]
    ttk::style configure TNotebook.Tab -padding [list [expr {10*$s}] \
        [expr {3*$s}] [expr {10*$s}] [expr {3*$s}]] -foreground $c(muted) -font ModernSemi
    ttk::style map TNotebook.Tab -foreground [list selected $c(text) \
        active $c(text)] -padding [list selected [list [expr {10*$s}] \
        [expr {5*$s}] [expr {10*$s}] [expr {3*$s}]]] \
        -expand [list selected [list 0 0 0 [expr {2*$s}]]]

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
    ttk::style configure Sash -sashthickness [expr {5*$s}] -gripcount 0 \
        -background $c(line) -lightcolor $c(line) -darkcolor $c(line)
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

    # Menus and the text-like widgets that ttk does not style: Scid applies
    # these as X resources when the theme is chosen (see configure_style).
    ::styleOption $name *Menu.activeBackground $c(accent)
    ::styleOption $name *Menu.activeForeground $c(accentText)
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
      if {$want ne "" && [isStock $was $isFixed]} {
        font configure $f -family $want
      }
      # menus: semibold where the platform has such a family, bold elsewhere
      if {$f eq "font_Menu" && [isStock $was 0]} {
        set semi [firstInstalled $::modernLook::semiFonts]
        if {$semi ne ""} {
          font configure $f -family $semi
        } else {
          font configure $f -weight bold
        }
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
    foreach n {ModernBold ModernSemi ModernHdr ModernResult ModernPad ModernRule} {
      if {$n ni [font names]} { font create $n }
      font configure $n {*}$base
    }
    font configure ModernBold -weight bold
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

  proc onThemeChanged {} {
    variable themes
    if {[ttk::style theme use] in $themes} {
      applyFonts
      # configure_style, which runs first, puts the regular font back on the
      # headings of whichever theme is current
      ttk::style configure Heading -font ModernBold
    } else {
      restoreFonts
    }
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
    $w tag configure mlBody -lmargin1 14 -lmargin2 14 -rmargin 14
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

  # The text starts 1 px from the window edge in Scid. A modern theme either
  # gives the PGN text room around it (header off) or lets the header band run
  # edge to edge (header on); Scid's margins come back on leaving the theme.
  variable padSaved {}
  proc padPgn {on band} {
    variable padSaved
    set w .pgnWin.text
    if {![winfo exists $w]} return
    if {$on} {
      if {$padSaved eq ""} { set padSaved [list [$w cget -padx] [$w cget -pady]] }
      if {$band} { $w configure -padx 0 -pady 0 } else { $w configure -padx 10 -pady 6 }
    } elseif {$padSaved ne ""} {
      $w configure -padx [lindex $padSaved 0] -pady [lindex $padSaved 1]
      $w tag remove mlBody 1.0 end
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
    bind . <<ThemeChanged>> +::modernLook::onThemeChanged
    wrapPgnRefresh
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
