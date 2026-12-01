#!/usr/bin/env wish
# Copyright (C) 2026 Tommaso Bergamasco
# SPDX-License-Identifier: GPL-2.0-or-later
#
# modern_look_tk.tcl -- the modern-look plugin defines two themes that build
# every widget class Scid uses, change nothing outside them, and put the
# user's fonts back.
#
#   wish tests/tcl/modern_look_tk.tcl
#   xvfb-run -a wish tests/tcl/modern_look_tk.tcl
#
# The plugin is sourced the way start.tcl sources one, after the stand-ins for
# the few procs it calls in Scid's own code.

set fails 0
set checks 0
proc check {label cond {detail ""}} {
    incr ::checks
    if {$cond} {
        puts "  ok   $label"
    } else {
        incr ::fails
        if {$detail eq ""} { puts "  FAIL $label" } else { puts "  FAIL $label -- $detail" }
    }
}
proc checkEq {label got want} {
    check $label [expr {$got eq $want}] "got '$got' want '$want'"
}

set root [file normalize [file join [file dirname [info script]] .. ..]]

# --- stand-ins for start.tcl / menus.tcl -------------------------------------
set ::darkThemes {}
proc registerDarkTheme {name} { lappend ::darkThemes $name }
set ::themeOptions {}
proc styleOption {theme pattern value} {
    lappend ::themeOptions [list $theme $pattern $value]
}
set ::lookTheme sand
set ::menuThemesRefreshed 0
proc menuUpdateThemes {} { incr ::menuThemesRefreshed }
set ::configuredMenus 0
proc configure_menus {} { incr ::configuredMenus }
set sysUI [font actual TkDefaultFont -family]
set sysFixed [font actual TkFixedFont -family]
foreach {name size} {font_Regular 10 font_Bold 10 font_Small 8 font_Menu 10 font_Fixed 9} {
    font create $name -family $sysUI -size $size
}
font configure font_Fixed -family $sysFixed
font configure font_Bold -weight bold

# the dock tab menu reaches tk_popup; record what it is given
set ::popped {}
rename tk_popup ::tk_popup_real
proc tk_popup {menu args} { lappend ::popped [list $menu {*}$args] }

# --- stand-ins for the PGN window and what it reads from the game ------------
namespace eval ::pgn {}
set ::pgn::shortHeader 0
set ::pgn::showPhoto 0
set ::pgnTag [dict create White "Carlsen, Magnus" Black "Caruana, Fabiano" \
    WhiteElo 2839 BlackElo 2766 Event "Sinquefield Cup" Site "Saint Louis USA" \
    Date 2023.08.20 Round 3 ECO C68]
set ::pgnResult 1-0
set ::ecoGame C68a
set ::updates 0
set ::refreshCalls 0
proc sc_game {args} {
    switch -- [lindex $args 0] {
        tags { return [expr {[dict exists $::pgnTag [lindex $args 2]] ? [dict get $::pgnTag [lindex $args 2]] : ""}] }
        info { return $::pgnResult }
    }
}
proc sc_eco {args} {
    switch -- [lindex $args 0] {
        game { return $::ecoGame }
        summary { return "C68a <tab>\[Spanish: 3...a6\]<blue>x</blue><br>C68b <tab>\[Spanish: 4.Bc4\]" }
    }
}
image create photo photoB
image create photo photoW
# The real Refresh asks C++ for markup and htext turns it into text with tags;
# this one writes what that produces: the header inside a "tag" range, the moves
# as m_N, the result as a second "tag" range.
proc ::pgn::update_current_move {} { incr ::updates }
proc ::pgn::Refresh {{n 0}} {
    incr ::refreshCalls
    if {!$n || ![winfo exists .pgnWin.text]} return
    set w .pgnWin.text
    $w configure -state normal
    $w delete 1.0 end
    set hdr {}
    foreach {k v} {Event "Sinquefield Cup" Site "Saint Louis USA" Date 2023.08.20 Round 3 White "Carlsen, Magnus" Black "Caruana, Fabiano" Result 1-0} {
        append hdr "\[$k \"$v\"\]\n"
    }
    $w insert end $hdr tag "\n" {} "1.e4" m_2 " " {} "e5" m_3 " " {} "1-0" tag
    if {$::pgn::showPhoto} {
        $w image create 1.end -image photoB
    }
    $w configure -state disabled
}
toplevel .pgnWin
text .pgnWin.text -width 60 -height 20
pack .pgnWin.text

