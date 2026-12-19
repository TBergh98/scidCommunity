### opening_builder_core.tcl: Opening Builder - a repertoire skeleton from a position.
### Copyright (C) 2026 Tommaso Bergamasco
### SPDX-License-Identifier: GPL-2.0-or-later
###
### Pure Tcl: no Tk and no sc_* commands, so the same code runs in the
### application and in tests/tcl/opening_builder_core.tcl. Every fact about
### positions comes from a provider, a command prefix called as
###   {*}$provider <op> ?arg ...?
### The application's provider is ::obuilder::tree (opening_builder.tcl); the
### harness passes a synthetic one. Design and formulas: docs/opening-builder.md.
###
### Vocabulary
###   root      the position the skeleton starts from; p(root) = 1
###   mine      the side the repertoire is for (params color: w | b)
###   p         the share of games from the root that reach a node, counting
###             only the opponent's choices: my moves keep p, a reply multiplies
###             it by its share among the replies
###   path      the SAN moves from the root to a node; the provider's address
###   key       the first four FEN fields: positions that transpose share it
###
### Provider operations used here
###   moves <path> <set>   the moves played from the node, a list of dicts
###                        {san uci fen games w d l elo perf}; w d l are
###                        White wins, draws, Black wins. <set> is "all" (the
###                        reference games), "theory" (games where my side is
###                        strong, which picks my moves), "recent" (theory
###                        games of the last years) or "band <i>" (games
###                        whose opponent falls in the i-th Elo band)
###   progress <dict>      called before each expansion; returns 0 to cancel
###
### Nodes live in the array T of the namespace for the duration of one build
### (one build at a time); ::obuilder::build returns them as a dict.

namespace eval ::obuilder {
    variable T
    variable queue {}
    variable keys
    variable lines 0
    variable prov ""
    variable P

    # Measured on ChessBase surveys (docs/opening-builder.md, "Calibration"):
    # Club is the geometric mean of Easy and Tournament, Master a third of
    # Tournament. minGamesMine is the floor for my own candidate moves.
    variable PRESETS {
        beginner   {pCutoff 0.08  minGames 20 minGamesMine 20 maxPly 16 maxLines 8  theoryElo 2000}
        club       {pCutoff 0.03  minGames 10 minGamesMine 10 maxPly 22 maxLines 15 theoryElo 2200}
        tournament {pCutoff 0.012 minGames 5  minGamesMine 5  maxPly 30 maxLines 30 theoryElo 2300}
        master     {pCutoff 0.004 minGames 3  minGamesMine 3  maxPly 40 maxLines 60 theoryElo 2450}
    }
    variable DEFAULTS {
        color w level tournament style main
        maxReplies 8 myAlternatives 0 altFactor 0.3 trendYears 5
        statComments 0
    }
    # Names written into the Event tag, the way ChessBase spells its surveys.
    variable LEVEL_NAMES {beginner Beginner club Club tournament Tournament master Master}
    variable STYLE_NAMES {main {Main lines}}
}

# The parameters of a level, merged over the defaults and then over `over`
# (keys the dialog changed). An unknown level is an error.
proc ::obuilder::params {level {over {}}} {
    variable PRESETS
    variable DEFAULTS
    if {![dict exists $PRESETS $level]} { error "unknown level \"$level\"" }
    return [dict merge $DEFAULTS [dict get $PRESETS $level] [dict create level $level] $over]
}

# The styles that pick my moves, in the order the dialog shows them.
proc ::obuilder::styleList {} {
    variable STYLE_NAMES
    return [dict keys $STYLE_NAMES]
}

proc ::obuilder::levels {} {
    variable PRESETS
    return [dict keys $PRESETS]
}

proc ::obuilder::fenKey {fen} {
    return [join [lrange [split [string trim $fen]] 0 3] " "]
}

proc ::obuilder::fenSide {fen} {
    return [lindex [split [string trim $fen]] 1]
}

# The share of the points the mover of a move scored: wins plus half the
# draws over the games. `side` is the mover (w | b). "" with no games.
proc ::obuilder::moverScore {m side} {
    set g [dict get $m games]
    if {$g <= 0} { return "" }
    set won [expr {$side eq "w" ? [dict get $m w] : [dict get $m l]}]
    return [expr {($won + 0.5 * [dict get $m d]) / double($g)}]
}

