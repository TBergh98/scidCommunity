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
foreach {name size} {font_Regular 10 font_Bold 10 font_Small 8 font_Fixed 9} {
    font create $name -family $sysUI -size $size
}
font configure font_Fixed -family $sysFixed
font configure font_Bold -weight bold

# the dock tab menu reaches tk_popup; record what it is given
set ::popped {}
rename tk_popup ::tk_popup_real
proc tk_popup {menu args} { lappend ::popped [list $menu {*}$args] }

set before [ttk::style theme names]
set startTheme [ttk::style theme use]
set beforeFonts {}
foreach f {font_Regular font_Bold font_Small font_Fixed} {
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
    [expr {[lmap f {font_Regular font_Bold font_Small font_Fixed} \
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
foreach f {font_Regular font_Bold font_Small font_Fixed} {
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