set before [ttk::style theme names]
set startTheme [ttk::style theme use]
set beforeFonts {}
foreach f {font_Regular font_Bold font_Small font_Menu font_Fixed} {
    lappend beforeFonts $f [font configure $f]
}

source [file join $root plugins 40_modern-look.tcl]

puts "\nthe themes are added and nothing else changes"
checkEq "two themes added" \
    [lsort [lmap t [ttk::style theme names] {expr {$t in $before ? [continue] : $t}}]] \
    {modern-dark modern-light}
checkEq "only the dark one is registered dark" $::darkThemes modern-dark
checkEq "the Theme menu is rebuilt once" $::menuThemesRefreshed 1
checkEq "the current theme is not switched" [ttk::style theme use] $startTheme
checkEq "a saved theme that is not ours is left alone" $::configuredMenus 0
check "fonts are untouched while no modern theme is on" \
    [expr {[lmap f {font_Regular font_Bold font_Small font_Menu font_Fixed} \
        {list $f [font configure $f]}] eq [lmap {f o} $beforeFonts {list $f $o}]}]

puts "\nimage geometry: a button image needs a stretchable middle"
foreach s {1 2 3} {
    lassign [::modernLook::geometry $s] r b sz
    check "scale $s: the image is larger than two borders" [expr {$sz > 2 * $b}] \
        "size $sz border $b"
    set im [::modernLook::roundedImage $sz $sz $r #336699 #112233 0 $s]
    checkEq "scale $s: image size" [list [image width $im] [image height $im]] [list $sz $sz]
    # corner pixel is transparent, the middle is the fill, an edge midpoint the line
    check "scale $s: the corner is transparent" [$im transparency get 0 0]
    check "scale $s: the middle is opaque" [expr {![$im transparency get [expr {$sz/2}] [expr {$sz/2}]]}]
    checkEq "scale $s: the middle is the fill colour" \
        [$im get [expr {$sz/2}] [expr {$sz/2}]] {51 102 153}
    checkEq "scale $s: the edge is the line colour" \
        [$im get [expr {$sz/2}] 0] {17 34 51}
    image delete $im
}
# a tab is open at the bottom: its bottom row is the fill, not a line
lassign [::modernLook::geometry 1] r b sz
set tab [::modernLook::roundedImage 22 22 $r #336699 #112233 $r 1]
checkEq "tab: bottom middle is the fill (open edge)" [$tab get 11 21] {51 102 153}
checkEq "tab: top middle is the line" [$tab get 11 0] {17 34 51}
check "tab: top-left corner is transparent" [$tab transparency get 0 0]
image delete $tab

puts "\nevery widget class Scid uses builds and sizes in both themes"
proc buildAll {} {
    destroy {*}[winfo children .]
    set made {}
    ttk::frame .f; pack .f -fill both -expand 1
    foreach {cls args} {
        ttk::button {-text OK}
        ttk::button {-text Go -style Accent.TButton}
        ttk::button {-text Tool -style Toolbutton}
        ttk::menubutton {-text Menu}
        ttk::entry {}
        ttk::combobox {-values {a b}}
        ttk::spinbox {-from 0 -to 9}
        ttk::checkbutton {-text Check}
        ttk::radiobutton {-text Radio}
        ttk::scale {}
        ttk::progressbar {-value 40}
        ttk::scrollbar {}
        ttk::separator {}
        ttk::labelframe {-text Group}
        ttk::treeview {-columns {a b} -show headings}
        ttk::panedwindow {}
    } {
        set w .f.w[incr n]
        $cls $w {*}$args
        pack $w -fill x
        lappend made $w
    }
    ttk::notebook .f.nb
    foreach t {one two} { ttk::frame .f.nb.$t; .f.nb add .f.nb.$t -text $t }
    pack .f.nb -fill both -expand 1
    update
    return [concat $made .f.nb]
}
foreach t {modern-light modern-dark} {
    set ::err ""
    check "$t: it can be used" [expr {![catch {ttk::style theme use $t} ::err]}] $::err
    set made {}
    check "$t: all widgets build" [expr {![catch {set made [buildAll]} ::err]}] $::err
    check "$t: a button is wider than its label alone" \
        [expr {[winfo reqwidth .f.w1] > [font measure font_Regular OK]}]
    check "$t: no widget asks for zero size" \
        [expr {[lsearch -exact [lmap w $made {expr {[winfo reqwidth $w] > 0 && [winfo reqheight $w] > 0}}] 0] < 0}]
    check "$t: the tab has the plugin's padding" \
        [expr {[lindex [ttk::style lookup TNotebook.Tab -padding] 0] >= 8}] \
        [ttk::style lookup TNotebook.Tab -padding]
    # the selected tab is joined to the pane: it grows over the pane's top line
    checkEq "$t: the selected tab overlaps the pane" \
        [lrange [ttk::style lookup TNotebook.Tab -expand selected] 3 3] 2
    # the window and field colours come from the palette
    checkEq "$t: window colour is the palette's bg" \
        [ttk::style lookup . -background] \
        [dict get $::modernLook::palette($t) bg]
    checkEq "$t: field colour is the palette's field" \
        [ttk::style lookup TEntry -fieldbackground] \
        [dict get $::modernLook::palette($t) field]
}

puts "\nfonts follow the theme and come back"
# pick an installed family that is not the one the fonts have now, so a change
# is visible whatever fonts the machine has
set other ""
foreach fam [font families] {
    if {$fam ne $sysUI && $fam ne $sysFixed && [string index $fam 0] ne "@"} {
        set other $fam; break
    }
}
check "the test machine has a second font family" [expr {$other ne ""}]
set ::modernLook::uiFonts [list "no such font" $other]
set ::modernLook::fixedFonts [list $other]
ttk::style theme use modern-light
::modernLook::onThemeChanged
checkEq "UI fonts take the first installed family of the list" [font configure font_Regular -family] $other
checkEq "bold and small too" [font configure font_Small -family] $other
checkEq "the fixed font takes the fixed list" [font configure font_Fixed -family] $other
checkEq "sizes are not touched" [font configure font_Small -size] 8
checkEq "weights are not touched" [font configure font_Bold -weight] bold
ttk::style theme use $startTheme
::modernLook::onThemeChanged
set after {}
foreach f {font_Regular font_Bold font_Small font_Menu font_Fixed} {
    lappend after $f [font configure $f]
}
checkEq "leaving the theme puts every font back exactly" $after $beforeFonts
::modernLook::onThemeChanged
checkEq "and a second restore changes nothing" [font configure font_Regular -family] $sysUI
# a family the user picked is not Scid's default, so it stays
set ::modernLook::uiFonts [list $other]
set ::modernLook::fixedFonts [list $other]
font configure font_Small -family $sysFixed
font configure font_Bold -family "A Font The User Chose"
ttk::style theme use modern-light
::modernLook::onThemeChanged
checkEq "the stock UI font is replaced" [font configure font_Regular -family] $other
checkEq "a font the user chose is not replaced" [font configure font_Bold -family] "A Font The User Chose"
ttk::style theme use $startTheme
::modernLook::onThemeChanged
checkEq "and it is still theirs after leaving" [font configure font_Bold -family] "A Font The User Chose"
font configure font_Bold -family $sysUI
font configure font_Small -family $sysUI
set ::modernLook::uiFonts {"no such font"}
set ::modernLook::fixedFonts {"no such font"}
ttk::style theme use modern-dark
::modernLook::onThemeChanged
checkEq "with none of the listed fonts installed nothing changes" \
    [font configure font_Regular -family] $sysUI
ttk::style theme use $startTheme
::modernLook::onThemeChanged

puts "\ncontrast: text 4.5:1, the border of anything you operate 3:1 (WCAG 2.1)"
proc lum {hex} {
    scan $hex "#%2x%2x%2x" r g b
    set l 0.0
    foreach c [list $r $g $b] k {0.2126 0.7152 0.0722} {
        set c [expr {$c / 255.0}]
        set c [expr {$c <= 0.03928 ? $c / 12.92 : pow(($c + 0.055) / 1.055, 2.4)}]
        set l [expr {$l + $k * $c}]
    }
    return $l
}
proc ratio {a b} {
    set la [lum $a]; set lb [lum $b]
    if {$la < $lb} { lassign [list $la $lb] lb la }
    return [expr {($la + 0.05) / ($lb + 0.05)}]
}
foreach t {modern-light modern-dark} {
    array set c $::modernLook::palette($t)
    foreach {label a b min} {
        "text on the window" text bg 7
        "muted text on the window" muted bg 4.5
        "muted text on an idle tab" muted tabIdle 4.5
        "muted text on a field" muted field 4.5
        "muted text on the header band" muted card 4.5
        "text on the header band" text card 7
        "result colour on the header band" ring card 3
        "button text on the accent button" accentText accent 4.5
        "button text on the hovered accent button" accentText accentHover 4.5
        "button border on the window" edge bg 3
        "entry border on a field" edge field 3
        "focus ring on the window" ring bg 3
        "disabled text on the window" disabledText bg 2.5
    } {
        set r [ratio $c($a) $c($b)]
        check [format "%s: %s %.2f:1 (min %s)" $t $label $r $min] [expr {$r >= $min}]
    }
    array unset c
}

puts "\ndepth: raised keys, panes as cards on a backdrop"
foreach s {1 2 3} {
    lassign [::modernLook::geometry $s] r b sz
    set im [::modernLook::roundedImage $sz $sz $r #336699 #112233 0 $s #ff0000 [expr {2 * $s}]]
    checkEq "scale $s: the bottom edge is the lip colour" \
        [$im get [expr {$sz/2}] [expr {$sz - 1}]] {255 0 0}
    checkEq "scale $s: above the lip it is the fill again" \
        [$im get [expr {$sz/2}] [expr {$sz - 2 * $s - 1}]] {51 102 153}
    checkEq "scale $s: the top edge is not changed" [$im get [expr {$sz/2}] 0] {17 34 51}
    checkEq "scale $s: nor is the middle" [$im get [expr {$sz/2}] [expr {$sz/2}]] {51 102 153}
    image delete $im
}
foreach s {1 2 3} {
    lassign [::modernLook::geometry $s] r b sz
    set tb [::modernLook::roundedImage 40 40 $r #336699 #112233 $r $s {} 0 #00ff00 [expr {3 * $s}]]
    checkEq "scale $s: the tab's top edge is the bar colour" [$tb get 20 0] {0 255 0}
    checkEq "scale $s: the bar is [expr {3 * $s}] px" [$tb get 20 [expr {3 * $s - 1}]] {0 255 0}
    checkEq "scale $s: below the bar it is the fill" [$tb get 20 [expr {3 * $s + 1}]] {51 102 153}
    check "scale $s: the bar follows the rounded corner" [$tb transparency get 0 0]
    image delete $tb
}
foreach t {modern-light modern-dark} {
    array set c $::modernLook::palette($t)
    check "$t: tabs behind are darker than the pane in front" [expr {[lum $c(tabIdle)] < [lum $c(bg)]}]
    check "$t: and the bar on the front tab can be told from the pane (3:1)" \
        [expr {[ratio $c(ring) $c(bg)] >= 3}] [ratio $c(ring) $c(bg)]
    array unset c
}
foreach s {1 2 3} {
    lassign [::modernLook::cardGeometry $s] m mb rb cw ch
    set cd [::modernLook::cardImage $cw $ch $m $mb $rb #336699 #112233 0.5]
    checkEq "scale $s: card image size" [list [image width $cd] [image height $cd]] [list $cw $ch]
    check "scale $s: the corner above the margin is empty" [$cd transparency get 0 0]
    checkEq "scale $s: the top edge of the card is its line" [$cd get [expr {$cw/2}] 0] {17 34 51}
    checkEq "scale $s: the inside is the fill" [$cd get [expr {$cw/2}] [expr {$ch/2}]] {51 102 153}
    check "scale $s: the card's side margin holds no fill" \
        [expr {[$cd transparency get 0 [expr {$ch/2}]] || [$cd get 0 [expr {$ch/2}]] eq "0 0 0"}]
    set last [expr {$ch - 1}]
    check "scale $s: the shadow is below the card (opaque, black)" \
        [expr {![$cd transparency get [expr {$cw/2}] [expr {$ch - $mb}]] &&
            [$cd get [expr {$cw/2}] [expr {$ch - $mb}]] eq "0 0 0"}]
    check "scale $s: and fades out before the image ends" [$cd transparency get [expr {$cw/2}] $last]
    image delete $cd
}
foreach t {modern-light modern-dark} {
    array set c $::modernLook::palette($t)
    check "$t: the backdrop is darker than the window" [expr {[lum $c(well)] < [lum $c(bg)]}]
    check "$t: the lip is darker than the key" [expr {[lum $c(lip)] < [lum $c(raised)]}]
    check "$t: the accent lip is darker than the accent" [expr {[lum $c(accentLip)] < [lum $c(accent)]}]
    check "$t: the shadow is a fraction" [expr {$c(shadow) > 0 && $c(shadow) < 1}]
    ttk::style theme use $t
    checkEq "$t: the notebook stands on the backdrop" [ttk::style lookup TNotebook -background] $c(well)
    checkEq "$t: so do the gutters between panes" \
        [list [ttk::style lookup Sash -background] [ttk::style lookup TPanedwindow -background]] \
        [list $c(well) $c(well)]
    checkEq "$t: the pane is a card element" [lindex [ttk::style layout TNotebook] 0] Modern.client
    destroy {*}[winfo children .]
    ttk::notebook .nb
    pack .nb -fill both -expand 1
    ttk::frame .nb.p
    .nb add .nb.p -text Pane
    wm geometry . 300x200
    update
    lassign [::modernLook::cardGeometry [::modernLook::scale]] m mb rb cw ch
    set sc [::modernLook::scale]
    check "$t: the pane is inset by the card margins" \
        [expr {[winfo x .nb.p] >= $m + $sc && [winfo width .nb] - [winfo x .nb.p] - [winfo width .nb.p] >= $m + $sc}] \
        "x [winfo x .nb.p] w [winfo width .nb.p] of [winfo width .nb]"
    check "$t: and clear of the shadow below" \
        [expr {[winfo height .nb] - [winfo y .nb.p] - [winfo height .nb.p] >= $mb + $sc}] \
        "y [winfo y .nb.p] h [winfo height .nb.p] of [winfo height .nb]"
    destroy .nb
    array unset c
}
ttk::style theme use $startTheme

puts "\nweights: bold headings, a semibold slot, bold menus"
set semi $other
set ::modernLook::semiFonts [list "no such family"]
set ::modernLook::uiFonts [list $other]
ttk::style theme use modern-light
::modernLook::onThemeChanged
checkEq "ModernBold is bold" [font configure ModernBold -weight] bold
checkEq "the header font is the UI size plus 3" [font configure ModernHdr -size] 13
checkEq "the header font is bold" [font configure ModernHdr -weight] bold
checkEq "no semibold family: the semibold slot is regular" [font configure ModernSemi -weight] normal
checkEq "no semibold family: menus are bold" [font configure font_Menu -weight] bold
checkEq "headings use ModernBold" [ttk::style lookup Heading -font] ModernBold
checkEq "tab titles are bold, so the names of the windows have weight" \
    [list [ttk::style lookup TNotebook.Tab -font] [font configure ModernTab -weight]] {ModernTab bold}
ttk::style theme use $startTheme
::modernLook::onThemeChanged
checkEq "leaving the theme: menus are as they were" [font configure font_Menu -weight] normal
set ::modernLook::semiFonts [list $other]
set ::modernLook::uiFonts [list "no such font"]
ttk::style theme use modern-light
::modernLook::onThemeChanged
checkEq "a semibold family is used for the slot" [font configure ModernSemi -family] $other
checkEq "and for the menus, which stay regular weight" \
    [list [font configure font_Menu -family] [font configure font_Menu -weight]] [list $other normal]
ttk::style theme use $startTheme
::modernLook::onThemeChanged

puts "\nthe PGN header"
# the widget builders above clear the root window; the PGN window comes after
destroy .pgnWin
toplevel .pgnWin
text .pgnWin.text -width 120 -height 24
pack .pgnWin.text -fill both -expand 1
update
# the header text as lines, tabs shown as |
proc ::hdr {} {
    set w .pgnWin.text
    lassign [$w tag ranges tag] a b
    return [lmap l [split [string trimright [$w get $a $b] "\n"] "\n"] \
        {string trim [string map [list \t |] $l] " "}]
}
set meta "Sinquefield Cup  \u00b7  Saint Louis USA  \u00b7  2023.08.20  \u00b7  Round 3"
set padBefore [list [.pgnWin.text cget -padx] [.pgnWin.text cget -pady]]
ttk::style theme use $startTheme
::pgn::Refresh 1
check "outside a modern theme Scid's lines are untouched" \
    [string match {\[Event "Sinquefield Cup"\]*} [.pgnWin.text get 1.0 end]]
ttk::style theme use modern-light
::modernLook::onThemeChanged
check "the tag lines are gone" [expr {![string match {*\[Event*} [.pgnWin.text get 1.0 end]]}]

puts "  wide window: the players face each other across the result"
set lines [::hdr]
checkEq "row 1: white | result | black" [lindex $lines 1] "|Carlsen, Magnus|1-0|Caruana, Fabiano"
checkEq "row 2: the ratings under the names" [lindex $lines 2] "|2839||2766"
checkEq "event, place, date, round on one centred line" [lindex $lines 3] $meta
checkEq "ECO and the opening, from the table" [lindex $lines 4] "C68  Spanish: 3...a6"
checkEq "blank pad above and below, a hairline at the foot" \
    [list [lindex $lines 0] [lindex $lines 5] [lindex $lines 6] [llength $lines]] [list "" "" "" 7]
lassign [.pgnWin.text tag cget mlRow -tabs] x1 al1 xc al2 x2 al3
checkEq "white's name ends at a right tab, the result is centred, black's starts at a left tab" \
    [list $al1 $al2 $al3] {right center left}
check "the stops are in order around the middle" [expr {$x1 < $xc && $xc < $x2}] "$x1 $xc $x2"
check "and the middle is the middle of the window" \
    [expr {abs($xc - [winfo width .pgnWin.text] / 2) <= 1}] "$xc [winfo width .pgnWin.text]"
checkEq "the event and the opening are centred" [.pgnWin.text tag cget mlCenter -justify] center
check "the header keeps the 'tag' tag, so a click still toggles it" \
    [expr {[llength [.pgnWin.text tag ranges tag]] == 4}]
checkEq "the band is the card colour of the theme" \
    [.pgnWin.text tag cget mlBand -background] [dict get $::modernLook::palette(modern-light) card]
check "the band covers the header from edge to edge: one range, same as 'tag'" \
    [expr {[.pgnWin.text tag ranges mlBand] eq [lrange [.pgnWin.text tag ranges tag] 0 1]}]
checkEq "the hairline under the band is the line colour" \
    [.pgnWin.text tag cget mlRule -background] [dict get $::modernLook::palette(modern-light) line]
check "the moves keep their m_N tags (click to navigate)" \
    [expr {[llength [.pgnWin.text tag ranges m_2]] == 2 && [llength [.pgnWin.text tag ranges m_3]] == 2}]
checkEq "the move text is intact" [.pgnWin.text get {m_2.first} {m_3.last}] "1.e4 e5"
check "the result at the end is untouched" [expr {[.pgnWin.text get end-4c end-1c] eq "1-0"}]
check "the current move is brought back into view" [expr {$::updates > 0}]
checkEq "the text runs edge to edge" \
    [list [.pgnWin.text cget -padx] [.pgnWin.text cget -pady]] {0 0}
checkEq "the moves get their own side margins, from the end of the header" \
    [list [lindex [.pgnWin.text tag ranges mlBody] 0] [.pgnWin.text tag cget mlBody -lmargin1]] \
    [list [lindex [.pgnWin.text tag ranges tag] 1] 14]

puts "  narrow window (a docked pane): centred, one under the other"
.pgnWin.text configure -width 24
update
::pgn::Refresh 1
set lines [::hdr]
checkEq "the names stack around the result, ratings beside them" \
    [lrange $lines 1 3] [list "Carlsen, Magnus  (2839)" "1-0" "Caruana, Fabiano  (2766)"]
checkEq "then the event line and the opening" [lrange $lines 4 5] \
    [list $meta "C68  Spanish: 3...a6"]

puts "  the layout follows the window"
.pgnWin.text configure -width 120
update
set calls $::refreshCalls
::modernLook::relayoutPgn
checkEq "wide again after a resize" [lindex [::hdr] 1] "|Carlsen, Magnus|1-0|Caruana, Fabiano"
checkEq "a resize redraws the header only, not the game" $::refreshCalls $calls
set ::modernLook::relayouts 0
foreach a [after info] { after cancel $a }
::modernLook::pgnResized .pgnWin.text 900
checkEq "a resize by a lot is scheduled" [llength [after info]] 1
foreach a [after info] { after cancel $a }
::modernLook::pgnResized .pgnWin.text [expr {$::modernLook::lastWidth + 2}]
checkEq "a resize by a pixel or two is not" [llength [after info]] 0
set ::modernLook::relayouts 2
::modernLook::pgnResized .pgnWin.text 900
checkEq "and a header already redrawn twice for this game is left alone" [llength [after info]] 0
set ::modernLook::relayouts 0

puts "  short header, unknown names, photos"
set ::pgn::shortHeader 1
::pgn::Refresh 1
checkEq "short: names, result and ratings; no event, no opening" [lrange [::hdr] 1 2] \
    [list "|Carlsen, Magnus|1-0|Caruana, Fabiano" "|2839||2766"]
check "short: nothing else" [expr {[llength [::hdr]] == 5}]
set ::pgn::shortHeader 0
set ::pgnTag [dict create White "" Black "Beta" WhiteElo 0 BlackElo "" Event "" Site "?" Date ????.??.?? Round ?]
set ::pgnResult *
set ::ecoGame {}
::pgn::Refresh 1
checkEq "unknown player, no rating, unknown result" [lrange [::hdr] 1 end-2] [list "|?|*|Beta"]
set ::pgnTag [dict create White "Carlsen, Magnus" Black "Caruana, Fabiano" \
    WhiteElo 2839 BlackElo 2766 Event "Sinquefield Cup" Site "Saint Louis USA" \
    Date 2023.08.20 Round 3 ECO C68]
set ::pgnResult 1-0
set ::ecoGame C68a
image create photo photoB -width 8 -height 8
set ::pgn::showPhoto 1
::pgn::Refresh 1
checkEq "Scid's photo, which sat in the header, is gone" [.pgnWin.text dump -image 1.0 end] {}
set ::pgn::showPhoto 0

puts "  switching off"
set ::modernLook::pgnHeader 0
::pgn::Refresh 1
check "pgnHeader 0 gives Scid's own lines back" \
    [string match {\[Event*} [.pgnWin.text get 1.0 end]]
checkEq "and plain padding" \
    [list [.pgnWin.text cget -padx] [.pgnWin.text cget -pady]] {10 6}
set ::modernLook::pgnHeader 1
::pgn::Refresh 1
ttk::style theme use $startTheme
::modernLook::onThemeChanged
check "leaving the theme redraws the header as Scid's own lines" \
    [string match {\[Event*} [.pgnWin.text get 1.0 end]]
checkEq "and the text margins are Scid's again" \
    [list [.pgnWin.text cget -padx] [.pgnWin.text cget -pady]] $padBefore
check "and the moves lose the margin tag" [expr {[.pgnWin.text tag ranges mlBody] eq ""}]

puts "\nthe dock tab menu"
proc dockMenu {} {
    destroy .ctxtMenu
    menu .ctxtMenu -tearoff 0
    foreach {lbl cmd} {
        {Move to top}    {::docking::move_tab_ .w .nb n}
        {Move to bottom} {::docking::move_tab_ .w .nb s}
        {Move to left}   {::docking::move_tab_ .w .nb w}
        {Move to right}  {::docking::move_tab_ .w .nb e}
    } { .ctxtMenu add command -label $lbl -command $cmd }
    .ctxtMenu add separator
    .ctxtMenu add command -label Undock -command {::win::undockWindow .w .nb}
    .ctxtMenu add command -label Close -command {::win::closeWindow .w}
}
set ::popped {}
ttk::style theme use $startTheme
dockMenu
tk_popup .ctxtMenu 10 20
checkEq "tk_popup still forwards its arguments" [lindex $::popped 0] {.ctxtMenu 10 20}
checkEq "outside a modern theme the labels are untouched" \
    [.ctxtMenu entrycget 0 -label] {Move to top}
ttk::style theme use modern-light
dockMenu
tk_popup .ctxtMenu 10 20
set want {
    0 "\u2191  Move to top"  1 "\u2193  Move to bottom"
    2 "\u2190  Move to left" 3 "\u2192  Move to right"
    5 "\u2197  Undock"       6 "\u00d7  Close"
}
foreach {i lbl} $want {
    checkEq "entry $i gets its glyph and keeps its words" [.ctxtMenu entrycget $i -label] $lbl
}
check "the commands are the original ones" \
    [expr {[.ctxtMenu entrycget 3 -command] eq {::docking::move_tab_ .w .nb e}}]
menu .other -tearoff 0
.other add command -label "Move to top" -command {::docking::move_tab_ .w .nb n}
set ::popped {}
tk_popup .other 1 2
checkEq "another menu is not decorated" [.other entrycget 0 -label] "Move to top"
checkEq "and still reaches the real tk_popup" [lindex $::popped 0] {.other 1 2}

puts "\nwhat the plugin takes from Scid's own code is still there"
# There is no plugin API: the plugin leans on these names, so a rename in the
# application has to break this test and not the user's look.
proc fileText {rel} {
    set fd [open [file join $::root {*}$rel] rb]
    set t [read $fd]; close $fd
    return $t
}
set start [fileText {tcl start.tcl}]
set menus [fileText {tcl menus.tcl}]
set win [fileText {tcl utils win.tcl}]
foreach {label text pattern} [list \
    "registerDarkTheme (dark themes get the light-on-dark icons)" $start {proc ::registerDarkTheme \{themeName\}} \
    "styleOption (per-theme X resources)" $start {proc styleOption \{themeName pattern value\}} \
    "configure_menus (menu colours follow the theme)" $start {proc configure_menus \{\}} \
    "menuUpdateThemes (the Theme menu lists ttk::style theme names)" $menus {proc menuUpdateThemes \{\}} \
    "the dock tab menu is .ctxtMenu" $win {set m \.ctxtMenu} \
    "its Move entries run ::docking::move_tab_ with n s w e" $win {::docking::move_tab_ \$wnd \$noteb e} \
    "its Undock entry runs ::win::undockWindow" $win {-command "::win::undockWindow \$wnd \$noteb"} \
    "its Close entry runs ::win::closeWindow" $win {-command "::win::closeWindow \$wnd"} \
    "the fonts are font_Regular, font_Bold, font_Small, font_Fixed" $start {font_Regular} \
] {
    check $label [regexp -- $pattern $text]
}
set pgnSrc [fileText {tcl windows pgn.tcl}]
foreach {label pattern} {
    "the PGN window is refreshed by ::pgn::Refresh" {proc Refresh \{ \{pgnNeedsUpdate 0\} \}}
    "which asks for the short header option" {-short \$::pgn::shortHeader}
    "and draws it through htext" {::htext::display \.pgnWin\.text \$pgnStr}
    "a click on the 'tag' range toggles the short header" {\$w\.text tag bind tag <ButtonRelease-1>}
    "the current move is moved by ::pgn::update_current_move" {proc update_current_move \{\}}
} {
    check $label [regexp -- $pattern $pgnSrc]
}
check "font_Fixed is made from the Fixed option" [regexp {font_\$name} $start]
check "a dark theme name keeps the word dark that board.tcl looks for" \
    [expr {[regexp {string first "dark" \[ttk::style theme use\]} [fileText {tcl board.tcl}]]
        && [string first dark modern-dark] >= 0}]

puts "\nthe plugin is plain ASCII, so no editor or code page can change it"
set fd [open [file join $root plugins 40_modern-look.tcl] rb]
set src [read $fd]; close $fd
check "no byte above 127" [expr {![regexp {[\x80-\xff]} $src]}]

puts "\n$checks checks, $fails failures"
exit [expr {$fails ? 1 : 0}]