proc ::obuilder::call {args} {
    variable prov
    return [{*}$prov {*}$args]
}

# The moves of a node from one set, with "[end]" rows dropped.
proc ::obuilder::movesOf {id set} {
    variable T
    set out {}
    foreach m [call moves [dict get $T($id) path] $set] {
        if {[dict get $m san] eq {[end]}} continue
        lappend out $m
    }
    return $out
}

proc ::obuilder::newNode {parent m p q kind} {
    variable T
    set id [array size T]
    set pn $T($parent)
    set path [dict get $pn path]
    lappend path [dict get $m san]
    set fen [dict get $m fen]
    set games [dict get $m games]
    set T($id) [dict create id $id parent $parent san [dict get $m san] \
        uci [expr {[dict exists $m uci] ? [dict get $m uci] : ""}] \
        fen $fen key [fenKey $fen] stm [fenSide $fen] path $path \
        ply [expr {[dict get $pn ply] + 1}] p $p q $q games $games \
        move $m mover [dict get $pn stm] kind $kind kids {} expanded 0 \
        comment {} nags {} target ""]
    dict lappend T($parent) kids $id
    return $id
}

proc ::obuilder::enqueue {id} {
    variable queue
    if {$id ni $queue} { lappend queue $id }
}

# The queued node with the highest p, removed from the queue. p can grow
# after a node was queued (a transposition adds to it), so the order is
# decided when the node is taken, not when it is queued.
proc ::obuilder::dequeue {} {
    variable queue
    variable T
    set best -1
    set bestP -1.0
    set i 0
    set at 0
    foreach id $queue {
        set p [dict get $T($id) p]
        if {$p > $bestP} { set bestP $p ; set best $id ; set at $i }
        incr i
    }
    set queue [lreplace $queue $at $at]
    return $best
}

proc ::obuilder::isAncestor {a id} {
    variable T
    while {$id ne ""} {
        if {$id == $a} { return 1 }
        set id [dict get $T($id) parent]
    }
    return 0
}

# Adds dp to a node's p and to everything below it that inherits it, and
# queues what may now pass the cutoff: an unexpanded node, or an expanded
# opponent node whose further replies may now qualify.
proc ::obuilder::propagate {id dp} {
    variable T
    variable P
    dict set T($id) p [expr {[dict get $T($id) p] + $dp}]
    set n $T($id)
    if {![dict get $n expanded]} {
        if {[dict get $n kind] ne "transpos"} { enqueue $id }
        return
    }
    if {[dict get $n stm] ne [dict get $P color]} { enqueue $id }
    foreach k [dict get $n kids] {
        if {[dict get $T($k) kind] eq "transpos"} continue
        propagate $k [expr {$dp * [dict get $T($k) q]}]
    }
}

# Adds a child for move m. A position already in the tree makes the child a
# transposition: the line stops there, and its p and games go to the node
# that holds the position (unless that node is an ancestor: a repetition).
proc ::obuilder::addChild {parent m p q kind} {
    variable T
    variable keys
    set key [fenKey [dict get $m fen]]
    if {[info exists keys($key)]} {
        set id [newNode $parent $m $p $q transpos]
        set to $keys($key)
        dict set T($id) target $to
        if {![isAncestor $to $parent]} {
            dict set T($to) games [expr {[dict get $T($to) games] + [dict get $m games]}]
            propagate $to $p
        }
        return $id
    }
    set id [newNode $parent $m $p $q $kind]
    set keys($key) $id
    enqueue $id
    return $id
}

# My candidate moves at a node, best first: the theory set when it has moves
# with enough games, else the reference set.
proc ::obuilder::myCandidates {id} {
    variable P
    set out {}
    foreach m [movesOf $id theory] {
        if {[dict get $m games] >= [dict get $P minGamesMine]} { lappend out $m }
    }
    if {![llength $out]} {
        foreach m [movesOf $id all] {
            if {[dict get $m games] >= [dict get $P minGames]} { lappend out $m }
        }
    }
    return [lsort -integer -decreasing -command ::obuilder::byGames $out]
}

proc ::obuilder::byGames {a b} {
    return [expr {[dict get $a games] - [dict get $b games]}]
}

# The move rows of set `set` indexed by SAN.
proc ::obuilder::bySan {id set} {
    set out [dict create]
    foreach m [movesOf $id $set] { dict set out [dict get $m san] $m }
    return $out
}

