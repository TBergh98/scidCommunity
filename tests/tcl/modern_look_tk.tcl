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

# "--tab-probe SCALING": the themes are defined once, at the scaling they are
# loaded with, so the dock tab icon is measured in a child process per scaling
# (see "dock tab icons" below); the child prints its results and exits.
set tabProbe [expr {[lindex $argv 0] eq "--tab-probe"}]
if {$tabProbe} { tk scaling [lindex $argv 1] }

# --- stand-ins for start.tcl / menus.tcl -------------------------------------
set ::darkThemes {}
set ::highcolor #b0d0e0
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

# ::docking::identify_tab_ takes a click as one on the tab's icon (close or
# menu) when it falls in the first 4 + 16 px of the tab. Every pixel of the
# icon, as the theme draws it, has to be in there, for the tab in front and
# the ones behind. The icon is where the tab's label element starts
# (-compound left); the real identify_tab_ is lifted out of win.tcl.
proc tabProbe {} {
    set fd [open [file join $::root tcl utils win.tcl] rb]
    set src [read $fd]; close $fd
    regexp {proc ::docking::identify_tab_ .*?\r?\n\}\r?\n} $src p
    namespace eval ::docking {}
    eval $p
    image create photo probeIcon -width 16 -height 16
    foreach t {modern-light modern-dark} {
        ttk::style theme use $t
        destroy .probe
        ttk::notebook .probe
        foreach n {1 2 3} {
            ttk::frame .probe.f$n
            .probe add .probe.f$n -text [string repeat Tab $n] -image probeIcon -compound left
        }
        pack .probe -fill both -expand 1
        foreach sel {0 1} {
            .probe select $sel
            update
            foreach tab {0 1 2} {
                # a row through the middle of the label, the first x of the tab
                # and of its label
                set y -1; set left -1; set label -1
                for {set yy 0} {$yy < 80 && $label < 0} {incr yy} {
                    for {set x 0} {$x < [winfo width .probe]} {incr x} {
                        if {[.probe identify tab $x $yy] ne $tab} continue
                        if {$left < 0} { set left $x }
                        if {[string match *label [.probe identify element $x $yy]]} {
                            set y $yy; set label $x; break
                        }
                    }
                    if {$label < 0} { set left -1 }
                }
                set missed 0
                for {set x $label} {$x < $label + 16} {incr x} {
                    lassign [::docking::identify_tab_ .probe $x $y] hit isIcon
                    if {$hit ne $tab || !$isIcon} { incr missed }
                }
                puts [list probe $t [::modernLook::scale] $sel $tab \
                    [expr {$label - $left}] $missed]
            }
        }
    }
}
if {$tabProbe} { tabProbe; exit }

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
    check "$t: the tab has the plugin's padding on the right" \
        [expr {[lindex [ttk::style lookup TNotebook.Tab -padding] 2] >= 8}] \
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

puts "\ndock tab icons: the whole icon is in the zone identify_tab_ takes as the icon"
# 1.3333 is 96 dpi (100 %), 2.0 is 150 %, 2.6667 is 200 %, 4.0 is 300 %
foreach scaling {1.3333 2.0 2.6667 4.0} {
    set out ""
    catch {exec [info nameofexecutable] [info script] --tab-probe $scaling} out
    set rows [lsearch -all -inline -index 0 [split $out \n] probe]
    checkEq "scaling $scaling: 2 themes x 2 selections x 3 tabs measured" [llength $rows] 12
    foreach row $rows {
        lassign $row - t s sel tab offset missed
        checkEq "scaling $scaling (scale $s) $t, tab $sel in front: tab $tab's icon\
            ($offset px in) is all in the zone" $missed 0
    }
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

# The tick of a check entry is a colour the theme gives (Windows: black by
# default). The option database cannot drop modern-dark's, so leaving for a
# theme without its own puts that theme's text colour back.
array set dark $::modernLook::palette(modern-dark)
checkEq "modern-dark gives menu ticks its text colour" \
    [lindex [lsearch -inline -index 1 \
        [lsearch -all -inline -index 0 $::themeOptions modern-dark] *Menu.selectColor] 2] \
    $dark(text)
toplevel .tickTest
option add *Menu.selectColor $dark(text) interactive
ttk::style theme use clam
::modernLook::onThemeChanged
menu .tickTest.m
checkEq "leaving it, a new menu ticks in the theme's text colour" \
    [.tickTest.m cget -selectcolor] [ttk::style lookup . -foreground]
destroy .tickTest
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
        "the user's comment on a field" comment field 7
        "the user's comment on the info bar" comment bg 7
        "PGN NAG on a field" nag field 4.5
        "review comment on a field" spanReview field 4.5
        "review comment on the info bar" spanReview bg 4.5
        "coach comment on a field" spanCoach field 4.5
        "coach comment on the info bar" spanCoach bg 4.5
        "red book move on a field" bookRed field 4.5
        "green book move on a field" bookGreen field 4.4
        "blue book move on a field" bookBlue field 4.5
        "book header on a field" bookHdr field 4.5
        "engine best line on a field" pvBest field 4.5
        "stored engine score on a field" evalScore field 4.5
        "selected text on the selection" accentText accent 4.5
        "pane outline on the backdrop" cardLine well 1.5
    } {
        set r [ratio $c($a) $c($b)]
        check [format "%s: %s %.2f:1 (min %s)" $t $label $r $min] [expr {$r >= $min}]
    }
    # the hue does most of the work; dark's review green is nearly as light
    foreach k {spanReview spanCoach} {
        set r [expr {[ratio $c(comment) $c(field)] / [ratio $c($k) $c(field)]}]
        check [format "%s: the user's comment stands out from %s (%.2f times, min 1.2)" $t $k $r] \
            [expr {$r >= 1.2}]
    }
    array unset c
}
check "modern-dark: the review's green is a light one (min 7), a muted one was hard to read" \
    [expr {[ratio [dict get $::modernLook::palette(modern-dark) spanReview] \
        [dict get $::modernLook::palette(modern-dark) field]] >= 7}]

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

