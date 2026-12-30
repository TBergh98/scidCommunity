#!/usr/bin/env wish
# Copyright (C) 2026 Tommaso Bergamasco
# SPDX-License-Identifier: GPL-2.0-or-later
#
# game_list_select_range.tcl -- Shift+click in a game list selects every game
# from the last one clicked, also over several pages; Ctrl+Shift+click adds them.
#
#   xvfb-run -a ./scidCommunity tests/tcl/game_list_select_range.tcl

set fails 0
set checks 0
proc check {label got want} {
    incr ::checks
    if {$got eq $want} {
        puts "  ok   $label"
    } else {
        incr ::fails
        puts "  FAIL $label -- got {$got}, want {$want}"
    }
}

set root [file normalize [file join [file dirname [info script]] .. ..]]
cd $root
if {[catch {source -encoding utf-8 [file join $root tcl start.tcl]} err]} {
    puts "FAIL sourcing tcl/start.tcl -- $err"
    puts "\n0 checks, 1 failures"
    exit 1
}

proc settle {} {
    after 150 {set ::settled 1}
    vwait ::settled
    update
}
proc numbers {from to} {
    set res {}
    for {set i $from} {$i <= $to} {incr i} { lappend res $i }
    return $res
}

set total 200
set base [sc_base create MEMORY range]
close [file tempfile pgnFile]
set f [open $pgnFile w]
foreach i [numbers 1 $total] {
    # The names sort in the opposite order of the numbers.
    puts $f "\[White \"P[format %03d [expr {$total - $i}]]\"\]\n\[Result \"*\"\]\n\n1. e4 *\n"
}
close $f
sc_base import $base $pgnFile
file delete $pgnFile
::windows::gamelist::Open $base
settle
foreach w $::windows::gamelist::wins { if {$::gamelistBase($w) == $base} { set list $w.games.glist } }
::win::makeVisible $list
settle

# Click the row of game <num>, after scrolling the list to it if needed.
# state: 1 Shift, 4 Control. The times keep two clicks from being a double click.
set clock 0
proc click {num {state 0}} {
    set item [lsearch -inline [$::list children {}] ${num}_*]
    if {$item eq "" || [$::list bbox $item] eq ""} {
        glist.findcurrentgame_ $::list $num
        update
        set item [lsearch -inline [$::list children {}] ${num}_*]
    }
    lassign [$::list bbox $item] x y w h
    incr x 5
    incr y [expr {$h / 2}]
    set mod [expr {$state & 4 ? "Control-" : ""}][expr {$state & 1 ? "Shift-" : ""}]
    event generate $::list <${mod}ButtonPress-1> -x $x -y $y -time [incr ::clock 5000]
    event generate $::list <${mod}ButtonRelease-1> -x $x -y $y -time $::clock
    update
}
proc nums {items} { return [lmap s $items { lindex [split $s _] 0 }] }
proc selected {} { return [nums $::glistMultiSel($::list)] }
# The selected rows of the page are the selected games that it shows.
proc shown {} {
    set want [lmap n [nums [$::list children {}]] { if {$n ni [selected]} continue; set n }]
    return [expr {[nums [$::list selection]] eq $want}]
}

puts "\nShift+click"
click 1
click 5 1
check "on the same page" [list [selected] [shown]] [list [numbers 1 5] 1]
click 1
click 100 1
check "the first game is on another page" [list [selected] [shown]] [list [numbers 1 100] 1]
click 90 1
check "again: from the same first game" [selected] [numbers 1 90]
click 150
click 20 1
check "backwards" [list [selected] [shown]] [list [numbers 20 150] 1]
set ::glistMultiSel($list) {}
click 30 1
check "nothing selected before: only that game" [selected] 30

puts "\nCtrl+Shift+click"
click 3
click 50 4
click 120 5
check "adds the range to the selection" [list [selected] [shown]] [list [list 3 {*}[numbers 50 120]] 1]
click 60 4
check "Ctrl+click still takes one away" [expr {60 in [selected]}] 0

puts "\nthe start of the range"
click 10
focus -force $list
event generate $list <KeyPress-Down>
update
click 100 1
check "follows the keyboard" [selected] [numbers 11 100]

puts "\nsorted and filtered lists"
click 5
set ::glistSortStr($list) w+
glist.update_ $list $base
update
click 200
click 101 1
check "the range is in the order of the list" [selected] [lreverse [numbers 101 200]]
set ::glistSortStr($list) N+
glist.update_ $list $base
sc_filter remove $base dbfilter 50
::notify::filter $base dbfilter
settle
click 1
click 100 1
check "games out of the filter are left out" [selected] [list {*}[numbers 1 49] {*}[numbers 51 100]]

puts "\nDelete on a range"
click 1
click 100 1
set told 0
trace add execution ::notify::DatabaseModified enter {apply {{args} { incr ::told }}}
focus -force $list
event generate $list <KeyPress-Delete>
settle
set deleted {}
foreach i [numbers 1 $total] { if {[sc_base gameflag $base $i get del]} { lappend deleted $i } }
check "marks its games, and tells the windows once" [list $deleted $told] \
    [list [list {*}[numbers 1 49] {*}[numbers 51 100]] 1]

puts "\na list that selects one game"
$list configure -selectmode browse
click 1
click 5 1
check "Shift+click selects one game there" [selected] 5
$list configure -selectmode extended

sc_base close $base
puts "\n$checks checks, $fails failures"
exit [expr {$fails ? 1 : 0}]
