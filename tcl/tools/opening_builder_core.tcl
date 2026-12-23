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
###             it by its share among the replies of the "current" games
###   path      the SAN moves from the root to a node; the provider's address
###   key       the first four FEN fields: positions that transpose share it
###
### Styles pick my move among the candidates (docs/opening-builder.md,
### "Styles"); the opponent's replies always follow the probabilities.
###
### Provider operations used here
###   moves <path> <set>   the moves played from the node, a list of dicts
###                        {san uci fen games w d l elo perf}; w d l are
###                        White wins, draws, Black wins. <set> is "all" (the
###                        reference games), "theory" (games where my side is
###                        strong, which picks my moves), "recent" (theory
###                        games of the last years), "current" (games of the
###                        last years whose opponent has at least replyElo,
###                        which weigh the replies) or "band <i>" (games of
###                        the last years whose opponent falls in the i-th
###                        Elo band)
###   book <path>          the book's moves at the node, a list of dicts
###                        {san nag colour weight kind}: colour green, blue,
###                        red or "" (OBR, docs/obr_format.md section 9),
###                        kind obr or bin; {} when the book lacks the
###                        position. Asked only when params book is set.
###   model <path>         candidate model games of the node, a list of dicts
###                        {white welo black belo date result moves}
###   prefetch <fen>       start fetching the evaluation of a position
###   eval <fen>           the evaluation: {pvs {{uci cp ?pv?} ...} ?depth d?}
###                        best first, cp for the side to move, pv the line's
###                        UCI moves from uci on; "" when there is none;
###                        "down" when the service did not answer
###   play <fen> <uci>     {san fen} of a move, "" if it is not legal
###   line <path> <n>      the FENs of up to n plies of the most played
###                        continuation from the node (for the material a
###                        style looks at)
###   forget <path>        nothing more will be asked below the node soon: what
###                        is held for it can go
###   progress <dict>      called before each expansion with nodes, lines and
###                        done, the share of the work done so far (0-1);
###                        returns 0 to cancel
###
### Nodes live in the array T of the namespace for the duration of one build
### (one build at a time); ::obuilder::build returns them as a dict.

namespace eval ::obuilder {
    variable T
    variable queue {}
    variable keys
    variable lines 0
    # Nodes expanded so far, for ::obuilder::workDone.
    variable expanded 0
    variable prov ""
    variable P
    # Nodes where the style found no move and Main lines was used.
    variable fallbacks 0
    # Evaluations by FEN key for one build; evalDown is set once the
    # service did not answer.
    variable E
    variable evalDown 0

