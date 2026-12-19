### opening_builder.tcl: Opening Builder - the provider that answers from a database.
### Copyright (C) 2026 Tommaso Bergamasco
### SPDX-License-Identifier: GPL-2.0-or-later
###
### ::obuilder::build (opening_builder_core.tcl) asks its provider for the
### moves of a node; this file answers from a Scid database with sc_filter:
### the games that reach a node are the parent's games AND a board search of
### the node's position, so each search runs on a filter that shrinks down
### the line. Design: docs/opening-builder.md.
###
### State lives in the array S for one build at a time:
###   S(base)          the database
###   S(rootFen)       the root position
###   S(f,<path>)      the filter of the node at <path> (a SAN list)
###   S(m,<set>,<path>) the cached answer of `moves`
###   S(lru)           the paths whose filters are held, oldest first
###   S(sets)          set name -> global filter (theory, recent)
###   S(book)          obr | bin when a book is open in BOOK_SLOT
###   S(b,<path>)      the cached answer of `book`
### Filters are released by ::obuilder::tree::finish, and the oldest node
### filters already while building, because each one holds a byte per game
### of the database.

namespace eval ::obuilder::tree {
    variable S
    # Node filters held at once besides the root's; the rest are rebuilt from
    # the nearest held ancestor when asked for again.
    variable MAX_FILTERS 48
    variable progressCmd ""
    # The book slot the builder opens its book in, apart from the Book
    # window's and the annotator's (see the list in tcl/windows/book.tcl).
    variable BOOK_SLOT 6
}

# Opens a build on database `base` from position `rootFen`.
#   params    the core's parameters (color, theoryElo, trendYears)
#   rootFilter  a filter of `base` already holding the games that reach the
#             root (the Tree window's "tree" filter), or "" to search
#   today     the current year, for the recent set (passed in for the tests)
proc ::obuilder::tree::begin {base rootFen params {rootFilter ""} {today ""}} {
    variable S
    finish
    set S(base) $base
    set S(rootFen) $rootFen
    set S(lru) {}
    set S(sets) [dict create]
    set S(params) $params
    if {$today eq ""} { set today [clock format [clock seconds] -format %Y] }
    set f [sc_filter new $base]
    if {$rootFilter ne ""} {
        sc_filter copy $base $f $rootFilter
    } else {
        searchPosition $f {}
    }
    set S(f,) $f
    set side [dict get $params color]
    set elo [dict get $params theoryElo]
    set tf [headerFilter [list -[expr {$side eq "w" ? "welo" : "belo"}] "$elo 4000"]]
    dict set S(sets) theory $tf
    set years [expr {[dict exists $params trendYears] ? [dict get $params trendYears] : 5}]
    set rf [sc_filter new $base]
    sc_filter copy $base $rf $tf
    sc_filter search $base $rf header -filter AND \
        -date "[expr {$today - $years + 1}].01.01 $today.12.31"
    dict set S(sets) recent $rf
    if {[dict exists $params book] && [dict get $params book] ne ""} {
        openBook [dict get $params book]
    }
}

proc ::obuilder::tree::openBook {file} {
    variable S
    variable BOOK_SLOT
    sc_book load $file $BOOK_SLOT
    set S(book) [expr {[string tolower [file extension $file]] eq ".obr" ? "obr" : "bin"}]
}

# The book's moves at `path` for the core (see opening_builder_core.tcl).
proc ::obuilder::tree::book {path} {
    variable S
    variable BOOK_SLOT
    if {![info exists S(book)]} { return {} }
    if {[info exists S(b,$path)]} { return $S(b,$path) }
    set out {}
    atPath $path {
        if {$S(book) eq "obr"} {
            set rows {}
            if {![catch { sc_book obrmoves $BOOK_SLOT } data] && [llength $data] == 3} {
                set rows [lindex $data 2]
            }
            foreach r $rows {
                lassign $r san nag flags hasStats score games w d l elo perf rec
                set colour [::book::obrColour $rec $nag]
                if {$colour ni {green blue red}} { set colour "" }
                lappend out [list $san $nag $colour $games]
            }
        } else {
            set moves {}
            catch { lassign [sc_book moves $BOOK_SLOT] moves }
            foreach {san weight} $moves {
                if {$san ne ""} { lappend out [list $san 0 "" $weight] }
            }
        }
        set res {}
        foreach r $out {
            lassign $r san nag colour weight
            set fen ""
            if {![catch { sc_move addSan $san }]} {
                set fen [sc_pos fen]
                sc_move back
            }
            lappend res [dict create san $san nag $nag colour $colour \
                weight $weight kind $S(book) fen $fen]
        }
        set out $res
    }
    set S(b,$path) $out
    return $out
}