proc ::obuilder::expandMine {id} {
    variable T
    variable P
    variable lines
    set cands [myCandidates $id]
    if {![llength $cands]} { return }
    set p [dict get $T($id) p]
    # The child's games are those of the reference set: they decide whether
    # the opponent's node has enough games to go on.
    set all [bySan $id all]
    set i 0
    foreach m $cands {
        set san [dict get $m san]
        if {[dict exists $all $san]} { set m [dict merge $m [dict get $all $san]] }
        if {$i == 0} {
            addChild $id $m $p 1.0 normal
        } else {
            if {$i > [dict get $P myAlternatives]} break
            set f [dict get $P altFactor]
            if {$p * $f < [dict get $P pCutoff] || $lines >= [dict get $P maxLines]} break
            addChild $id $m [expr {$p * $f}] $f normal
            incr lines
        }
        incr i
    }
}

proc ::obuilder::expandTheirs {id} {
    variable T
    variable P
    variable lines
    set n $T($id)
    set p [dict get $n p]
    set replies [lsort -integer -decreasing -command ::obuilder::byGames [movesOf $id all]]
    set total 0
    foreach m $replies { incr total [dict get $m games] }
    if {$total <= 0} { return }
    set have {}
    foreach k [dict get $n kids] { lappend have [dict get $T($k) san] }
    set room [expr {[dict get $P maxLines] - $lines + ([llength $have] ? 0 : 1)}]
    set added 0
    foreach m $replies {
        if {[llength $have] + $added >= [dict get $P maxReplies]} break
        if {[dict get $m san] in $have} continue
        set q [expr {[dict get $m games] / double($total)}]
        if {$p * $q < [dict get $P pCutoff]} continue
        if {[dict get $m games] < [dict get $P minGames]} continue
        if {$added >= $room} break
        addChild $id $m [expr {$p * $q}] $q normal
        incr added
    }
    if {$added} { incr lines [expr {[llength $have] ? $added : $added - 1}] }
}

proc ::obuilder::expand {id} {
    variable T
    variable P
    set n $T($id)
    if {[dict get $n kind] eq "transpos"} { return }
    set reExpand [dict get $n expanded]
    dict set T($id) expanded 1
    if {[dict get $n ply] >= [dict get $P maxPly]} { return }
    if {$id != 0 && [dict get $n games] < [dict get $P minGames]} { return }
    if {[dict get $n p] < [dict get $P pCutoff]} {
        # Not expanded after all: a transposition may raise p later.
        dict set T($id) expanded $reExpand
        return
    }
    if {[dict get $n stm] eq [dict get $P color]} {
        if {!$reExpand} { expandMine $id }
    } else {
        expandTheirs $id
    }
}

# Every line ends with my move: a leaf where it is my turn gets the move my
# side plays most there, from the theory set or else the reference set.
proc ::obuilder::finishLines {} {
    variable T
    variable P
    foreach id [lsort -integer [array names T]] {
        set n $T($id)
        if {[llength [dict get $n kids]] || [dict get $n kind] eq "transpos"} continue
        if {[dict get $n stm] ne [dict get $P color]} continue
        set m [finalMove $id]
        if {$m eq ""} continue
        newNode $id $m [dict get $n p] 1.0 final
        dict set T($id) expanded 1
    }
}

proc ::obuilder::finalMove {id} {
    foreach set {theory all} {
        set ms [lsort -integer -decreasing -command ::obuilder::byGames [movesOf $id $set]]
        if {[llength $ms]} { return [lindex $ms 0] }
    }
    return ""
}

proc ::obuilder::cancelled {} {
    variable T
    variable queue
    variable lines
    return [expr {![call progress [dict create nodes [array size T] \
        queued [llength $queue] lines $lines]]}]
}