puts "\nweights: bold headings, a semibold slot, regular menus"
set semi $other
set ::modernLook::semiFonts [list "no such family"]
set ::modernLook::uiFonts [list $other]
ttk::style theme use modern-light
::modernLook::onThemeChanged
checkEq "ModernBold is bold" [font configure ModernBold -weight] bold
checkEq "the header font is the UI size plus 3" [font configure ModernHdr -size] 13
checkEq "the header font is bold" [font configure ModernHdr -weight] bold
checkEq "no semibold family: the semibold slot is regular" [font configure ModernSemi -weight] normal
checkEq "menus stay regular, like the system's menu bar" [font configure font_Menu -weight] normal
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
check "but not for the menus, which stay regular" \
    [expr {[font configure font_Menu -family] ne $other && [font configure font_Menu -weight] eq "normal"}]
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

puts "  variations keep one indent per level"
# htext makes its ipN tags when the window opens, before the plugin's own tags:
# dropping mlBody makes the plugin create it again after them, hence on top
.pgnWin.text tag delete mlBody
foreach {t x} {ip1 25 ip2 50 ip3 75} {
    .pgnWin.text tag configure $t -lmargin1 $x -lmargin2 $x
}
# the left edge, on screen, of the main line and of each level under it
proc ::edges {} {
    set w .pgnWin.text
    $w configure -state normal
    set at [$w index end-1c]
    $w insert end "\n4.c3\n" {} "( 4.d4\n" ip1 "( 5.c3\n" {ip1 ip2} \
        "( 5...dxc3\n" {ip1 ip2 ip3} "( 4.O-O\n" ip1
    $w configure -state disabled
    ::modernLook::decoratePgn
    update
    set at [expr {int([$w search 4.c3 1.0])}]
    set xs {}
    for {set l $at} {$l < $at + 5} {incr l} {
        $w see $l.0
        lappend xs [lindex [$w dlineinfo $l.0] 0]
    }
    set main [lindex $xs 0]
    return [list $main [lmap x $xs {expr {$x - $main}}]]
}
::pgn::Refresh 1
lassign [::edges] mainEdge steps
checkEq "each level is one step right of its parent, siblings line up" $steps {0 25 50 75 25}
::pgn::Refresh 1
checkEq "a second refresh does not add up" [::edges] [list $mainEdge $steps]

puts "  switching off"
set ::modernLook::pgnHeader 0
::pgn::Refresh 1
checkEq "without the band the levels start at the text's own padding" \
    [.pgnWin.text tag cget ip1 -lmargin1] 25