# A new filter of the games that match header criteria `crit`.
proc ::obuilder::tree::headerFilter {crit} {
    variable S
    set f [sc_filter new $S(base)]
    sc_filter search $S(base) $f header -filter RESET {*}$crit
    return $f
}

proc ::obuilder::tree::finish {} {
    variable S
    variable BOOK_SLOT
    if {![info exists S(base)]} { return }
    if {[info exists S(book)]} { catch { sc_book close $BOOK_SLOT } }
    foreach k [array names S f,*] { catch { sc_filter release $S(base) $S($k) } }
    if {[info exists S(sets)]} {
        dict for {name f} $S(sets) { catch { sc_filter release $S(base) $f } }
    }
    array unset S
}

proc ::obuilder::tree::isOpen {} {
    variable S
    return [info exists S(base)]
}

# Plays `path` from the root on a scratch game, runs `script` there and puts
# the user's game back, also on error. sc_game push holds one slot per base,
# so nothing that can pump events may run inside.
proc ::obuilder::tree::atPath {path script} {
    variable S
    sc_game push
    set code [catch {
        sc_game startBoard $S(rootFen)
        foreach san $path { sc_move addSan $san }
        uplevel 1 $script
    } res opts]
    sc_game pop
    return -options $opts $res
}

# Narrows filter f, already holding the parent's games, to the games that
# reach the position at `path`.
proc ::obuilder::tree::searchPosition {f path} {
    variable S
    if {![llength $path]} {
        sc_filter reset $S(base) $f full
    }
    atPath $path {
        sc_filter search $S(base) $f board Exact 0 0 -filter AND
    }
}

# The filter of the node at `path`, from the nearest ancestor held.
proc ::obuilder::tree::filterFor {path} {
    variable S
    variable MAX_FILTERS
    if {[info exists S(f,$path)]} {
        touch $path
        return $S(f,$path)
    }
    set parent [filterFor [lrange $path 0 end-1]]
    set f [sc_filter new $S(base)]
    if {[catch {
        sc_filter copy $S(base) $f $parent
        searchPosition $f $path
    } err opts]} {
        sc_filter release $S(base) $f
        return -options $opts $err
    }
    set S(f,$path) $f
    touch $path
    while {[llength $S(lru)] > $MAX_FILTERS} {
        set old [lindex $S(lru) 0]
        set S(lru) [lrange $S(lru) 1 end]
        sc_filter release $S(base) $S(f,$old)
        unset S(f,$old)
    }
    return $f
}

proc ::obuilder::tree::touch {path} {
    variable S
    if {![llength $path]} { return }
    set i [lsearch -exact $S(lru) $path]
    if {$i >= 0} { set S(lru) [lreplace $S(lru) $i $i] }
    lappend S(lru) $path
}

# Games in the node at `path`.
proc ::obuilder::tree::count {path} {
    variable S
    return [sc_filter count $S(base) [filterFor $path]]
}

# The tree statistics of filter f as the core's move dicts, with the FEN
# and UCI of each move worked out at `path`.
proc ::obuilder::tree::statsOf {f path} {
    variable S
    set rows [sc_filter treestats $S(base) $f]
    set out {}
    atPath $path {
        set fen0 [sc_pos fen]
        foreach r $rows {
            lassign $r san games w d l elo perf
            if {$san eq {[end]}} continue
            set uci ""
            catch { set uci [sc_game SANtoUCI $san] }
            if {[catch { sc_move addSan $san }]} continue
            set fen [sc_pos fen]
            sc_move back
            lappend out [dict create san $san uci $uci fen $fen games $games \
                w $w d $d l $l elo $elo perf $perf]
        }
    }
    return $out
}