# Builds the skeleton from the root position. Returns a dict
#   status  done | cancelled
#   nodes   id -> node dict (id 0 is the root)
#   params  the parameters used
# A cancelled build returns what it had, without asking the database for
# the closing moves.
proc ::obuilder::build {provider params rootFen {rootGames 0}} {
    variable T
    variable queue
    variable keys
    variable lines
    variable prov
    variable P
    array unset T
    array unset keys
    set queue {}
    set lines 1
    set prov $provider
    set P $params
    set T(0) [dict create id 0 parent "" san "" uci "" fen $rootFen \
        key [fenKey $rootFen] stm [fenSide $rootFen] path {} ply 0 p 1.0 q 1.0 \
        games $rootGames move {} mover "" kind root kids {} expanded 0 \
        comment {} nags {} target ""]
    set keys([fenKey $rootFen]) 0
    enqueue 0
    set status done
    while {[llength $queue]} {
        if {[cancelled]} { set status cancelled ; break }
        expand [dequeue]
    }
    if {$status eq "done"} { finishLines }
    set nodes [dict create]
    foreach id [lsort -integer [array names T]] { dict set nodes $id $T($id) }
    return [dict create status $status nodes $nodes params $P]
}

# ------------------------------------------------------------------ PGN ----

# The kids of a node in the order they are written: the most probable first.
proc ::obuilder::sortedKids {nodes id} {
    set kids [dict get [dict get $nodes $id] kids]
    set rows {}
    foreach k $kids { lappend rows [list $k [dict get [dict get $nodes $k] p]] }
    set out {}
    foreach r [lsort -real -decreasing -index 1 $rows] { lappend out [lindex $r 0] }
    return $out
}

# The move number and side of the move played from `fen`.
proc ::obuilder::moveNo {fen} {
    set f [split [string trim $fen]]
    set no [lindex $f 5]
    if {![string is integer -strict $no]} { set no 1 }
    return [list $no [lindex $f 1]]
}

proc ::obuilder::sanWithNo {fen san needNo} {
    lassign [moveNo $fen] no side
    if {$side eq "w"} { return "$no. $san" }
    if {$needNo} { return "$no... $san" }
    return $san
}

# Up to `plies` moves of a node's main line, numbered, for the comment of a
# transposition that points at it.
proc ::obuilder::mainLineText {nodes id plies} {
    set out {}
    set needNo 1
    while {$plies > 0} {
        set kids [sortedKids $nodes $id]
        if {![llength $kids]} break
        set id [lindex $kids 0]
        set n [dict get $nodes $id]
        set parentFen [dict get [dict get $nodes [dict get $n parent]] fen]
        lassign [moveNo $parentFen] no side
        if {$side eq "w"} {
            lappend out "$no.[dict get $n san]"
        } elseif {$needNo} {
            lappend out "$no...[dict get $n san]"
        } else {
            lappend out [dict get $n san]
        }
        set needNo 0
        incr plies -1
    }
    return [join $out " "]
}

proc ::obuilder::pct {x} { return [format %.0f [expr {100.0 * $x}]] }

# The comment written after a node's move. `labels` translates the words of
# the statistic comment (key games).
proc ::obuilder::nodeComment {nodes id params labels} {
    set n [dict get $nodes $id]
    set parts {}
    if {[dict get $n kind] eq "transpos"} {
        set text [mainLineText $nodes [dict get $n target] 4]
        lappend parts [string trim "-> $text"]
    }
    if {[dict get $params statComments] && [dict get $n kind] ni {root transpos}} {
        set m [dict get $n move]
        set s [moverScore $m [dict get $n mover]]
        set word [expr {[dict exists $labels games] ? [dict get $labels games] : "games"}]
        set txt "p [pct [dict get $n p]]% \u00b7 [dict get $m games] $word"
        if {$s ne ""} { append txt " \u00b7 [pct $s]%" }
        lappend parts $txt
    }
    foreach c [dict get $n comment] { lappend parts $c }
    return [join $parts "; "]
}

proc ::obuilder::moveText {nodes id needNo params labels} {
    set n [dict get $nodes $id]
    set parentFen [dict get [dict get $nodes [dict get $n parent]] fen]
    set out [sanWithNo $parentFen [dict get $n san] $needNo]
    foreach nag [dict get $n nags] { append out " \$$nag" }
    set c [nodeComment $nodes $id $params $labels]
    if {$c ne ""} { append out " \{$c\}" }
    return [list $out [expr {$c ne ""}]]
}

# The movetext below node `id`: the main kid, its siblings as variations,
# then the main kid's own continuation.
proc ::obuilder::lineText {nodes id needNo params labels} {
    set kids [sortedKids $nodes $id]
    if {![llength $kids]} { return "" }
    set main [lindex $kids 0]
    lassign [moveText $nodes $main $needNo $params $labels] out commented
    foreach alt [lrange $kids 1 end] {
        lassign [moveText $nodes $alt 1 $params $labels] t c
        set rest [lineText $nodes $alt $c $params $labels]
        append out " ( " [string trim "$t $rest"] " )"
    }
    set needNo [expr {$commented || [llength $kids] > 1}]
    set rest [lineText $nodes $main $needNo $params $labels]
    if {$rest ne ""} { append out " " $rest }
    return $out
}