check "pgnHeader 0 gives Scid's own lines back" \
    [string match {\[Event*} [.pgnWin.text get 1.0 end]]
checkEq "and plain padding" \
    [list [.pgnWin.text cget -padx] [.pgnWin.text cget -pady]] {10 6}
checkEq "and some line spacing" [.pgnWin.text cget -spacing2] 3
set ::modernLook::pgnHeader 1
::pgn::Refresh 1
ttk::style theme use $startTheme
::modernLook::onThemeChanged
check "leaving the theme redraws the header as Scid's own lines" \
    [string match {\[Event*} [.pgnWin.text get 1.0 end]]
checkEq "and the text margins are Scid's again" \
    [list [.pgnWin.text cget -padx] [.pgnWin.text cget -pady]] $padBefore
checkEq "and the line spacing too" [.pgnWin.text cget -spacing2] 0
check "and the moves lose the margin tag" [expr {[.pgnWin.text tag ranges mlBody] eq ""}]
checkEq "and the variations are indented as Scid does" \
    [lmap t {ip1 ip2 ip3} {.pgnWin.text tag cget $t -lmargin1}] {25 50 75}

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

puts "\nPGN and book colours follow the theme"
set ::resets 0
namespace eval ::pgn { proc ResetColors {} { incr ::resets } }
array set ::pgnColor {Comment #008b00 Nag #cf6403}
ttk::style theme use modern-dark
::modernLook::onThemeChanged
checkEq "modern-dark: Scid's default comment colour becomes the dark one" \
    [list $::pgnColor(Comment) $::pgnColor(Nag)] \
    [list [dict get $::modernLook::palette(modern-dark) comment] [dict get $::modernLook::palette(modern-dark) nag]]
check "and the PGN views are told" [expr {$::resets == 1}]
ttk::style theme use $startTheme
::modernLook::onThemeChanged
checkEq "another theme: Scid's defaults come back" \
    [list $::pgnColor(Comment) $::pgnColor(Nag)] [list #008b00 #cf6403]
ttk::style theme use modern-light
::modernLook::onThemeChanged
checkEq "modern-light: its own comment colour" $::pgnColor(Comment) \
    [dict get $::modernLook::palette(modern-light) comment]
ttk::style theme use modern-dark
::modernLook::onThemeChanged
checkEq "and from there straight to the dark one" $::pgnColor(Comment) \
    [dict get $::modernLook::palette(modern-dark) comment]
foreach past {#86e09a #1a7f37} {
    set ::pgnColor(Comment) $past
    ::modernLook::onThemeChanged
    checkEq "$past, saved by an earlier version of the themes, is not the user's choice" \
        $::pgnColor(Comment) [dict get $::modernLook::palette(modern-dark) comment]
}
checkEq "the text cursor is the text colour (classic text widgets copy '.')" \
    [ttk::style lookup . -insertbackground] [dict get $::modernLook::palette(modern-dark) text]
set ::pgnColor(Comment) #123456
ttk::style theme use modern-dark
::modernLook::onThemeChanged
checkEq "a colour the user picked is left alone" $::pgnColor(Comment) #123456
destroy {*}[winfo children .]
toplevel .bookWin
ttk::frame .bookWin.main
frame .bookWin.1
text .bookWin.1.booktext
.bookWin.1.booktext tag configure obrBlue -foreground blue3
::modernLook::decorateBook
checkEq "modern-dark: blue book moves take the readable blue" \
    [.bookWin.1.booktext tag cget obrBlue -foreground] [dict get $::modernLook::palette(modern-dark) bookBlue]
checkEq "the book's side panel has a margin" [.bookWin.main cget -padding] {10 8}
checkEq "book rows have a pixel of air" [.bookWin.1.booktext cget -spacing1] 1
checkEq "the next move is marked with a dark blue, not the board highlight" \
    [.bookWin.1.booktext tag cget nextmove -background] [dict get $::modernLook::palette(modern-dark) bookNext]
array set c $::modernLook::palette(modern-dark)
foreach k {text bookRed bookGreen bookBlue} {
    set r [ratio $c($k) $c(bookNext)]
    check [format "modern-dark: %s on the next-move mark %.2f:1 (min 4.5)" $k $r] [expr {$r >= 4.5}]
}
array unset c
ttk::style theme use $startTheme
::modernLook::onThemeChanged
checkEq "another theme: Scid's blue" [.bookWin.1.booktext tag cget obrBlue -foreground] #0000cd
checkEq "and no margin" [.bookWin.main cget -padding] 0
checkEq "and the board highlight marks the next move again" [.bookWin.1.booktext tag cget nextmove -background] $::highcolor
destroy .bookWin
proc ::applyThemeStyle {style w} { $w configure -background [ttk::style lookup $style -background] }
ttk::style theme use modern-dark
frame .pv1
foreach w {.engineWin1 .pv1.engineWin2} {
    frame $w; frame $w.display; frame $w.stored_eval
    text $w.display.pv_lines; text $w.stored_eval.text
    $w.display.pv_lines tag configure blue -foreground DodgerBlue3
    $w.stored_eval.text tag configure score -foreground blue
}
::modernLook::decorateEngine
foreach w {.engineWin1 .pv1.engineWin2} {
    checkEq "modern-dark: $w best line takes the readable blue"         [$w.display.pv_lines tag cget blue -foreground] [dict get $::modernLook::palette(modern-dark) pvBest]
    checkEq "modern-dark: $w stored score takes the readable blue"         [$w.stored_eval.text tag cget score -foreground] [dict get $::modernLook::palette(modern-dark) evalScore]
}
checkEq "the stored-evaluation pane takes the theme's field"     [.engineWin1.stored_eval.text cget -background] [ttk::style lookup Treeview -background]
ttk::style theme use $startTheme
::modernLook::onThemeChanged
checkEq "another theme: Scid's DodgerBlue3" [.engineWin1.display.pv_lines tag cget blue -foreground] #1874cd
checkEq "and Scid's blue score" [.engineWin1.stored_eval.text tag cget score -foreground] #0000ff
destroy .engineWin1 .pv1
rename ::applyThemeStyle {}

puts "\nlists in fixed colours: Merge Game preview, finder, tournaments, players..."
# The harness has no windows of Scid's: each gets its own tags, read from its
# source, so a colour added there is checked here.
proc sourceText {rel} {
    set fd [open [file join $::root {*}$rel] rb]
    set t [read $fd]; close $fd
    return $t
}
set lists {}
foreach {rel w class} {
    {tcl end.tcl} .mergeDialog.f.text text
    {tcl file finder.tcl} .finder.t.text text
    {tcl windows tourney.tcl} .tourney.t.text text
    {tcl windows pfinder.tcl} .plist.t.text text
    {tcl windows stats.tcl} .statsWin.stats text
    {tcl tools iccf.tcl} .iccf.nb.yourturn.glist.tree ttk::treeview
    {tcl tools lss.tcl} .lss.nb.waiting.glist.tree ttk::treeview
} {
    set tags {}
    foreach {- tag colour} [regexp -all -inline -- \
            {tag configure ([A-Za-z]+) -foreground ([A-Za-z0-9#]+)} [sourceText $rel]] {
        dict set tags $tag $colour
    }
    check "[lindex $rel end] has its coloured tags" [expr {[dict size $tags] >= 2}] $tags
    set path ""
    foreach part [lrange [split $w .] 1 end-1] {
        append path .$part
        if {![winfo exists $path]} { frame $path }
    }
    $class $w
    lappend lists $w $tags
}
proc paintLists {} {
    foreach {w tags} $::lists {
        dict for {tag colour} $tags { $w tag configure $tag -foreground $colour }
    }
}
proc listColour {w tag} {
    if {[winfo class $w] eq "Treeview"} { return [$w tag configure $tag -foreground] }
    return [$w tag cget $tag -foreground]
}
# `want` is "readable" or "scid"
proc checkLists {label want} {
    set bad {}
    foreach {w tags} $::lists {
        set page [ttk::style lookup Treeview -background]
        dict for {tag colour} $tags {
            set shown [listColour $w $tag]
            if {$want eq "readable"} {
                set hex [format #%02x%02x%02x {*}[lmap v [winfo rgb . $shown] {expr {$v >> 8}}]]
                if {[ratio $hex $page] < 4.5} { lappend bad $w $tag $shown }
            } elseif {[winfo rgb . $shown] ne [winfo rgb . $colour]} {
                lappend bad $w $tag $shown
            }
        }
    }
    check $label [expr {$bad eq {}}] $bad
}
paintLists
foreach t {modern-dark modern-light} {
    ttk::style theme use $t
    foreach {w -} $lists {
        if {[winfo class $w] eq "Text"} { $w configure -background [ttk::style lookup Treeview -background] }
    }
    .mergeDialog.f.text tag configure sel -foreground #ffffff
    ::modernLook::fixedColours
    checkLists "$t: every tag reads at 4.5:1 or better" readable
    checkEq "$t: the selected text keeps its white" [.mergeDialog.f.text tag cget sel -foreground] #ffffff
    ::modernLook::fixedColours
    checkLists "$t: and again when nothing changed" readable
    paintLists
    ::modernLook::fixedColours
    checkLists "$t: and after a refresh that sets Scid's colours again" readable
}
checkEq "modern-light: a blue that reads on white is left as it is" \
    [.mergeDialog.f.text tag cget blue -foreground] Blue
ttk::style theme use modern-dark
update
ttk::style theme use $startTheme
update
checkLists "another theme: Scid's colours are back" scid
proc ::updateMergeGame {w n} { $w.f.text tag configure blue -foreground Blue }
ttk::style theme use modern-dark
.mergeDialog.f.text configure -background [ttk::style lookup Treeview -background]
::modernLook::wrap ::updateMergeGame ::modernLook::fixedColours
::updateMergeGame .mergeDialog 10
check "modern-dark: another move limit in Merge Game keeps the readable blue" \
    [expr {[.mergeDialog.f.text tag cget blue -foreground] ne "Blue"}]
ttk::style theme use $startTheme
foreach w {.mergeDialog .finder .tourney .plist .statsWin .iccf .lss} { destroy $w }
foreach {rel cmd} {
    {tcl end.tcl} updateMergeGame
    {tcl file finder.tcl} ::file::finder::Refresh
    {tcl windows tourney.tcl} ::tourney::refresh
    {tcl windows pfinder.tcl} ::plist::refresh
    {tcl windows stats.tcl} ::windows::stats::refresh_wnd
    {tcl tools iccf.tcl} ::iccf::createWindow
    {tcl tools lss.tcl} ::lss::createWindow
} {
    check "[lindex $rel end] fills its list in $cmd" [regexp -- "proc $cmd " [sourceText $rel]]
}

puts "\nthe wrapper keeps Scid's proc in its namespace and passes the arguments on"
namespace eval ::fakeNs { proc cmd {a b} { return "[namespace current] $a $b" } }
proc ::fakeHook {args} { set ::hookArgs $args }
::modernLook::wrap ::fakeNs::cmd ::fakeHook
checkEq "the original still runs in its own namespace" [::fakeNs::cmd 1 2] "::fakeNs 1 2"
checkEq "the hook gets the same arguments" $::hookArgs {1 2}
::modernLook::wrap ::fakeNs::cmd ::fakeHook
checkEq "a second wrap does nothing" [info commands ::fakeNs::cmd__modernLook__modernLook] ""
namespace delete ::fakeNs

puts "\ndark-only colours on a field: tree, htext, 4.5:1"
array set c $::modernLook::palette(modern-dark)
foreach k [lsort [array names c {[ht]?_*}]] {
    set r [ratio $c($k) $c(field)]
    check [format "modern-dark: %s on a field %.2f:1 (min 4.5)" $k $r] [expr {$r >= 4.5}]
}
array unset c
foreach k {ht_blue ht_darkblue ht_green ht_cyan ht_maroon ht_red tr_bluefg tr_greenfg tr_redfg} {
    check "both palettes have $k" [expr {[dict exists $::modernLook::palette(modern-light) $k]
        && [dict exists $::modernLook::palette(modern-dark) $k]}]
}

puts "\ntree and htext follow the theme"
namespace eval ::htext { variable headingColor #990000 }
ttk::style theme use modern-dark
frame .treeWin1; frame .treeWin1.f; text .treeWin1.f.tl
.treeWin1.f.tl tag configure bluefg -foreground DodgerBlue3
text .ht
::modernLook::decorateTree
::modernLook::htextColours .ht
array set c $::modernLook::palette(modern-dark)
checkEq "modern-dark: the tree's blue line" [.treeWin1.f.tl tag cget bluefg -foreground] $c(tr_bluefg)
checkEq "modern-dark: the tree's green moves" [.treeWin1.f.tl tag cget greenfg -foreground] $c(tr_greenfg)
checkEq "tree rows have a pixel of air" [.treeWin1.f.tl cget -spacing1] 1
checkEq "modern-dark: htext blue" [.ht tag cget blue -foreground] $c(ht_blue)
checkEq "modern-dark: htext headings are the readable red" [.ht tag cget h2 -foreground] $c(ht_maroon)
checkEq "modern-dark: htext menu names" [.ht tag cget menu -foreground] $c(ht_cyan)
array unset c
ttk::style theme use $startTheme
::modernLook::decorateTree
::modernLook::htextColours .ht
checkEq "another theme: Scid's tree blue" [.treeWin1.f.tl tag cget bluefg -foreground] #1874cd
checkEq "and no extra spacing" [.treeWin1.f.tl cget -spacing1] 0
checkEq "and Scid's htext heading colour" [.ht tag cget h2 -foreground] #990000
checkEq "and Scid's htext blue" [.ht tag cget blue -foreground] #3a5fcd
destroy .treeWin1 .ht

puts "\ncomment spans and the selection, on Scid's own comment and htext code"
source [file join $root tcl tools comment_colors.tcl]
source [file join $root tcl htext.tcl]
source [file join $root tcl windows comment.tcl]
# the plugin was sourced before these procs existed
::modernLook::wrap ::htext::spanTagFor ::modernLook::htextSpan
::modernLook::wrap ::windows::commenteditor::colorTagFor_ ::modernLook::infoBarSpan
::modernLook::wrap ::windows::commenteditor::ensureTag_ ::modernLook::editorSpan
foreach {key stored} $::modernLook::scidSpans var {reviewColor coachColor} {
    checkEq "the plugin knows Scid's $var" $stored [string tolower [set ::commentcolors::$var]]
}
set markup "mine [::commentcolors::wrapReview review] [::commentcolors::wrapCoach coach] <span style=\"color:#0000ff\">custom</span> <span style=\"color:#ffff00\">pale</span>"
text .ed; text .bar; text .ht; text .plain
pack .ed .bar .ht .plain
.plain insert end "tagged" own
.plain tag configure own -foreground #008000
set tkGrey [.ed cget -inactiveselectbackground]
proc ::fillSpans {} {
    ::windows::commenteditor::renderComment_ .ed $::markup
    .bar delete 1.0 end
    ::windows::commenteditor::insertMarkup_ .bar $::markup #ffe07a
    .ht delete 1.0 end
    foreach {word color} {review #008000 coach #3B82F6 custom #0000ff pale #ffff00} {
        .ht insert end "$word " [::htext::spanTagFor .ht "span style=\"color:$color;\""]
    }
}
# the foreground a character is drawn with: the topmost tag that has one
proc ::seen {w word} {
    set at [$w search $word 1.0]
    set fg [$w cget -foreground]
    foreach tag [$w tag names $at] {
        if {[$w tag cget $tag -foreground] ne ""} { set fg [$w tag cget $tag -foreground] }
    }
    return [string tolower $fg]
}
proc ::seenAll {w} { return [list [seen $w review] [seen $w coach] [seen $w custom] [seen $w pale]] }
set scidLook [list #008000 #3b82f6 #0000ff #ffff00]
# the hue of a colour, 0-360
proc ::hue {hex} {
    scan $hex "#%2x%2x%2x" r g b
    set hi [expr {max($r, $g, $b)}]; set d [expr {double($hi - min($r, $g, $b))}]
    if {$d == 0} { return -1 }
    if {$hi == $r} { return [expr {fmod(60 * ($g - $b) / $d + 360, 360)}] }
    if {$hi == $g} { return [expr {60 * ($b - $r) / $d + 120}] }
    return [expr {60 * ($r - $g) / $d + 240}]
}
# what a widget shows under a modern theme: Scid's spans in the theme's colours,
# the user's readable on this widget and still of the same hue
proc ::checkShown {t w} {
    set p $::modernLook::palette($t)
    checkEq "$t, $w: the review's and the coach's colours are the theme's" \
        [lrange [seenAll $w] 0 1] [list [dict get $p spanReview] [dict get $p spanCoach]]
    foreach word {custom pale} picked {#0000ff #ffff00} {
        set got [seen $w $word]
        set r [ratio $got [$w cget -background]]
        check [format "%s, %s: %s picked by hand is shown as %s, %.2f:1" $t $w $picked $got $r] \
            [expr {$r >= 4.5 && abs([hue $got] - [hue $picked]) < 2}]
        if {[ratio $picked [$w cget -background]] >= 4.5} {
            checkEq "$t, $w: $picked could be read and is as picked" $got $picked
        }
    }
}
proc ::paper {t} {
    foreach w {.ed .bar .ht} k {field bg field} {
        $w configure -background [expr {$t in $::modernLook::themes ? [dict get $::modernLook::palette($t) $k] : "#ffffff"}]
    }
}
ttk::style theme use modern-dark
paper modern-dark
fillSpans
set stored [::windows::commenteditor::serializeComment_ .ed]
foreach w {.ed .bar .ht} { checkShown modern-dark $w }
checkEq "the comment is saved with the colours it had" \
    [string tolower [regexp -all -inline {#[0-9A-Fa-f]{6}} $stored]] [list {*}$scidLook]
foreach {picked bg} {#000000 #253144 #ffffff #ffffff #a52a2a #253144 black #2c384b} {
    set got [::modernLook::readable $picked $bg]
    check "$picked on $bg is shown as $got, [format %.2f [ratio $got $bg]]:1" [expr {[ratio $got $bg] >= 4.5}]
}
foreach t {modern-dark modern-light} {
    ttk::style theme use $t
    ::modernLook::onThemeChanged
    # as on a widget made after the theme change
    foreach w {.ed .bar .ht .plain} { $w tag lower sel }
    foreach w {.ed .bar .ht .plain} {
        $w configure -selectforeground #ffffff
        $w tag add sel 1.0 end-1c
        update
        checkEq "$t, $w: selected text takes the selection's colour" \
            [seen $w [expr {$w eq ".plain" ? "tagged" : "review"}]] #ffffff
        checkEq "$t, $w: the selection is the same without the focus" \
            [$w cget -inactiveselectbackground] [dict get $::modernLook::palette($t) accent]
    }
}
ttk::style theme use modern-dark
::modernLook::onThemeChanged
.ed tag add sel 1.0 end-1c
update
.ed tag add [::windows::commenteditor::ensureTag_ .ed {0 0 0 #123456 "" ""}] 1.0 end-1c
checkEq "text coloured while selected stays under the selection" [seen .ed review] #ffffff
fillSpans
foreach t [list modern-light modern-dark $startTheme] {
    ttk::style theme use $t
    ::modernLook::onThemeChanged
    # Tk tells the widgets after ".": the new background comes later
    paper $t
    update
    foreach w {.ed .bar .ht} {
        if {$t in $::modernLook::themes} { checkShown $t $w } else {
            checkEq "$t, $w: the stored colours are back" [seenAll $w] $scidLook
        }
    }
    checkEq "$t: and the comment is unchanged" [::windows::commenteditor::serializeComment_ .ed] $stored
}
foreach w {.ed .bar .ht .plain} {
    $w tag add sel 1.0 end-1c
    update
    checkEq "another theme, $w: Tk's tag order and grey are back" \
        [list [lindex [$w tag names] 0] [$w cget -inactiveselectbackground]] [list sel $tkGrey]
}
destroy .ed .bar .ht .plain
# an RTF page is white, whatever the theme
namespace eval ::rtf { proc commentDefaultColor_ {} { return $::pgnColor(Comment) } }
::modernLook::rtfComments
foreach {color want} [list [dict get $::modernLook::palette(modern-dark) comment] #008b00 #123456 #123456] {
    set ::pgnColor(Comment) $color
    checkEq "RTF export: the default comment colour $color is written as $want" [::rtf::commentDefaultColor_] $want
}

puts "\nthe board's bookmark and game keys: above the board, at its edges"
set ::windowsOS 1
set ::resized 0
proc ::resizeMainBoard {} { incr ::resized }
proc ::redrawToolbar {args} {
    grid .main.tb -row 0 -column 0
    pack .main.tb.bkm .main.tb.gprev .main.tb.gnext -side left
}
foreach i {tb_bkm tb_gprev tb_gnext} { image create photo ::icon::$i -width 16 -height 16 }
foreach i {tb_nav_bkm tb_nav_gprev tb_nav_gnext} { image create photo ::icon::$i -width 24 -height 24 }
frame .main; frame .main.board; canvas .main.board.bd
grid .main.board.bd -row 6 -column 3 -rowspan 8 -columnspan 8
frame .main.tb
foreach b {bkm gprev gnext} { ttk::button .main.tb.$b }
::redrawToolbar
::modernLook::wrap ::redrawToolbar ::modernLook::navToolbar
ttk::style theme use modern-dark
::modernLook::decorateNav
set l .main.board.mlBkm
set r .main.board.mlGame
array set gi [grid info $l]
checkEq "bookmarks: above the board, at its left edge" \
    [list $gi(-row) $gi(-column) $gi(-columnspan) $gi(-sticky)] {2 3 8 w}
array set gi [grid info $r]
checkEq "previous/next game: above the board, at its right edge" \
    [list $gi(-row) $gi(-column) $gi(-columnspan) $gi(-sticky)] {2 3 8 e}
array unset gi
checkEq "the keys carry the tb_nav_* icons" [list [$l cget -image] [$r.gprev cget -image] \
    [$r.gnext cget -image]] {::icon::tb_nav_bkm ::icon::tb_nav_gprev ::icon::tb_nav_gnext}
image delete ::icon::tb_nav_bkm
checkEq "or Scid's toolbar icon where one is missing" [::modernLook::navImage bkm] ::icon::tb_bkm
foreach i {bkm gprev gnext} {
    foreach d {icons_light icons_dark} {
        set f [file join $root img $d tb_nav_$i.png]
        set ok [expr {[file exists $f] && ![catch {image create photo -file $f} im]}]
        check "img/$d/tb_nav_$i.png is 24x24, from img/icons_src/tb_nav_$i.svg" \
            [expr {$ok && [image width $im] == 24 && [image height $im] == 24
                && [file exists [file join $root img icons_src tb_nav_$i.svg]]}]
        if {$ok} { image delete $im }
    }
}
checkEq "previous and next side by side, previous first" \
    [list [pack slaves $r] [dict get [pack info $r.gprev] -side]] \
    [list [list $r.gprev $r.gnext] left]
checkEq "no side columns take width from the board" [list [grid columnconfigure .main.board 0 -minsize] \
    [grid columnconfigure .main.board 13 -minsize]] {0 0}
checkEq "the strip above the board loses the three buttons" [pack slaves .main.tb] ""
checkEq "and, empty, goes away" [winfo manager .main.tb] ""
::redrawToolbar
checkEq "a toolbar redraw does not bring them back" [pack slaves .main.tb] ""
update
check "the board is resized for the new layout" [expr {$::resized > 0}]
ttk::style theme use $startTheme
::modernLook::decorateNav
checkEq "another theme: no keys above the board" [list [winfo manager $l] [winfo manager $r]] {{} {}}
checkEq "and the strip has its buttons back" [llength [pack slaves .main.tb]] 3
destroy .main
rename ::redrawToolbar {}
rename ::redrawToolbar__modernLook {}
rename ::resizeMainBoard {}
namespace delete ::pgn
unset ::pgnColor

puts "\nthe material difference blends with the player bar"
# Tk sends <<ThemeChanged>> to ttk widgets only: Scid's material canvases keep
# the colours of the theme they were made under
namespace eval ::board {}
set ::board::_size(.mb) 40
set ::matRedrawn 0
proc ::board::material {w} { incr ::matRedrawn }
frame .mb
foreach s {W B} {
    ttk::frame .mb.player$s -style fieldbg.TLabel
    canvas .mb.player$s.materialDiff -height 20 -width 0 -background #F4E1C6
}
set c .mb.playerW.materialDiff
set hl0 [$c cget -highlightthickness]
ttk::style theme use modern-dark
::modernLook::decorateMaterial
checkEq "modern-dark: the canvas takes the bar's colour" \
    [$c cget -background] [ttk::style lookup fieldbg.TLabel -background]
checkEq "and has no highlight ring" [.mb.playerB.materialDiff cget -highlightthickness] 0
check "the pieces are redrawn in the theme's colour" [expr {$::matRedrawn == 1}]
ttk::style theme use modern-light
::modernLook::decorateMaterial
checkEq "modern-light: the bar's colour too" \
    [$c cget -background] [ttk::style lookup fieldbg.TLabel -background]
ttk::style theme use $startTheme
::modernLook::decorateMaterial
checkEq "another theme: Scid's colour and ring come back" \
    [list [$c cget -background] [$c cget -highlightthickness]] [list #F4E1C6 $hl0]
set ::matRedrawn 0
::modernLook::decorateMaterial
checkEq "and nothing is redrawn again" $::matRedrawn 0
destroy .mb
namespace delete ::board
unset ::matRedrawn

puts "\ntranslucent arrows: Scid's arrow, drawn into an image"
# the pixels of a PNG: {w h rows}, 4 bytes a pixel after each row's filter byte
proc pngPixels {png} {
    binary scan $png @16II w h
    set at 8
    set idat ""
    while {$at < [string length $png]} {
        binary scan $png @${at}Ia4 len type
        if {$type eq "IDAT"} { append idat [string range $png [expr {$at + 8}] [expr {$at + 7 + $len}]] }
        incr at [expr {12 + $len}]
    }
    return [list $w $h [zlib decompress $idat]]
}
proc alphaAt {pix ox oy x y} {
    lassign $pix w h raw
    set x [expr {$x - $ox}]
    set y [expr {$y - $oy}]
    if {$x < 0 || $y < 0 || $x >= $w || $y >= $h} { return 0 }
    binary scan [string range $raw [expr {$y * (1 + 4 * $w) + 1 + 4 * $x + 3}] end] cu a
    return $a
}
# a lichess arrow from 10,20 to 100,20, body 4 wide: head 16 wide, 12 long
set pts [::modernLook::arrowShape 10 20 100 20 4]
checkEq "it starts at the tip, then the barb, the neck" \
    [lmap v [lrange $pts 0 5] { format %.1f $v }] {100.0 20.0 88.0 12.0 88.0 18.0}
checkEq "and ends at the other neck, the other barb" \
    [lmap v [lrange $pts end-3 end] { format %.1f $v }] {88.0 22.0 88.0 28.0}
lassign [::modernLook::polygonPng [list $pts] {255 0 0} 0.6] png ox oy
set pix [pngPixels $png]
checkEq "the colour Scid asked for at opacity 0.6 on the body" [alphaAt $pix $ox $oy 50 20] 153
checkEq "the body is 4 wide" [list [alphaAt $pix $ox $oy 50 21] [alphaAt $pix $ox $oy 50 23]] {153 0}
checkEq "the head is 16 wide, a triangle with no neck" \
    [list [alphaAt $pix $ox $oy 89 25] [alphaAt $pix $ox $oy 89 29] [alphaAt $pix $ox $oy 86 24]] {153 0 0}
checkEq "and ends at the tip" [list [alphaAt $pix $ox $oy 95 20] [alphaAt $pix $ox $oy 101 20]] {153 0}
lassign [::modernLook::polygonPng [list [::modernLook::arrowShape 50 50 200 50 20]] {255 0 0} 0.6] png ox oy
set pix [pngPixels $png]
checkEq "the tail is round: past the start on the axis, not at the corners" \
    [list [alphaAt $pix $ox $oy 41 50] [alphaAt $pix $ox $oy 40 40] [alphaAt $pix $ox $oy 40 59]] {153 0 0}
set pts [::modernLook::arrowShape 0 0 10 0 4]
checkEq "a short arrow keeps its head: the barbs at the start, not behind it" \
    [lmap v [lrange $pts 2 3] { format %.1f $v }] {0.0 -8.0}
lassign [::modernLook::polygonPng [list {0 0 10 0 10 10 0 10} {3 3 7 3 7 7 3 7}] {0 0 0} 1.0] png ox oy
set pix [pngPixels $png]
checkEq "polygons fill even-odd: one inside another is a hole" \
    [list [alphaAt $pix $ox $oy 1 5] [alphaAt $pix $ox $oy 5 5]] {255 0}

namespace eval ::board::mark {
    # what Scid's DrawArrowEx does, on squares 40 px wide
    proc DrawArrowEx {w from to color thickness arrowshape tag} {
        $w.bd delete $tag
        set x0 [expr {($from % 8) * 40 + 20}]; set y0 [expr {(7 - $from / 8) * 40 + 20}]
        set x1 [expr {($to % 8) * 40 + 20}]; set y1 [expr {(7 - $to / 8) * 40 + 20}]
        set t [expr {40 * $thickness}]
        $w.bd create line $x0 $y0 $x1 $y1 -fill $color -arrow last -width $t \
            -arrowshape [lmap e $arrowshape { expr {$e * $t} }] -tag [list mark arrows $tag]
    }
}
::modernLook::wrapArrows
frame .ab; canvas .ab.bd -width 320 -height 320 -highlightthickness 0; pack .ab.bd; pack .ab
# square e3 (20): what the board binds a click to
.ab.bd create rectangle 160 200 200 240 -fill #f0d9b5 -tags {sq20 p20}
set ::clicked 0
.ab.bd bind p20 <ButtonPress-1> { incr ::clicked }
ttk::style theme use modern-light
::board::mark::DrawArrowEx .ab 8 31 green 0.1 {3.3 3.3 1.0} mark8:31
set it [.ab.bd find withtag mark8:31]
checkEq "under a modern theme the arrow is an image" [.ab.bd type $it] image
checkEq "tagged like Scid's, so marks, hiding and raising still find it" \
    [lsort [.ab.bd gettags $it]] [lsort {mark arrows mark8:31}]
lassign [.ab.bd bbox $it] bx0 by0 bx1 by1
check "e3 is inside the arrow's rectangle, off its line" \
    [expr {$bx0 < 165 && $by0 < 205 && $bx1 > 195 && $by1 > 235}]
update
event generate .ab.bd <Motion> -x 165 -y 235
event generate .ab.bd <ButtonPress-1> -x 165 -y 235
event generate .ab.bd <ButtonRelease-1> -x 165 -y 235
update
checkEq "a click there still reaches the square (the next Alt+drag arrow)" $::clicked 1
::board::mark::DrawArrowEx .ab 8 31 green 0.1 {3.3 3.3 1.0} mark8:31
checkEq "drawn again it replaces itself" [llength [.ab.bd find withtag mark8:31]] 1

puts "  the move arrows: one blue, the next move widest, variations by PGN order"
# the opacity an arrow is drawn with, as the plugin hands it to polygonPng
proc arrowLook {from to} {
    set ::modernLook::arrowCache {}
    set ::drawnAlpha {}
    ::board::mark::DrawArrowEx .ab $from $to [set ::arrowCol($from)] 0.1 {3.3 3.3 1.0} mark$from:$to
    set img [.ab.bd itemcget mark$from:$to -image]
    return [list [image width $img] $::drawnAlpha]
}
trace add execution ::modernLook::polygonPng enter {apply {{cmd op} {
    set ::drawnAlpha [lindex $cmd 3]
    set ::drawnRgb [lindex $cmd 2]
}}}
# as ::move::showVarArrows leaves them: next move a2-a4, then b2-b4, c2-c4, d2-d4
set ::board::_mark(.ab) {}
set looks {}
set rgbs {}
foreach {f t col} {8 24 #0000ff 9 25 #00aaff 10 26 #00aaff 11 27 #00aaff} {
    # ::board::mark::add draws the arrow, then lists it
    set ::arrowCol($f) $col
    lappend looks [arrowLook $f $t]
    lappend rgbs $::drawnRgb
    lappend ::board::_mark(.ab) [list arrow $f $t $col]
}
set ws [lmap l $looks { lindex $l 0 }]
set as [lmap l $looks { lindex $l 1 }]
check "each variation is thinner than the one before, down to a floor" \
    [expr {[lindex $ws 0] > [lindex $ws 1] && [lindex $ws 1] > [lindex $ws 2]
        && [lindex $ws 2] == [lindex $ws 3]}] $ws
checkEq "opacity 0.8, 0.65, 0.5, then the 0.4 floor" \
    [lmap a $as { format %.2f $a }] {0.80 0.65 0.50 0.40}
proc accentRgb {th} {
    lmap v [winfo rgb .ab.bd [dict get $::modernLook::palette($th) accent]] { expr {$v >> 8} }
}
checkEq "all in the theme's accent" [lsort -unique $rgbs] [list [accentRgb modern-light]]
ttk::style theme use modern-dark
set ::modernLook::arrowCache {}
::board::mark::DrawArrowEx .ab 9 25 #00aaff 0.1 {3.3 3.3 1.0} mark9:25
checkEq "under modern-dark, the dark accent" $::drawnRgb [accentRgb modern-dark]
ttk::style theme use modern-light
# a redraw (resize, flip) goes through the same list, in the same order
::board::mark::DrawArrowEx .ab 10 26 #00aaff 0.1 {3.3 3.3 1.0} mark10:26
checkEq "redrawn, a variation keeps its rank" [arrowLook 10 26] [lindex $looks 2]
set ::modernLook::arrowCache {}
::board::mark::DrawArrowEx .ab 8 24 #0000ff 0.1 {3.3 3.3 1.0} bestmove1
checkEq "an arrow in the same blue not tagged as a mark (engine) keeps Scid's blue and 0.6" \
    [list $::drawnRgb $::drawnAlpha] {{0 0 255} 0.6}
set ::arrowCol(12) blue
checkEq "a mark of the user's keeps Scid's colour and 0.6" \
    [list [arrowLook 12 28] $::drawnRgb] [list [list [lindex $ws 0] 0.6] {0 0 255}]
.ab.bd delete arrows
trace remove execution ::modernLook::polygonPng enter [lindex [trace info execution ::modernLook::polygonPng] 0 1]
unset ::board::_mark(.ab) ::arrowCol
ttk::style theme use $startTheme
::board::mark::DrawArrowEx .ab 8 31 green 0.1 {3.3 3.3 1.0} mark8:31
checkEq "another theme: Scid's own line" [.ab.bd type [.ab.bd find withtag mark8:31]] line
destroy .ab
namespace delete ::board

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
set bookSrc [fileText {tcl windows book.tcl}]
foreach {label pattern} {
    "the book window is made by ::book::open" {proc open \{\} \{}
    "its move colours are the obrRed/obrGreen/obrBlue/obrHeader tags" {tag configure obrBlue -foreground blue3}
    "its side panel is the ttk::frame $w.main" {ttk::frame \$w\.main}
    "PGN colours are Scid's defaults in options.tcl" {set pgnColor\(Comment\) \{#008b00\}}
} {
    check $label [regexp -- $pattern [expr {[string match PGN* $label] ? [fileText {tcl options.tcl}] : $bookSrc}]]
}
set engSrc [fileText {tcl windows engine.tcl}]
foreach {label pattern} {
    "the engine window is made by ::enginewin::Open" {proc ::enginewin::Open \{ \{id ""\}}
    "as .engineWinN, or .pvN.engineWinN in a PGN viewer" {set w \.pv\$pgnviewer\.engineWin\$id}
    "its best line is the 'blue' tag of $w.display.pv_lines" {\$pv_lines tag configure blue -foreground DodgerBlue3}
    "made in $w.display" {createDisplayFrame \$id \$w\.display}
    "its stored scores are the 'score' tag of a classic text" {\$frame\.text tag configure score -font font_Bold -foreground "blue"}
    "made in $w.stored_eval" {createStoredEvalFrame \$id \$w\.stored_eval}
} {
    check $label [regexp -- $pattern $engSrc]
}
set treeSrc [fileText {tcl windows tree.tcl}]
set htSrc [fileText {tcl htext.tcl}]
set mainSrc [fileText {tcl main.tcl}]
set boardSrc [fileText {tcl board.tcl}]
foreach {label text pattern} [list \
    "the tree window is made by ::tree::make" $treeSrc {proc ::tree::make \{ \{ baseNumber -1 \} \{locked 0\} \}} \
    "as .treeWinN with its lines in the text \$w.f.tl" $treeSrc {set w \.treeWin\$baseNumber} \
    "coloured by the bluefg/greenfg/redfg tags" $treeSrc {\$w\.f\.tl tag configure greenfg -foreground SeaGreen} \
    "htext recolours on a theme change in ::htext::configureColors" $htSrc {proc ::htext::configureColors \{w\}} \
    "which knows its widgets as ::htext::updates" $htSrc {set ::htext::updates\(\$w\)} \
    "htext indents a level of variations with the tag ipN" $htSrc {tag configure "ip\$i" -lmargin1 \$lmargin -lmargin2 \$lmargin} \
    "htext headings take ::htext::headingColor" $htSrc {tag configure h2 -font font_H2 -foreground \$::htext::headingColor} \
    "the strip's buttons are .main.tb.bkm/gprev/gnext" $mainSrc {ttk::button \.main\.tb\.gprev -image tb_gprev} \
    "its bookmark menu is .main.tb.bkm.menu" $mainSrc {menu \.main\.tb\.bkm\.menu} \
    "redrawToolbar packs them again" $mainSrc {pack \.main\.tb\.bkm \.main\.tb\.gprev \.main\.tb\.gnext} \
    "the game keys run ::game::LoadNextPrev" $mainSrc {::game::LoadNextPrev previous} \
    "the board is resized by resizeMainBoard" $mainSrc {proc resizeMainBoard \{\}} \
    "the board canvas starts at row 6, column 3 of the board's grid" $boardSrc {grid \$w\.bd -row \[expr \$startrow \+1\] -column 3} \
    "the rank labels are column 2, the eval bar column 12" $boardSrc {grid \$w\.score -row 6 -column 12} \
    "every arrow goes through ::board::mark::DrawArrowEx" $boardSrc {proc ::board::mark::DrawArrowEx \{w from to color thickness arrowshape tag\}} \
    "tagged mark, arrows and its own tag" $boardSrc {-tag \[list mark arrows \$tag\]} \
    "GetBox gives a square's box, size and centre" $boardSrc {proc ::board::mark::GetBox \{pathName square} \
    "the material difference is the classic canvas \$w.playerW.materialDiff" $boardSrc {ttk_canvas \$w\.playerW\.materialDiff} \
    "redrawn by ::board::material, white pieces under a 'dark' theme" $boardSrc {if \{\[string first "dark" \[ttk::style theme use\]\] != -1\} \{ set col w \}} \
    "boards are the names of ::board::_size" $boardSrc {set ::board::_size\(\$w\)} \
    "the next move's arrow is a #0000ff mark" [fileText {tcl move.tcl}] {::board::mark::add "\.main\.board" "arrow" \$sq_start \$sq_end "#0000ff"} \
    "the variations' arrows are #00aaff marks, in sc_var list order" [fileText {tcl move.tcl}] {set varList \[sc_var list UCI\].*"#00aaff"} \
    "a mark arrow is drawn, then listed in ::board::_mark" $boardSrc {eval \$drawingScript \$board.*if \{\$new\} \{ lappend ::board::_mark} \
    "tagged mark<from>:<to>" $boardSrc {0\.1 \{3\.3 3\.3 1\.0\} "mark\$\{from\}:\$\{to\}"} \
    "RTF asks one proc for the default comment colour" [fileText {tcl file rtf.tcl}] {proc commentDefaultColor_ \{\}} \
    "the per-theme icons are ::icon::<name>" [fileText {tcl start.tcl}] {image create photo ::icon::\$iname} \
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