proc ::obuilder::tree::moves {path set} {
    variable S
    if {[info exists S(m,$set,$path)]} { return $S(m,$set,$path) }
    set f [filterFor $path]
    if {$set eq "all"} {
        set res [statsOf $f $path]
    } else {
        if {![dict exists $S(sets) $set]} { error "unknown set \"$set\"" }
        set tmp [sc_filter new $S(base)]
        set code [catch {
            sc_filter copy $S(base) $tmp $f
            sc_filter and $S(base) $tmp [dict get $S(sets) $set]
            statsOf $tmp $path
        } res opts]
        sc_filter release $S(base) $tmp
        if {$code} { return -options $opts $res }
    }
    set S(m,$set,$path) $res
    return $res
}

# The FENs of up to n plies of the most played continuation from `path`.
proc ::obuilder::tree::line {path n} {
    set fens {}
    for {set i 0} {$i < $n} {incr i} {
        set best ""
        foreach m [moves $path all] {
            if {$best eq "" || [dict get $m games] > [dict get $best games]} { set best $m }
        }
        if {$best eq ""} break
        lappend fens [dict get $best fen]
        lappend path [dict get $best san]
    }
    return $fens
}

# Candidates for the model game of the node at `path`: the strongest win of
# my side and the strongest draw (highest average Elo, then the most
# recent), as dicts {white welo black belo date result moves}.
proc ::obuilder::tree::model {path} {
    variable S
    set f [filterFor $path]
    set win [expr {[dict get $S(params) color] eq "w" ? "1" : "0"}]
    set out {}
    foreach res [list $win =] {
        set tmp [sc_filter new $S(base)]
        set code [catch {
            sc_filter copy $S(base) $tmp $f
            sc_filter search $S(base) $tmp header -filter AND -result $res
            set rows {}
            if {[sc_filter count $S(base) $tmp]} {
                set rows [sc_base gameslist $S(base) 0 1 $tmp R-d-]
            }
            foreach {id info deleted} $rows {
                lassign $info gnum result moves white welo black belo date
                lappend out [dict create white $white welo [string trim $welo ()] \
                    black $black belo [string trim $belo ()] date $date \
                    result $result moves $moves]
            }
        } err opts]
        sc_filter release $S(base) $tmp
        if {$code} { return -options $opts $err }
    }
    return $out
}

# The provider command the core calls (see opening_builder_core.tcl).
proc ::obuilder::tree::provider {op args} {
    variable progressCmd
    switch -- $op {
        moves { return [moves {*}$args] }
        line { return [line {*}$args] }
        book { return [book {*}$args] }
        model { return [model {*}$args] }
        progress {
            if {$progressCmd eq ""} { return 1 }
            return [{*}$progressCmd {*}$args]
        }
    }
    error "unknown provider operation \"$op\""
}

# Builds a skeleton from the board position of the current game on
# database `base`. Returns the core's result with the PGN added (key pgn).
#   params   the core's parameters
#   info     extra header fields for ::obuilder::pgn (opening, subtitle),
#            and labels, its translations for the comments
#   progress command prefix called with the core's progress dict; returns 0
#            to cancel
#   rootFilter  see ::obuilder::tree::begin
proc ::obuilder::tree::run {base params {info {}} {progress ""} {rootFilter ""}} {
    variable progressCmd
    set rootFen [sc_pos fen]
    set prefix [sc_game moves nonumbers]
    set startFen ""
    set uci [sc_game UCI_currentPos]
    if {[regexp {^position fen (.*?)(?: moves.*)?$} $uci -> sf]} { set startFen $sf }
    set progressCmd $progress
    set code [catch {
        begin $base $rootFen $params $rootFilter
        set res [::obuilder::build ::obuilder::tree::provider $params $rootFen [count {}]]
        dict set info prefix $prefix
        dict set info startFen $startFen
        if {![dict exists $info date]} {
            dict set info date [clock format [clock seconds] -format %Y.%m.%d]
        }
        set labels [expr {[dict exists $info labels] ? [dict get $info labels] : {}}]
        dict set res pgn [::obuilder::pgn $res $info $labels]
        set res
    } res opts]
    finish
    set progressCmd ""
    return -options $opts $res
}