proc ::obuilder::eventTag {params} {
    variable LEVEL_NAMES
    variable STYLE_NAMES
    set color [expr {[dict get $params color] eq "w" ? "White" : "Black"}]
    set level [dict get $params level]
    if {[dict exists $LEVEL_NAMES $level]} { set level [dict get $LEVEL_NAMES $level] }
    set style [dict get $params style]
    if {[dict exists $STYLE_NAMES $style]} { set style [dict get $STYLE_NAMES $style] }
    return "$color/$style/$level"
}

proc ::obuilder::tagValue {v} {
    return [string map {\\ \\\\ \" \\\"} $v]
}

# The skeleton as one PGN game.
#   result  what ::obuilder::build returned
#   info    dict: opening (White tag), subtitle (Black tag), startFen (the
#           position the prefix starts from, "" for the standard start),
#           prefix (SAN moves from startFen to the root), date
#   labels  translations for the comments (see nodeComment)
proc ::obuilder::pgn {result info {labels {}}} {
    set nodes [dict get $result nodes]
    set params [dict get $result params]
    set get {{key {def ""}} {
        upvar 1 info info
        if {[dict exists $info $key]} { return [dict get $info $key] }
        return $def
    }}
    set tags [list \
        Event [eventTag $params] Site "" Date [apply $get date ????.??.??] \
        Round "" White [apply $get opening "?"] Black [apply $get subtitle "?"] \
        Result "*" Annotator "Opening Builder"]
    set startFen [apply $get startFen]
    if {$startFen ne ""} { lappend tags SetUp 1 FEN $startFen }
    set out ""
    foreach {k v} $tags { append out "\[$k \"[tagValue $v]\"\]\n" }
    append out "\n"
    set body {}
    set prefix [apply $get prefix]
    set fen [dict get [dict get $nodes 0] fen]
    set needNo 1
    if {[llength $prefix]} {
        # The prefix is numbered from the start position, which the caller
        # knows; only the root's FEN is known here, so count back from it.
        lassign [moveNo $fen] no side
        set plies [llength $prefix]
        set ply0 [expr {($no - 1) * 2 + ($side eq "b") - $plies}]
        set i 0
        foreach san $prefix {
            set ply [expr {$ply0 + $i}]
            set n [expr {$ply / 2 + 1}]
            if {$ply % 2 == 0} {
                lappend body "$n. $san"
            } elseif {$i == 0} {
                lappend body "$n... $san"
            } else {
                lappend body $san
            }
            incr i
        }
        set needNo 0
    }
    set rootComment [nodeComment $nodes 0 $params $labels]
    if {$rootComment ne ""} { lappend body "\{$rootComment\}" ; set needNo 1 }
    set tree [lineText $nodes 0 $needNo $params $labels]
    if {$tree ne ""} { lappend body $tree }
    lappend body "*"
    append out [wrap [join $body " "] 79] "\n"
    return $out
}

# Wraps movetext at spaces, never inside a comment's word.
proc ::obuilder::wrap {text width} {
    set out {}
    set line ""
    foreach w [split $text " "] {
        if {$w eq ""} continue
        if {$line eq ""} {
            set line $w
        } elseif {[string length $line] + 1 + [string length $w] > $width} {
            lappend out $line
            set line $w
        } else {
            append line " " $w
        }
    }
    if {$line ne ""} { lappend out $line }
    return [join $out "\n"]
}

# Counts of a result, for the dialog's summary and the comparison scripts:
# lines (leaves), nodes (moves), depth (the longest line in plies).
proc ::obuilder::summary {result} {
    set nodes [dict get $result nodes]
    set leaves 0
    set depth 0
    dict for {id n} $nodes {
        if {$id == 0} continue
        if {![llength [dict get $n kids]]} {
            incr leaves
            if {[dict get $n ply] > $depth} { set depth [dict get $n ply] }
        }
    }
    return [dict create lines $leaves nodes [expr {[dict size $nodes] - 1}] depth $depth]
}
