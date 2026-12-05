#!/usr/bin/env wish
# Copyright (C) 2026 Tommaso Bergamasco
# SPDX-License-Identifier: GPL-2.0-or-later
#
# tree_book_buttons.tcl -- the Tree and Book buttons that close or stop the
# window stay visible when the window is small.
#
#   xvfb-run -a ./scidCommunity tests/tcl/tree_book_buttons.tcl
#
# Runs through the app binary: it sources tcl/start.tcl and opens the real
# Tree and Book windows. The Tk packer gives space in the order the widgets
# were packed, so in a window that is too small the widget packed last is the
# first to lose its space. The Tree bar packed Close and Stop last and the
# Book panel packed Close and Help after the comboboxes, so a small window cut
# exactly the buttons that must stay (whelanh/scidCommunity#606).
#
# Each window is shrunk with "wm geometry" (undocked) or by shrinking the main
# window (docked), under three themes. A button counts as visible when it is
# mapped and has the whole size it asks for.
#
#   Tree  Close, Stop and the depth spinbox must be visible.
#   Book  Close and Help must be visible.
#
# The widgets that are allowed to give way (the checkbuttons, the comboboxes)
# are not checked: this test pins the order of priority. It also pins that a
# window of normal size keeps the order of its controls, left to right in the
# Tree bar and top to bottom in the Book panel.

set fails 0
set checks 0
proc check {name cond {detail ""}} {
    global fails checks
    incr checks
    if {![uplevel 1 [list expr $cond]]} {
        incr fails
        if {$detail eq ""} { puts "FAIL $name" } else { puts "FAIL $name -- $detail" }
    } else { puts "ok   $name" }
}

set root [file normalize [file join [file dirname [info script]] .. ..]]
cd $root
if {[catch {source -encoding utf-8 [file join $root tcl start.tcl]} err]} {
    puts "FAIL sourcing tcl/start.tcl -- $err"
    puts "\n0 checks, 1 failures"
    exit 1
}
update idletasks

# Let the idle and "after 1" callbacks of the docking code run: undocking
# restores the stored geometry from "after idle after 1".
proc settle {} {
    set ::settled 0
    after 150 {set ::settled 1}
    vwait ::settled
    update
}

# The whole widget is on screen: mapped, and as large as it asks to be.
proc wholeVisible {w} {
    if {![winfo exists $w]} { return 0 }
    if {![winfo ismapped $w]} { return 0 }
    return [expr {[winfo width $w] >= [winfo reqwidth $w]
                  && [winfo height $w] >= [winfo reqheight $w]}]
}
proc describe {w} {
    if {![winfo exists $w]} { return "$w missing" }
    return "[winfo name $w] mapped=[winfo ismapped $w]\
        [winfo width $w]x[winfo height $w] of [winfo reqwidth $w]x[winfo reqheight $w]"
}
proc checkVisible {label widgets} {
    foreach w $widgets {
        check "$label: [winfo name $w] is visible" [wholeVisible $w] [describe $w]
    }
}

# The widgets called $names inside $parent.
proc under {parent names} {
    set paths {}
    foreach n $names { lappend paths $parent.$n }
    return $paths
}

# Dock or undock the window kept in $frame, and let the layout settle.
proc undock {frame} {
    ::win::toggleDocked $frame
    settle
}
proc dock {frame} {
    if {[lindex [::win::isDocked $frame] 0] eq ""} {
        ::win::toggleDocked $frame
        settle
    }
}

# The widgets are all mapped and follow each other along $axis (x or y).
proc checkOrder {label axis widgets} {
    set ok 1
    set seen {}
    set prev -1
    foreach w $widgets {
        if {![winfo exists $w] || ![winfo ismapped $w]} {
            set ok 0
            lappend seen "[winfo name $w] unmapped"
            continue
        }
        set at [expr {$axis eq "x" ? [winfo rootx $w] : [winfo rooty $w]}]
        if {$at <= $prev} { set ok 0 }
        set prev $at
        lappend seen "[winfo name $w] $at"
    }
    check "$label: the controls keep their order" $ok $seen
}

set base [sc_base current]
set treeWinPath .treeWin$base
set treeFrame .fdocktreeWin$base
set treeKeep {close stop depth}
set treeOrder {best graph bStartStop allgames training annotations depthlabel depth stop close}
set bookKeep {close help}
set bookOrder {combo1 combo2 combo3 countf alpha showother help close}
set themes {default clam sand}

foreach theme $themes {
    puts "\ntheme $theme"
    ttk::style theme use $theme
    update idletasks
    set bar $treeWinPath.buttons

    # ---- Tree, undocked ---------------------------------------------------
    ::tree::make $base
    settle
    undock $treeFrame
    wm geometry $treeFrame 1100x400
    settle
    checkOrder "$theme, Tree undocked 1100x400" x [under $bar $treeOrder]
    wm geometry $treeFrame 420x220
    settle
    checkVisible "$theme, Tree undocked 420x220" [under $bar $treeKeep]
    ::tree::closeTree $base
    settle

    # ---- Tree, docked in a small main window ------------------------------
    # The bar needs 694-743 px, a main window of 800x500 gives the pane less.
    ::tree::make $base
    settle
    dock $treeFrame
    wm geometry . 800x500
    settle
    checkVisible "$theme, Tree docked, main window 800x500" [under $bar $treeKeep]
    ::tree::closeTree $base
    settle

    # ---- Book, undocked ---------------------------------------------------
    ::book::open
    settle
    undock .fdockbookWin
    wm geometry .fdockbookWin 300x700
    settle
    checkOrder "$theme, Book undocked 300x700" y [under .bookWin.main $bookOrder]
    wm geometry .fdockbookWin 300x230
    settle
    checkVisible "$theme, Book undocked 300x230" [under .bookWin.main $bookKeep]
    ::win::closeWindow .fdockbookWin
    settle

    # ---- Book, docked in a small main window ------------------------------
    ::book::open
    settle
    dock .fdockbookWin
    wm geometry . 800x500
    settle
    checkVisible "$theme, Book docked, main window 800x500" [under .bookWin.main $bookKeep]
    ::win::closeWindow .fdockbookWin
    settle
}

puts "\n$checks checks, $fails failures"
exit [expr {$fails > 0}]