    # Tuned with the calibration dumps (docs/opening-builder.md,
    # "Calibration"): Beginner on ChessBase's Easy surveys, Tournament on
    # repertoire files deeper than ChessBase's Tournament surveys. Club is
    # the geometric mean of the two, Master a third of Tournament; both are
    # provisional. minGamesMine is the floor for my own candidate moves.
    variable PRESETS {
        beginner   {pCutoff 0.1   minGames 20 minGamesMine 20 maxPly 8  maxLines 3   theoryElo 2000}
        club       {pCutoff 0.025 minGames 10 minGamesMine 10 maxPly 16 maxLines 15  theoryElo 2200}
        tournament {pCutoff 0.006 minGames 3  minGamesMine 3  maxPly 30 maxLines 60  theoryElo 2300}
        master     {pCutoff 0.002 minGames 3  minGamesMine 3  maxPly 40 maxLines 120 theoryElo 2450}
    }
    variable DEFAULTS {
        color w level tournament style main
        maxReplies 8 myAlternatives 0 altFactor 0.3 trendYears 5 replyElo 1800
        statComments 0
        minScore 0.30 styleCands 3 lookPlies 4
        sideMin 0.02 sideMax 0.15 bayesK 50
        sharpScore 0.45 gambitScore 0.42 solidScore 0.48
        book "" modelGames 1
        cloudEval 1 evalMargin 30 gambitEval -70 evalNags {0.5 1.5 2.5}
        extendMain 1 extendGames 3 extendFloor 0.5
        expectedElo 0 criticals 1
        sigmaBelow 133 reachBelow 400 halfAbove 200
        critFloor 0.25 critCands 3 critPerNode 2 maxCriticals 10
        trapPerf 150 trapGames 10 weakGames 50 weakMargin 80 otbGames 50 otbMargin 60
        refDepth 30 refGap 40 naturalScore 0.45 onlyGap 25
        errorCp 200 quickPlies 6 quickGain 2 sharpGames 30 sharpDecisive 0.7
    }
    # The Elo bands of the expected opponents: {low high centre}. The
    # provider's set "band <i>" holds the games whose opponent is in band i.
    variable BANDS {
        {1 1599 1450} {1600 1899 1750} {1900 2199 2050}
        {2200 2499 2350} {2500 4000 2650}
    }
    # Critical replies added so far in this build.
    variable criticals 0
    # NAGs a book uses against a move (? ?? ?!) and for it (! !! !?).
    variable BAD_NAGS {2 4 6}
    variable GOOD_NAGS {1 3 5}
    # Names written into the Event tag, the way ChessBase spells its surveys.
    # The comments written as {say <key> <arg> ...}: the format of the key in
    # the caller's labels, else this English one.
    variable SAY {
        critTrap {Tricky: its players score %s Elo above their rating}
        critNatural {Tricky: the natural %s scores only %s%%}
        critOnly {Tricky: only %s holds}
        critError {Mistake: punish it (%s)}
        styled {Style: %s}
        refMain {Main lines: %s%%, %s games}
        refBest {Engine's best: %s, %s ahead of the next move at depth %s}
        refOtb {Best over the board: scores %s%% more than the players' ratings predict, compared with the other moves (%s games)}
    }
    variable LEVEL_NAMES {beginner Beginner club Club tournament Tournament master Master}
    variable STYLE_NAMES {
        main {Main lines} trending Trending sidelines Sidelines
        sharp Sharp gambits Gambits solid Solid
    }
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
    return [movesAt [dict get $T($id) path] $set]
}

# The moves at `path`, for a position not in the tree yet.
proc ::obuilder::movesAt {path set} {
    set out {}
    foreach m [call moves $path $set] {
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
        comment {} nags {} target "" \
        cont [expr {$kind eq "cont" || ([dict exists $pn cont] && [dict get $pn cont])}]]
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
    variable P
    if {[dict get $T($id) stm] eq [dict get $P color] && [dict get $P style] in {sidelines gambits}} {
        prefetch [dict get $m fen]
    }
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

# ---------------------------------------------------------------- styles ----

# The share of draws among a move's games.
proc ::obuilder::drawRate {m} {
    set g [dict get $m games]
    if {$g <= 0} { return 0.0 }
    return [expr {[dict get $m d] / double($g)}]
}

# The mover's score shrunk towards `prior` by k imaginary games: a move with
# few games cannot beat a well-tested one on luck.
proc ::obuilder::bayesScore {m side prior k} {
    set g [dict get $m games]
    set won [expr {$side eq "w" ? [dict get $m w] : [dict get $m l]}]
    return [expr {($won + 0.5 * [dict get $m d] + $k * $prior) / double($g + $k)}]
}

# Material after a candidate, from the FENs of the most played continuation:
# {myBefore theirBefore myAfter theirAfter} for my side `side`, or "" when a
# FEN cannot be read (the synthetic positions of the tests).
proc ::obuilder::materialSwing {fenBefore fens side} {
    if {![llength $fens]} { return "" }
    if {[catch {
        lassign [::chessboard::material [::chessboard::fromFen $fenBefore]] w0 b0
        lassign [::chessboard::material [::chessboard::fromFen [lindex $fens end]]] w1 b1
    }]} { return "" }
    if {$side eq "w"} { return [list $w0 $b0 $w1 $b1] }
    return [list $b0 $w0 $b1 $w1]
}

# Kings on opposite wings (files a-c against f-h) in a FEN, 0 when not or
# when the FEN cannot be read.
proc ::obuilder::oppositeCastling {fen} {
    if {[catch {
        set pos [::chessboard::fromFen $fen]
        set wk [::chessboard::fileOf [::chessboard::kingSquare $pos w]]
        set bk [::chessboard::fileOf [::chessboard::kingSquare $pos b]]
    }]} { return 0 }
    return [expr {($wk <= 2 && $bk >= 5) || ($wk >= 5 && $bk <= 2)}]
}

# The FENs of the continuation after my candidate m at node id.
proc ::obuilder::lineAfter {id m} {
    variable T
    variable P
    set path [dict get $T($id) path]
    lappend path [dict get $m san]
    return [concat [list [dict get $m fen]] [call line $path [expr {[dict get $P lookPlies] - 1}]]]
}

# The book's moves at node id, cached on the node: a dict SAN -> row.
proc ::obuilder::bookAt {id} {
    variable T
    variable P
    if {[dict get $P book] eq ""} { return {} }
    if {[dict exists $T($id) book]} { return [dict get $T($id) book] }
    set out [dict create]
    foreach r [call book [dict get $T($id) path]] { dict set out [dict get $r san] $r }
    dict set T($id) book $out
    return $out
}

# Facts a candidate is judged on that are not in its statistics: the extra
# keys are added to the move dict (book: the book's row, or {} when the book
# has the position but not the move, or "" when it lacks the position).
proc ::obuilder::withFacts {id m total} {
    variable T
    variable P
    set side [dict get $T($id) stm]
    set bk [bookAt $id]
    if {![dict size $bk]} {
        dict set m book ""
    } elseif {[dict exists $bk [dict get $m san]]} {
        dict set m book [dict get $bk [dict get $m san]]
    } else {
        dict set m book {}
    }
    dict set m share [expr {$total > 0 ? [dict get $m games] / double($total) : 0.0}]
    dict set m score [moverScore $m $side]
    dict set m draws [drawRate $m]
    return $m
}

proc ::obuilder::withLine {id m} {
    variable T
    set fens [lineAfter $id $m]
    dict set m swing [materialSwing [dict get $T($id) fen] $fens [dict get $T($id) stm]]
    dict set m opposite [expr {[llength $fens] ? [oppositeCastling [lindex $fens end]] : 0}]
    return $m
}

# A candidate every style may pick: enough of a score, and no mark against
# it from a book or an evaluation (see ::obuilder::refused).
proc ::obuilder::acceptable {m} {
    variable P
    set s [dict get $m score]
    if {$s eq "" || $s < [dict get $P minScore]} { return 0 }
    return [expr {![refused $m]}]
}

# A book's red mark or a ? / ?? / ?! NAG on the move.
proc ::obuilder::refused {m} {
    variable BAD_NAGS
    if {![dict exists $m book]} { return 0 }
    set b [dict get $m book]
    if {![llength $b]} { return 0 }
    return [expr {[dict get $b colour] eq "red" || [dict get $b nag] in $BAD_NAGS}]
}

# Whether a side line is at least as good as the main move, by the best
# evidence there is. The cloud evaluation first: within evalMargin of the
# best line. Then an OBR book that has the position decides: green, or
# a ! / !! / !? NAG. Otherwise the bayesian score and the performance, and
# a Polyglot book that has the position must give the move some weight.
proc ::obuilder::sideQuality {id m main side prior} {
    variable P
    variable GOOD_NAGS
    set best [bestEval $id]
    if {$best ne ""} {
        set cp [evalOfMove $id $m]
        if {$cp ne ""} { return [expr {$cp >= $best - [dict get $P evalMargin]}] }
    }
    set bk [bookAt $id]
    if {[dict size $bk]} {
        set b [dict get $m book]
        if {[dict get [lindex [dict values $bk] 0] kind] eq "obr"} {
            if {![llength $b]} { return 0 }
            return [expr {[dict get $b colour] eq "green" || [dict get $b nag] in $GOOD_NAGS}]
        }
        if {![llength $b] || [dict get $b weight] <= 0} { return 0 }
    }
    set k [dict get $P bayesK]
    if {[bayesScore $m $side $prior $k] < [bayesScore $main $side $prior $k]} { return 0 }
    return [expr {[dict get $m perf] >= [dict get $main perf]}]
}

# My candidates at node id ordered for the style: the style's pick first,
# then the others by games. A style that finds nothing falls back to Main
# lines and counts the node in `fallbacks`.
proc ::obuilder::chooseMine {id cands} {
    variable T
    variable P
    variable fallbacks
    if {![llength $cands]} { return {} }
    set style [dict get $P style]
    set side [dict get $T($id) stm]
    set total 0
    foreach m $cands { incr total [dict get $m games] }
    set cands [lmap m $cands { withFacts $id $m $total }]
    set ok [lmap m $cands { expr {[acceptable $m] ? $m : [continue]} }]
    if {![llength $ok]} { set ok $cands }
    set main [lindex $ok 0]
    set pick ""
    switch -- $style {
        main { set pick $main }
        trending {
            set recent [bySan $id recent]
            set rt 0
            dict for {san r} $recent { incr rt [dict get $r games] }
            set best -1.0
            foreach m $ok {
                set san [dict get $m san]
                if {![dict exists $recent $san] || $rt <= 0} continue
                set g [dict get [dict get $recent $san] games]
                if {$g < [dict get $P minGamesMine]} continue
                set q [expr {$g / double($rt)}]
                if {$q > $best} { set best $q ; set pick $m }
            }
        }
        sidelines {
            set prior 0.0
            foreach m $ok { set prior [expr {$prior + [dict get $m score] * [dict get $m share]}] }
            set k [dict get $P bayesK]
            set best -1.0
            foreach m [lrange $ok 1 end] {
                set sh [dict get $m share]
                if {$sh < [dict get $P sideMin] || $sh > [dict get $P sideMax]} continue
                if {![sideQuality $id $m $main $side $prior]} continue
                set b [bayesScore $m $side $prior $k]
                if {$b > $best} { set best $b ; set pick $m }
            }
        }
        sharp {
            set best -1.0
            foreach m [lrange $ok 0 [expr {[dict get $P styleCands] - 1}]] {
                if {[dict get $m score] < [dict get $P sharpScore]} continue
                set m [withLine $id $m]
                set v [expr {1.0 - [dict get $m draws] + 0.1 * [dict get $m opposite]}]
                if {$v > $best} { set best $v ; set pick $m }
            }
        }
        gambits {
            foreach m [lrange $ok 0 [expr {[dict get $P styleCands] - 1}]] {
                if {[dict get $m score] < [dict get $P gambitScore]} continue
                set m [withLine $id $m]
                set sw [dict get $m swing]
                if {$sw eq ""} continue
                lassign $sw my0 th0 my1 th1
                if {($my1 - $th1) - ($my0 - $th0) > -1} continue
                if {![evalAllows $id $m]} continue
                set pick $m
                break
            }
        }
        solid {
            set best -1.0
            foreach m [lrange $ok 0 [expr {[dict get $P styleCands] - 1}]] {
                if {[dict get $m score] < [dict get $P solidScore]} continue
                set m [withLine $id $m]
                set sw [dict get $m swing]
                if {$sw eq ""} continue
                lassign $sw my0 th0 my1 th1
                # Exchanges: at least a minor piece each side left the board.
                if {($my0 + $th0) - ($my1 + $th1) < 6} continue
                if {[dict get $m draws] > $best} { set best [dict get $m draws] ; set pick $m }
            }
        }
        default { error "unknown style \"$style\"" }
    }
    if {$pick eq ""} {
        if {$style ne "main"} { incr fallbacks }
        set pick $main
    } elseif {[dict get $pick san] ne [dict get $main san]} {
        dict set pick styled [dict get $main san]
    }
    set out [list $pick]
    foreach m $cands {
        if {[dict get $m san] ne [dict get $pick san]} { lappend out $m }
    }
    return $out
}

# Whether the evaluation lets a gambit through: not worse than gambitEval
# for me. No evaluation: yes.
proc ::obuilder::evalAllows {id m} {
    variable P
    set cp [evalOfMove $id $m]
    if {$cp eq ""} { return 1 }
    return [expr {$cp >= [dict get $P gambitEval]}]
}

proc ::obuilder::expandMine {id} {
    variable T
    variable P
    variable lines
    set cands [chooseMine $id [myCandidates $id]]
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
    if {[dict exists [lindex $cands 0] styled]} { addRefs $id $cands }
}

# Where the style picked a move other than the main one: the comment says
# so, and one-move variations follow (kind ref, not grown), unless they are
# already in the file: the main move; the move whose players beat their
# rating by otbMargin more than the other candidates' players, over otbGames
# games; the engine's best, only from an evaluation at least refDepth deep
# that puts it refGap ahead of the second line (opening evaluations mislead).
proc ::obuilder::addRefs {id cands} {
    variable T
    variable P
    variable STYLE_NAMES
    set pick [lindex $cands 0]
    set have [lmap k [dict get $T($id) kids] { dict get $T($k) san }]
    set k [lindex [dict get $T($id) kids] [lsearch -exact $have [dict get $pick san]]]
    dict lappend T($k) comment [list say styled [dict get $STYLE_NAMES [dict get $P style]]]
    set main [dict get $pick styled]
    set otb [otbBest $cands]
    set ev [evalAt [dict get $T($id) fen]]
    set bestUci ""
    if {$ev ne "" && [llength [dict get $ev pvs]] >= 2 && [dict exists $ev depth] &&
        [dict get $ev depth] >= [dict get $P refDepth]} {
        lassign [lindex [dict get $ev pvs] 0] uci1 cp1
        set gap [expr {$cp1 - [lindex [dict get $ev pvs] 1 1]}]
        if {$gap >= [dict get $P refGap]} { set bestUci $uci1 }
    }
    foreach m $cands {
        set san [dict get $m san]
        if {$san in $have} continue
        set cs {}
        if {$san eq $main && [dict get $m score] ne ""} {
            lappend cs [list say refMain [pct [dict get $m score]] [dict get $m games]]
        }
        if {$otb ne "" && $san eq [lindex $otb 0]} {
            # The Elo margin as the share of points it is worth from an even game.
            set gain [expr {round(100 / (1 + pow(10, -[lindex $otb 1] / 400.0)) - 50)}]
            lappend cs [list say refOtb $gain [dict get $m games]]
        }
        if {$bestUci ne "" && [dict get $m uci] eq $bestUci} {
            lappend cs [list say refBest [evalText $cp1 [dict get $T($id) stm]] \
                [format %.1f [expr {$gap / 100.0}]] [dict get $ev depth]]
        }
        if {![llength $cs]} continue
        set r [newNode $id $m 0.0 0.0 ref]
        dict set T($r) expanded 1
        foreach c $cs { dict lappend T($r) comment $c }
    }
}

# The candidate whose players beat their rating (perf - avgElo) by at least
# otbMargin more than the other candidates' players, over otbGames games:
# {san margin}, or "".
proc ::obuilder::otbBest {cands} {
    variable P
    set best ""
    foreach m $cands {
        if {[dict get $m games] < [dict get $P otbGames]} continue
        set d [gainOverOthers $m $cands [dict get $P otbGames]]
        if {$d eq "" || $d < [dict get $P otbMargin]} continue
        if {$best eq "" || $d > [lindex $best 1]} { set best [list [dict get $m san] [expr {round($d)}]] }
    }
    return $best
}

# How much more move m's players beat their rating (perf - avgElo) than the
# players of the other moves in `moves` with at least `floor` games, weighted
# by games; "" when it cannot be told. Against the siblings, not zero:
# Black's players score below their rating on almost every move. The floor
# keeps a rare sibling's lucky score out of the mean.
proc ::obuilder::gainOverOthers {m moves floor} {
    if {[dict get $m elo] <= 0 || [dict get $m perf] <= 0} { return "" }
    set sum 0.0
    set n 0
    foreach o $moves {
        if {[dict get $o san] eq [dict get $m san] || [dict get $o games] < $floor ||
            [dict get $o elo] <= 0 || [dict get $o perf] <= 0} continue
        set sum [expr {$sum + ([dict get $o perf] - [dict get $o elo]) * [dict get $o games]}]
        incr n [dict get $o games]
    }
    if {!$n} { return "" }
    return [expr {[dict get $m perf] - [dict get $m elo] - $sum / $n}]
}

# A score in centipawns for side `stm`, written in pawns from White's view.
proc ::obuilder::evalText {cp stm} {
    return [format %+.1f [expr {($stm eq "w" ? $cp : -$cp) / 100.0}]]
}

# An opponent's reply that is clearly worse ($143): over weakGames games,
# its players beat their rating by weakMargin less than the players of the
# other replies with weakGames games. Not a recapture on the square of my
# last move: it looks worse only next to a trap's lucky alternatives. Not
# the book: an engine book's red or ? marks the moves it will not play,
# main lines among them (Hiarcs 15: 5...d6 in the Giuoco Pianissimo).
proc ::obuilder::weakReply {id m replies} {
    variable P
    variable T
    if {[dict get $m games] < [dict get $P weakGames]} { return 0 }
    set mine [dict get $T($id) uci]
    if {$mine ne "" && [dict get $m uci] ne "" && [string range $mine 2 3] eq [string range [dict get $m uci] 2 3]} {
        return 0
    }
    set d [gainOverOthers $m $replies [dict get $P weakGames]]
    return [expr {$d ne "" && $d <= -[dict get $P weakMargin]}]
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
    set all [dict create]
    foreach m $replies { dict set all [dict get $m san] [expr {[dict get $m games] / double($total)}] }
    set shares [sharesIn $id current $all]
    if {![dict size $shares]} { set shares $all }
    set kernel [kernelShares $id $all]
    # The expected opponents can only add replies: the larger share wins.
    dict for {san q} $kernel {
        if {$q > [dict get $shares $san]} { dict set shares $san $q }
    }
    set replies [lmap r [lsort -real -decreasing -index 1 \
        [lmap m $replies { list $m [dict get $shares [dict get $m san]] }]] { lindex $r 0 }]
    set have {}
    foreach k [dict get $n kids] { lappend have [dict get $T($k) san] }
    set room [expr {[dict get $P maxLines] - $lines + ([llength $have] ? 0 : 1)}]
    set added 0
    set below {}
    foreach m $replies {
        set san [dict get $m san]
        if {$san in $have} continue
        set q [dict get $shares $san]
        if {$p * $q < [dict get $P pCutoff] || [dict get $m games] < [dict get $P minGames] ||
            [llength $have] + $added >= [dict get $P maxReplies] || $added >= $room} {
            if {[dict exists $kernel $san]} { lappend below [list $m [dict get $kernel $san] $q] }
            continue
        }
        set k [addChild $id $m [expr {$p * $q}] $q normal]
        if {[weakReply $id $m $replies]} { dict lappend T($k) nags 143 }
        incr added
    }
    if {$added} { incr lines [expr {[llength $have] ? $added : $added - 1}] }
    # A line no reply branches from goes on with the most played reply,
    # below the threshold, until maxPly stops it, the reply has fewer than
    # extendGames (and minGames) games, or its p falls under extendFloor
    # times the threshold: the threshold decides where the file branches,
    # the floor how long a line runs, shorter the rarer it was to begin with.
    if {!$added && ![llength $have] && [dict get $P extendMain]} {
        set m [lindex $replies 0]
        set q [dict get $shares [dict get $m san]]
        if {[dict get $m games] >= max([dict get $P minGames], [dict get $P extendGames]) &&
            $p * $q >= [dict get $P extendFloor] * [dict get $P pCutoff]} {
            set k [addChild $id $m [expr {$p * $q}] $q cont]
            if {[weakReply $id $m $replies]} { dict lappend T($k) nags 143 }
        }
    }
    if {[dict get $P criticals] && [dict size $kernel]} {
        addCriticals $id $below
    }
}

# The share of each reply at node id among the games of `set`, drawn towards
# its share among all games (`all`, a dict san -> share) by bayesK imaginary
# games: with few games in the set the whole database decides. Empty when
# the set has no games at the node. Counting every game of a big database alike lets in what only beginners play or
# nobody plays any more (docs/opening-builder.md, "Which games count").
proc ::obuilder::sharesIn {id set all} {
    variable P
    set k [dict get $P bayesK]
    set n 0
    set games [dict create]
    foreach m [movesOf $id $set] {
        dict set games [dict get $m san] [dict get $m games]
        incr n [dict get $m games]
    }
    if {!$n} { return {} }
    set out [dict create]
    dict for {san q} $all {
        set g [expr {[dict exists $games $san] ? [dict get $games $san] : 0}]
        dict set out $san [expr {($g + $k * $q) / double($n + $k)}]
    }
    return $out
}

# ------------------------------------------------- expected opponents ----

# The weight of Elo band centre c for opponents expected around `target`:
# a normal curve below (sigmaBelow, nothing past reachBelow) and a long
# tail above, halving every halfAbove points.
proc ::obuilder::bandWeight {c target} {
    variable P
    set d [expr {$c - $target}]
    if {$d >= 0} { return [expr {pow(0.5, $d / double([dict get $P halfAbove]))}] }
    if {-$d > [dict get $P reachBelow]} { return 0.0 }
    set s [dict get $P sigmaBelow]
    return [expr {exp(-($d * $d) / (2.0 * $s * $s))}]
}

# The share of each reply at node id among the expected opponents, as a
# dict san -> share: the shares within each Elo band (::obuilder::sharesIn,
# `all` as there), averaged with the band weights. Averaging shares, not
# games, keeps a database rich in strong players from outweighing the bands
# near the target. Empty when params expectedElo is 0 or no band has games.
proc ::obuilder::kernelShares {id all} {
    variable P
    variable BANDS
    set target [dict get $P expectedElo]
    if {$target <= 0} { return {} }
    set sum [dict create]
    set wsum 0.0
    set i 0
    foreach band $BANDS {
        set w [bandWeight [lindex $band 2] $target]
        set set "band $i"
        incr i
        if {$w <= 0} continue
        set shares [sharesIn $id $set $all]
        if {![dict size $shares]} continue
        dict for {san q} $shares {
            set x [expr {[dict exists $sum $san] ? [dict get $sum $san] : 0.0}]
            dict set sum $san [expr {$x + $w * $q}]
        }
        set wsum [expr {$wsum + $w}]
    }
    if {$wsum <= 0} { return {} }
    set out [dict create]
    dict for {san x} $sum { dict set out $san [expr {$x / $wsum}] }
    return $out
}

# ------------------------------------------------------ critical replies ----

# Replies of the expected opponents below the threshold that deserve a
# short marked line (docs/opening-builder.md, "Critical replies"). `below`
# holds {move kernelShare share} of the replies left out.
proc ::obuilder::addCriticals {id below} {
    variable T
    variable P
    variable keys
    variable criticals
    set p [dict get $T($id) p]
    set floor [expr {[dict get $P pCutoff] * [dict get $P critFloor]}]
    set cands {}
    foreach b [lsort -real -decreasing -index 1 $below] {
        lassign $b m qk
        if {$p * $qk < $floor || [dict get $m games] < [dict get $P minGames]} continue
        if {[info exists keys([fenKey [dict get $m fen]])]} continue
        lappend cands $b
        if {[llength $cands] >= [dict get $P critCands]} break
    }
    foreach b $cands { prefetch [dict get [lindex $b 0] fen] }
    set added 0
    foreach b $cands {
        if {$added >= [dict get $P critPerNode] || $criticals >= [dict get $P maxCriticals]} break
        lassign $b m qk q
        set c [criticalOf $id $m]
        if {$c eq ""} continue
        addCritical $id $m [expr {$p * $q}] $c
        incr added
        incr criticals
    }
}

# The kind of a critical reply m at opponent node id, as
# {kind detail answer pv}: answer is my move (a move dict, or "" for the
# closing move rule), pv the UCI moves that follow it in the line. "" when
# the reply is not critical. The checks without the engine come first.
proc ::obuilder::criticalOf {id m} {
    variable T
    variable P
    # 1. A trap: who plays it scores well above their rating.
    if {[dict get $m games] >= [dict get $P trapGames] &&
        [dict get $m elo] > 0 && [dict get $m perf] > 0} {
        set gain [expr {round([dict get $m perf] - [dict get $m elo])}]
        if {$gain >= [dict get $P trapPerf]} {
            return [list trap $gain [bestScoring $id $m] {}]
        }
    }
    # 2. My natural answer, the one played most, scores badly.
    set path [dict get $T($id) path]
    lappend path [dict get $m san]
    set mine [lsort -integer -decreasing -command ::obuilder::byGames [movesAt $path all]]
    set nat [lindex $mine 0]
    if {$nat ne "" && [dict get $nat games] >= [dict get $P minGames]} {
        set s [moverScore $nat [dict get $P color]]
        if {$s ne "" && $s < [dict get $P naturalScore]} {
            set better [bestScoring $id $m]
            if {$better ne "" && [dict get $better san] ne [dict get $nat san]} {
                return [list natural [list [dict get $nat san] [pct $s]] $better {}]
            }
        }
    }
    set ev [evalAt [dict get $m fen]]
    if {$ev eq "" || ![llength [dict get $ev pvs]]} { return "" }
    set pvs [dict get $ev pvs]
    lassign [lindex $pvs 0] uci cp pv
    # 3. Only one move holds: the win% gap to the second line. Not a
    # recapture on the square the reply moved to: nobody needs told.
    set recapture [expr {[dict get $m uci] ne "" && [string range $uci 2 3] eq [string range [dict get $m uci] 2 3]}]
    if {[llength $pvs] >= 2 && !$recapture && [onlyMove $ev]} {
        set r [call play [dict get $m fen] $uci]
        if {$r ne ""} {
            return [list only [lindex $r 0] [evalAnswer $m $uci $r] {}]
        }
    }
    # 4. A mistake to punish, if punishing it is worth the space.
    if {$cp >= [dict get $P errorCp]} {
        set quick [quickWin [dict get $m fen] [concat [list $uci] [lrange $pv 1 end]]]
        set worth 0
        if {$quick ne "" && ![obviousMove $m $uci $mine]} { set worth 1 }
        if {!$worth && [sharpAfter $m $pv]} { set worth 1 ; set quick 1 }
        if {$worth} {
            set r [call play [dict get $m fen] $uci]
            if {$r ne ""} {
                set rest [lrange [concat [list $uci] [lrange $pv 1 end]] 1 [expr {$quick - 1}]]
                return [list error [evalText $cp [dict get $P color]] [evalAnswer $m $uci $r] $rest]
            }
        }
    }
    return ""
}

# My move after reply m with the best score among those with enough games,
# as a move dict, or "".
proc ::obuilder::bestScoring {id m} {
    variable T
    variable P
    set path [dict get $T($id) path]
    lappend path [dict get $m san]
    set best ""
    set bestS -1
    foreach c [movesAt $path all] {
        if {[dict get $c games] < [dict get $P minGames]} continue
        set s [moverScore $c [dict get $P color]]
        if {$s ne "" && $s > $bestS} { set best $c ; set bestS $s }
    }
    return $best
}

proc ::obuilder::evalAnswer {m uci played} {
    lassign $played san fen
    return [dict create san $san uci $uci fen $fen games 0 w 0 d 0 l 0 \
        elo 0 perf 0 source eval]
}

# Lichess' win% of a score for the side to move (lila, WinPercent.scala).
proc ::obuilder::winPct {cp} {
    if {$cp > 10000} { set cp 10000 }
    if {$cp < -10000} { set cp -10000 }
    return [expr {50 + 50 * (2 / (1 + exp(-0.00368208 * $cp)) - 1)}]
}

# Whether the best line of evaluation ev leads the second by onlyGap win%.
proc ::obuilder::onlyMove {ev} {
    variable P
    set pvs [dict get $ev pvs]
    if {[llength $pvs] < 2} { return 0 }
    set gap [expr {[winPct [lindex $pvs 0 1]] - [winPct [lindex $pvs 1 1]]}]
    return [expr {$gap >= [dict get $P onlyGap]}]
}

# The plies of `ucis` from `fen` (my move first) after which I am
# quickGain points of material up or the line mates, counted to end on my
# move, within quickPlies; "" when the advantage does not come that soon.
proc ::obuilder::quickWin {fen ucis} {
    variable P
    variable T
    set me [dict get $P color]
    set ev [evalAt $fen]
    if {$ev ne "" && abs([lindex [dict get $ev pvs] 0 1]) >= 10000} { return 1 }
    if {[catch { lassign [::chessboard::material [::chessboard::fromFen $fen]] w0 b0 }]} { return "" }
    set base [expr {$me eq "w" ? $w0 - $b0 : $b0 - $w0}]
    set cur $fen
    set k 0
    foreach uci [lrange $ucis 0 [expr {[dict get $P quickPlies] - 1}]] {
        set r [call play $cur $uci]
        if {$r eq ""} { return "" }
        set cur [lindex $r 1]
        incr k
        if {[catch { lassign [::chessboard::material [::chessboard::fromFen $cur]] w1 b1 }]} { return "" }
        set now [expr {$me eq "w" ? $w1 - $b1 : $b1 - $w1}]
        if {$now - $base >= [dict get $P quickGain]} {
            # Lines end with my move: one more ply after the opponent's.
            if {$k % 2 == 0} {
                if {$k < [llength $ucis]} { incr k } else { return "" }
            }
            return $k
        }
    }
    return ""
}

# Whether my winning move `uci` after reply m is one nobody needs told:
# it takes a piece left hanging (::facts::hangingPieces), or it is already
# the answer played most, scoring at least 70%.
proc ::obuilder::obviousMove {m uci mine} {
    variable P
    set to [string range $uci 2 3]
    set them [expr {[dict get $P color] eq "w" ? "b" : "w"}]
    if {![catch { ::facts::hangingPieces [dict get $m fen] $them } hang]} {
        foreach h $hang { if {[lindex $h 1] eq $to} { return 1 } }
    }
    set top [lindex $mine 0]
    if {$top ne "" && [dict exists $top uci] && [dict get $top uci] eq $uci} {
        set s [moverScore $top [dict get $P color]]
        if {$s ne "" && $s >= 0.70} { return 1 }
    }
    return 0
}

# Whether the position stays sharp after the refutation: another only
# move two plies down the best line, or few games with decisive results.
proc ::obuilder::sharpAfter {m pv} {
    variable P
    set g [dict get $m games]
    if {$g > 0 && $g <= [dict get $P sharpGames] &&
        ([dict get $m w] + [dict get $m l]) / double($g) >= [dict get $P sharpDecisive]} {
        return 1
    }
    if {[llength $pv] < 3} { return 0 }
    set fen [dict get $m fen]
    foreach uci [lrange $pv 0 1] {
        set r [call play $fen $uci]
        if {$r eq ""} { return 0 }
        set fen [lindex $r 1]
    }
    set ev [evalAt $fen]
    if {$ev eq ""} { return 0 }
    return [onlyMove $ev]
}

# Adds critical reply m below node id with its short line: my answer and,
# for a mistake, the moves of the best line up to the clear advantage.
# The line is not grown further; the closing move rule ends it when the
# answer is not known.
proc ::obuilder::addCritical {id m p c} {
    variable T
    variable keys
    lassign $c kind detail answer rest
    set k [newNode $id $m $p [expr {$p / max([dict get $T($id) p], 1e-12)}] critical]
    set keys([fenKey [dict get $m fen]]) $k
    dict set T($k) expanded 1
    dict lappend T($k) comment [list say crit[string totitle $kind] {*}$detail]
    if {$kind eq "error"} { dict lappend T($k) nags 143 }
    if {$answer eq ""} { return }
    set at [newNode $k $answer $p 1.0 final]
    dict set T($at) expanded 1
    set fen [dict get $answer fen]
    foreach uci $rest {
        set r [call play $fen $uci]
        if {$r eq ""} break
        set at [newNode $at [evalAnswer {} $uci $r] $p 1.0 final]
        dict set T($at) expanded 1
        set fen [lindex $r 1]
    }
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
    if {[dict get $n p] < [dict get $P pCutoff] && ![dict get $n cont]} {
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

# -------------------------------------------------------- cloud evaluation ----

# The evaluation of `fen` as {pvs {{uci cp} ...} best first, cp in
# centipawns for the side to move}, or "" when there is none. Asked of the
# provider once per position; with cloudEval off nothing is asked.
proc ::obuilder::evalAt {fen} {
    variable P
    variable E
    variable evalDown
    if {![dict get $P cloudEval]} { return "" }
    set key [fenKey $fen]
    if {[info exists E($key)]} { return $E($key) }
    set r [call eval $fen]
    if {$r eq "down"} {
        set evalDown 1
        set r ""
    }
    set E($key) $r
    return $r
}

# Starts the provider on the evaluation of `fen` while the database is
# searched; ::obuilder::evalAt then waits for it, if it has not arrived.
proc ::obuilder::prefetch {fen} {
    variable P
    variable E
    if {![dict get $P cloudEval]} { return }
    if {[info exists E([fenKey $fen])]} { return }
    call prefetch $fen
}

# The evaluation of my candidate m at node id, for me, in centipawns: its
# line in the node's evaluation, else minus the best line of the position
# after it. "" when neither is known.
proc ::obuilder::evalOfMove {id m} {
    variable T
    set ev [evalAt [dict get $T($id) fen]]
    if {$ev ne ""} {
        foreach pv [dict get $ev pvs] {
            if {[lindex $pv 0] eq [dict get $m uci] && [dict get $m uci] ne ""} { return [lindex $pv 1] }
        }
    }
    set after [evalAt [dict get $m fen]]
    if {$after eq "" || ![llength [dict get $after pvs]]} { return "" }
    return [expr {-[lindex [dict get $after pvs] 0 1]}]
}

# The best line's score at node id for the side to move, or "".
proc ::obuilder::bestEval {id} {
    variable T
    set ev [evalAt [dict get $T($id) fen]]
    if {$ev eq "" || ![llength [dict get $ev pvs]]} { return "" }
    return [lindex [dict get $ev pvs] 0 1]
}

# The evaluation NAG of a score from White's point of view, on the
# thresholds in params evalNags {equal clear winning} (pawns; the dialog
# passes the Informant values of the options).
proc ::obuilder::evalNag {cpWhite} {
    variable P
    lassign [dict get $P evalNags] eq clear win
    set x [expr {$cpWhite / 100.0}]
    if {$x >= $win} { return 18 }
    if {$x >= $clear} { return 16 }
    if {$x >= $eq} { return 14 }
    if {$x <= -$win} { return 19 }
    if {$x <= -$clear} { return 17 }
    if {$x <= -$eq} { return 15 }
    return 10
}

# An evaluation NAG after the last move of every line, from the position
# the line ends in.
proc ::obuilder::addEvalNags {} {
    variable T
    variable P
    if {![dict get $P cloudEval]} { return }
    set leaves {}
    foreach id [lsort -integer [array names T]] {
        set n $T($id)
        if {$id == 0 || [llength [dict get $n kids]] || [dict get $n kind] eq "transpos"} continue
        lappend leaves $id
        prefetch [dict get $n fen]
    }
    foreach id $leaves {
        set ev [evalAt [dict get $T($id) fen]]
        if {$ev eq "" || ![llength [dict get $ev pvs]]} continue
        set cp [lindex [dict get $ev pvs] 0 1]
        if {[dict get $T($id) stm] eq "b"} { set cp [expr {-$cp}] }
        dict lappend T($id) nags [evalNag $cp]
    }
}

# A closing move from the evaluation, where neither the database nor the
# book has one: the best line's first move, as the provider plays it.
proc ::obuilder::evalMove {id} {
    variable T
    set ev [evalAt [dict get $T($id) fen]]
    if {$ev eq "" || ![llength [dict get $ev pvs]]} { return "" }
    set uci [lindex [dict get $ev pvs] 0 0]
    set r [call play [dict get $T($id) fen] $uci]
    if {$r eq ""} { return "" }
    lassign $r san fen
    return [dict create san $san uci $uci fen $fen games 0 w 0 d 0 l 0 \
        elo 0 perf 0 source eval]
}

# The model game among `games`: the strongest with a result good for my
# side `color` - a win, else a draw, never a loss. Strongest is the highest
# average Elo, then the most recent. "" when there is none.
proc ::obuilder::pickModel {games color} {
    set win [expr {$color eq "w" ? "1-0" : "0-1"}]
    foreach want [list $win 1/2-1/2] {
        set best ""
        foreach g $games {
            if {[dict get $g result] ne $want} continue
            set key [list [avgElo $g] [dict get $g date]]
            if {$best eq "" || [lindex $key 0] > [lindex $bestKey 0] ||
                ([lindex $key 0] == [lindex $bestKey 0] && [string compare [lindex $key 1] [lindex $bestKey 1]] > 0)} {
                set best $g
                set bestKey $key
            }
        }
        if {$best ne ""} { return $best }
    }
    return ""
}

proc ::obuilder::avgElo {g} {
    set n 0
    set sum 0
    foreach k {welo belo} {
        set e [dict get $g $k]
        if {[string is integer -strict $e] && $e > 0} { incr sum $e ; incr n }
    }
    return [expr {$n ? $sum / $n : 0}]
}

# "Carlsen 2837 - So 2745, 2025 1-0 (75)": players, Elo when known, year,
# result and moves.
proc ::obuilder::modelText {g} {
    set side {}
    foreach {who elo} {white welo black belo} {
        set t [dict get $g $who]
        set e [dict get $g $elo]
        if {[string is integer -strict $e] && $e > 0} { append t " $e" }
        lappend side $t
    }
    set year [string range [dict get $g date] 0 3]
    set out [join $side " - "]
    if {[string is integer -strict $year]} { append out ", $year" }
    append out " [dict get $g result]"
    if {[string is integer -strict [dict get $g moves]] && [dict get $g moves] > 0} {
        append out " ([dict get $g moves])"
    }
    return $out
}

# A model game at the end of every line, from the last node of the line
# that has games (a closing move from the book has none).
proc ::obuilder::addModels {} {
    variable T
    variable P
    foreach id [lsort -integer [array names T]] {
        set n $T($id)
        if {$id == 0 || [llength [dict get $n kids]] || [dict get $n kind] in {transpos ref}} continue
        set at $id
        while {$at != 0 && [dict get $T($at) games] <= 0} { set at [dict get $T($at) parent] }
        if {$at == 0} continue
        set g [pickModel [call model [dict get $T($at) path]] [dict get $P color]]
        if {$g ne ""} { dict lappend T($id) comment [modelText $g] }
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
        set k [newNode $id $m [dict get $n p] 1.0 final]
        if {[dict exists $m source] && [dict get $m source] in {book eval}} {
            dict lappend T($k) comment [dict get $m source]
        }
        dict set T($id) expanded 1
    }
}

# My closing move at a leaf: the most played in the theory set, else in the
# reference set, else the book's best move (green first, then by weight)
# that it does not mark against, else the cloud evaluation's best move.
proc ::obuilder::finalMove {id} {
    foreach set {theory all} {
        set ms [lsort -integer -decreasing -command ::obuilder::byGames [movesOf $id $set]]
        if {[llength $ms]} { return [lindex $ms 0] }
    }
    set best ""
    set bestKey ""
    dict for {san r} [bookAt $id] {
        if {[refused [dict create book $r]]} continue
        if {![dict exists $r fen] || [dict get $r fen] eq ""} continue
        set key [list [expr {[dict get $r colour] eq "green"}] [dict get $r weight]]
        if {$best eq "" || [lindex $key 0] > [lindex $bestKey 0] ||
            ([lindex $key 0] == [lindex $bestKey 0] && [lindex $key 1] > [lindex $bestKey 1])} {
            set best $r
            set bestKey $key
        }
    }
    if {$best eq ""} { return [evalMove $id] }
    return [dict create san [dict get $best san] uci "" fen [dict get $best fen] \
        games 0 w 0 d 0 l 0 elo 0 perf 0 source book]
}

# After node id was expanded: a line that ends here is asked its closing
# facts now, while the provider still holds its games (finishLines and
# addModels then get them from its cache), and the positions with nothing
# left to expand below are given back.
proc ::obuilder::leave {id} {
    variable T
    variable P
    if {![llength [dict get $T($id) kids]] && $id != 0} {
        set path [dict get $T($id) path]
        if {[dict get $T($id) stm] eq [dict get $P color]} {
            set m [finalMove $id]
            if {$m ne "" && [dict get $m games] > 0} { lappend path [dict get $m san] }
        }
        if {[dict get $P modelGames]} { call model $path }
        call forget $path
    }
    foreach at [list $id [dict get $T($id) parent]] {
        if {$at in {"" 0}} continue
        set open 0
        foreach k [dict get $T($at) kids] {
            if {![dict get $T($k) expanded] && [dict get $T($k) kind] ni {transpos ref}} { set open 1 }
        }
        if {!$open} { call forget [dict get $T($at) path] }
    }
}

proc ::obuilder::cancelled {} {
    variable T
    variable queue
    variable lines
    return [expr {![call progress [dict create nodes [array size T] \
        lines $lines done [workDone]]]}]
}

# The share of the build done so far, 0 to 1: the nodes expanded against
# those plus the ones the open lines still have to go through. How many
# plies a line has left is estimated from what may end it: its games, maxPly
# or its p (docs/opening-builder.md, "Progress").
proc ::obuilder::workDone {} {
    variable T
    variable P
    variable queue
    variable expanded
    set floor [expr {max(1e-9, [dict get $P extendFloor] * [dict get $P pCutoff])}]
    set left 0.0
    foreach id $queue {
        set n $T($id)
        set byGames [expr {log(max(1.0, [dict get $n games] / double(max(1, [dict get $P minGames]))))}]
        set byP [expr {4 * log(max(1.0, [dict get $n p] / $floor))}]
        set left [expr {$left + 1 + min($byGames, $byP, max(0, [dict get $P maxPly] - [dict get $n ply]))}]
    }
    return [expr {$expanded / max(1.0, $expanded + $left)}]
}

# Builds the skeleton from the root position. Returns a dict
#   status  done | cancelled
#   nodes   id -> node dict (id 0 is the root)
#   params  the parameters used
#   notes   {key args} for the dialog: StyleFallback <nodes>, EvalDown
# A cancelled build returns what it had, without asking the database for
# the closing moves.
proc ::obuilder::build {provider params rootFen {rootGames 0}} {
    variable T
    variable queue
    variable keys
    variable lines
    variable prov
    variable P
    variable fallbacks
    variable E
    variable evalDown
    variable criticals
    variable expanded
    set criticals 0
    set expanded 0
    array unset T
    array unset keys
    array unset E
    set queue {}
    set fallbacks 0
    set evalDown 0
    set lines 1
    set prov $provider
    set P $params
    set T(0) [dict create id 0 parent "" san "" uci "" fen $rootFen \
        key [fenKey $rootFen] stm [fenSide $rootFen] path {} ply 0 p 1.0 q 1.0 \
        games $rootGames move {} mover "" kind root kids {} expanded 0 \
        comment {} nags {} target "" cont 0]
    set keys([fenKey $rootFen]) 0
    enqueue 0
    set status done
    while {[llength $queue]} {
        if {[cancelled]} { set status cancelled ; break }
        set id [dequeue]
        expand $id
        leave $id
        incr expanded
    }
    if {$status eq "done"} {
        set steps {finishLines addEvalNags}
        if {[dict get $P modelGames]} { set steps {finishLines addModels addEvalNags} }
        # Each step asks the database or the evaluation per line: Cancel between them.
        foreach step $steps {
            if {[cancelled]} { set status cancelled ; break }
            $step
        }
    }
    set seen [dict create]
    settle 0 seen
    set nodes [dict create]
    foreach id [lsort -integer [array names T]] { dict set nodes $id $T($id) }
    set notes {}
    if {$fallbacks} { lappend notes [list StyleFallback $fallbacks] }
    if {$evalDown} { lappend notes [list EvalDown] }
    return [dict create status $status nodes $nodes params $P notes $notes]
}

# ---------------------------------------------------------- transpositions ----

# Gives each position's moves to the place a reader meets first, main line
# before variations; the other roads point there, as in ChessBase's surveys.
# The build develops a position on the road it found first, which may be a
# variation of a line that ends in the pointer. `seenVar` names a dict of
# the node ids passed so far. Runs last: afterwards a node's path is no
# longer the road its statistics were counted on.
proc ::obuilder::settle {id seenVar} {
    variable T
    upvar 1 $seenVar seen
    if {[dict get $T($id) kind] eq "transpos"} {
        set to [dict get $T($id) target]
        if {[dict exists $seen $to]} { return }
        takeOver $id $to
    }
    dict set seen $id 1
    set nodes [dict create $id $T($id)]
    foreach k [dict get $T($id) kids] { dict set nodes $k $T($k) }
    foreach k [sortedKids $nodes $id] { settle $k seen }
}

# Makes the transposition `id` the developed node of its position, and the
# node `from` that held it a transposition to `id`. What was said of the
# position moves over (the model game, the evaluation NAG); what was said
# of the move that reached it stays (the {say ...} comments, NAG 143).
proc ::obuilder::takeOver {id from} {
    variable T
    foreach f {kids expanded cont p games} { dict set T($id) $f [dict get $T($from) $f] }
    set kind [dict get $T($from) kind]
    dict set T($id) kind [expr {$kind eq "critical" ? "normal" : $kind}]
    dict set T($id) target ""
    set keep {}
    foreach c [dict get $T($from) comment] {
        if {[lindex $c 0] eq "say"} { lappend keep $c } else { dict lappend T($id) comment $c }
    }
    dict set T($from) comment $keep
    set keep {}
    foreach n [dict get $T($from) nags] {
        if {$n == 143} { lappend keep $n } else { dict lappend T($id) nags $n }
    }
    dict set T($from) nags $keep
    dict set T($from) kids {}
    dict set T($from) kind transpos
    dict set T($from) p [expr {[dict get $T([dict get $T($from) parent]) p] * [dict get $T($from) q]}]
    foreach t [array names T] {
        if {[dict get $T($t) target] eq $from} { dict set T($t) target $id }
    }
    dict set T($from) target $id
    foreach k [dict get $T($id) kids] { dict set T($k) parent $id }
    # The moves below now follow another road: its path, length and numbers.
    set shift [expr {[lindex [moveNo [dict get $T($id) fen]] 0] - [lindex [moveNo [dict get $T($from) fen]] 0]}]
    set todo [dict get $T($id) kids]
    while {[llength $todo]} {
        set todo [lassign $todo k]
        set up $T([dict get $T($k) parent])
        dict set T($k) path [concat [dict get $up path] [list [dict get $T($k) san]]]
        dict set T($k) ply [expr {[dict get $up ply] + 1}]
        if {$shift} {
            set fen [split [string trim [dict get $T($k) fen]]]
            if {[string is integer -strict [lindex $fen 5]]} {
                dict set T($k) fen [join [lreplace $fen 5 5 [expr {[lindex $fen 5] + $shift}]]]
            }
        }
        lappend todo {*}[dict get $T($k) kids]
    }
}

# ------------------------------------------------------------------ PGN ----

# The kids of a node in the order they are written: the largest share at the
# node first. Not by p, which in a developed position also holds what the
# other roads into it bring.
proc ::obuilder::sortedKids {nodes id} {
    set kids [dict get [dict get $nodes $id] kids]
    set rows {}
    foreach k $kids { lappend rows [list $k [dict get [dict get $nodes $k] q]] }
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
# the statistic comment (key games) and the comment words of nodes (book).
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
    # A comment word with a translation in `labels` (book) is written as such.
    variable SAY
    foreach c [dict get $n comment] {
        if {[lindex $c 0] eq "say"} {
            set key [lindex $c 1]
            set fmt [expr {[dict exists $labels $key] ? [dict get $labels $key] : [dict get $SAY $key]}]
            lappend parts [format $fmt {*}[lrange $c 2 end]]
            continue
        }
        if {[dict exists $labels $c]} { set c [dict get $labels $c] }
        lappend parts $c
    }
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
        if {$id == 0 || [dict get $n kind] eq "ref"} continue
        if {![llength [dict get $n kids]]} {
            incr leaves
            if {[dict get $n ply] > $depth} { set depth [dict get $n ply] }
        }
    }
    return [dict create lines $leaves nodes [expr {[dict size $nodes] - 1}] depth $depth]
}
