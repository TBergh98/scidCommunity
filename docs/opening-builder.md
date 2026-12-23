# Opening Builder

**Tools > Opening Builder** builds, from the board position, the skeleton of a
repertoire: one PGN game with variations holding the lines worth studying.
It is modelled on ChessBase's *opening surveys*, and its presets are tuned on
real surveys.

Code: `tcl/tools/opening_builder_core.tcl` (pure Tcl: expansion, PGN),
`tcl/tools/opening_builder.tcl` (the database provider),
`tcl/tools/opening_builder_ui.tcl` (the dialog). Tests:
`tests/tcl/opening_builder_core.tcl` (synthetic positions) and
`tests/tcl/opening_builder_app.tcl` (a generated database, in the app).

## The model

The **root** is the board position; its probability is 1.

- An opponent's reply multiplies the probability by its share among the
  replies: `p(child) = p × share(reply)`. The share is taken among the
  current games of rated opponents ("Which games count").
- My move keeps the probability (`p × 1`): I choose it.

So `p` is the share of games from the root that reach a position, counting
only the opponent's choices. A reply enters the skeleton when `p(child) ≥
pCutoff` and it has at least `minGames` games; below that number its share
is not reliable, which is what stops rare lines.

**The threshold decides where the file branches, not how long a line is**
(`extendMain`, on by default). Where no reply passes the cutoff, the line
goes on with the most played reply, with its own lower `p`, while `p ≥
extendFloor × pCutoff`, until `maxPly` stops it or the reply has fewer than
`extendGames` (and `minGames`) games; it never branches there. As each
reply lowers `p`, a line that was rare to begin with reaches the floor
after a few moves and a main line much later, so the space a line takes
follows its probability; forced moves cost nothing. Without the floor the
lines run until the database has no more games: at Tournament on a
12.6-million-game base, 3...Be7 (2 % of the replies to 1.e4 e5 2.Nf3 Nc6
3.Bc4) went on for 24 plies, to a position with 5 games; with it, for 10.
No count of games or `p` tells where a single survey line ends
("Calibration"), but 105 of the 141 lines of the ChessBase Tournament and
Master surveys made for calibration end above half of their threshold.

My move is the one strong players play most: the "theory" games are those
where my side is rated at least `theoryElo`. When no move there has
`minGamesMine` games, all the games of the database decide.

**Which games count.** A reply's share is its share among the games of the
last `trendYears` years whose opponent is rated at least `replyElo`, drawn
towards its share among all the games by `bayesK` imaginary games:

    share = (n + bayesK · share_all) / (N + bayesK)

with `n` of the `N` current games playing the reply. Where current games
are few, the whole database decides. A big database is half beginners' and
old games, and counting them alike lets in replies that a rated opponent
does not play (3...h6 after 1.e4 e5 2.Nf3 Nc6 3.Bc4: 2.5 % of all the games
of a 12.6-million-game base, 0.2 % of the current ones) or no longer plays
(4...Qe7 after 3...Bc5 4.c3: 3.0 % and 1.0 %). `minGames` still counts all
the games.

**Best-first.** Positions are expanded in order of `p`, so when the line cap
(`maxLines`) is reached the lines left out are the least probable ones,
wherever they are in the tree.

**Every line ends with my move.** A line that stops on my turn (depth,
cutoff, no more replies) gets the move my side plays most there. ChessBase
ends on the opponent's move and leaves the answer open.

**Transpositions.** A position is developed once, where a reader meets it
first (the main line before the variations); every other road to it stops
with a comment `-> 7.Bb2 Nc6 8.e3` (how it goes on), as ChessBase does: in
its surveys 30 positions of 30 with one developed road follow that rule.
While building, a position grows on the first road found, and the moves are
handed over at the end. A second road's `p` and games are added to the node
it joins: if that lets more replies pass the cutoff there, they are added.

**Counting.** A node's games are its parent's games AND a board search of
its position (`sc_filter search ... board ... -filter AND`), so each search
runs on a filter that shrinks down the line. Games that reach a position by
different roads are disjoint sets, so summing at a transposition is exact for
the games that stay inside the tree.

Measured on Lumbra's Gigabase OTB (13.25 M games, laptop) while planning:
a search from scratch takes 7-14 s per position; restricted to the parent's
filter, 1.5 s one move down and 0.04 s three to seven moves down; a whole
survey took 6-75 s (median ~35 s). Node filters hold a byte per game, so at
most `MAX_FILTERS` are kept and the others are rebuilt from an ancestor. The
core gives a node back (`forget`) as soon as nothing below it is left to
expand, and asks for a line's closing move and model game while its games are
still held: the Tournament file of the Italian takes 399 searches instead of
1477, and 20 s instead of 31 on 12.6 million games.

### Progress

The bar shows expanded / (expanded + left), where `left` adds up, over the
open lines, the plies each may still run: 1 + the smallest of ln(games /
minGames), 4 ln(p / (extendFloor x pCutoff)) and the plies up to maxPly. The
progress window works out the expected time from it. On eight builds (three
openings from move 3-5, 1.e4 and the starting position; Club and Tournament,
8-53 s) the bar is on average 5 points of 100 away from the time really
spent; expanded / (expanded + queued), as it was, 24 points: it started near
40 % and stood at 99 % for the last quarter. From the first moves of a game
the bar lags at first, since those positions hold millions of games.

## Styles

A style picks only my moves; the opponent's replies always follow the
probabilities. Every style keeps to the candidates with `minGamesMine`
games and a score of at least `minScore` (the mover's), and never takes a
move a book marks red or `?` / `?!`. Where a style finds no candidate, the
node falls back to Main lines and the dialog says in how many positions.

| Style | Card text | How it is computed |
| --- | --- | --- |
| Main lines | The moves strong players play most | the most played move in the theory games |
| Trending | What strong players choose most in recent years | the highest share among the theory games of the last `trendYears` years |
| Sidelines | Less played but sound moves | a share between `sideMin` and `sideMax` and a quality at least the main move's: cloud evaluation within ~0.3 of the best; else a green, `!` or `!?` book move; else a bayesian score (shrunk by `bayesK` games towards the node's average) and a performance as high |
| Sharp | Complex positions and decisive results | the fewest draws among the `styleCands` most played, with a score of at least `sharpScore`; kings on opposite wings after `lookPlies` half-moves add 0.1 |
| Gambits | Material given for initiative | the most played of the `styleCands` after which, along the most played continuation, my material balance drops by at least a pawn within `lookPlies` half-moves; a score of at least `gambitScore` and, with the cloud evaluation, not worse than about -0.7 |
| Solid | Quiet positions, exchanges, little risk | among the `styleCands` most played with a score of at least `solidScore`, the most draws, where at least a minor piece each was exchanged within `lookPlies` half-moves |

Without a book all styles still work: each has a proxy computed from the
tree (and from the cloud evaluation when it is on).

Where a style picks a move other than the Main lines one, the move gets the
comment `Style: Gambits`, and one-move variations follow it, unless they
are already in the file:

- the Main lines move (`Main lines: 54%, 1200 games`, its score and theory
  games);
- the best over the board: the candidate whose players beat their rating
  (`perf − avgElo`) by at least `otbMargin` (60) more than the other
  candidates' players with `otbGames` games, over at least `otbGames` (50)
  games
  (`Best over the board: scores 12% more than the players' ratings
  predict, compared with the other moves (120 games)`: the Elo margin as
  points from an even game, `100/(1+10^(−margin/400)) − 50`);
- with the cloud evaluation, the engine's best candidate, only when the
  evaluation is at least `refDepth` (30) deep and puts it `refGap` (40)
  centipawns ahead of the second line: a shallow or close opening
  evaluation misleads (`Engine's best: +0.4, 0.5 ahead of the next move at
  depth 38`, from White's view).

These references are not grown and do not count as lines.

## Book

- The dialog offers only OpenBook Rich (`.obr`) books: those open in the Book
  window first, then the others of the books folder. A ChessBase CTG book can
  be converted with **Tools > Convert CTG to OBR** (`sc_book ctg2obr`).
- An OBR move's colour follows `docs/obr_format.md` section 9 (the Book
  window's `::book::obrColour`). A red move, or one with `?`, `??` or `?!`,
  is never chosen by any style. For Sidelines a book that has the position
  decides the quality: green, or `!`, `!!`, `!?`.
- A Polyglot `.bin` is accepted only through "Other...", with the note
  "limited information": a weight above 0 means playable, and for Sidelines
  a book that has the position must give the move some weight. It has no
  NAGs or evaluations.
- Where the database has no games for my closing move, the book gives it
  (green first, then by weight) and the move is commented "book".
- The builder opens its book in slot 6 (`BOOK_SLOT`), apart from the Book
  window's.
- No book is fine: every style has a proxy from the tree.

## Lichess cloud evaluation

On by default in every level: it is free and needs no account. The dialog
says that the positions (FEN) are sent to lichess.org.

- **Sidelines**: a move within `evalMargin` centipawns of the best line is
  sound (this comes before the book and the bayesian score).
- **Gambits**: refused when the move is worse than `gambitEval` for me.
- **End of line**: an evaluation NAG for the position the line ends in, on
  the thresholds of the annotation options (`::informant` +=, +/-, +-):
  `=` `⩲` `±` `+-` and their mirrors.
- **Closing move** where neither the database nor the book has one: the best
  line's first move, commented "cloud evaluation".

Requests go one at a time with a pause (`EVAL_GAP_MS`) through
`::lichess_eval::cloudEvalAsync` (group `obuilder`), and positions the
build will need are queued early, so the network wait overlaps the database
searches. Answers are cached by position for the session; "no evaluation"
(404) is an answer and cached too. A transport failure, an error body (429)
or no answer within `EVAL_TIMEOUT_MS` stops the requests for the rest of the
build, which goes on without them and says so.

## Expected opponents

Off by default (`expectedElo` 0). The share of a reply among the current
games says what is played; the expected opponents' share says what you will
meet. A reply's share is the larger of the two,

    q = max(q_current, q_kernel)

so the option can only add replies. What grows is the file, which the dialog says.

`q_kernel` comes from five Elo bands of the opponent's colour (`BANDS` in
the core: below 1600, 1600-1899, 1900-2199, 2200-2499, 2500 and up; the
provider holds one header filter per band, built once). At each opponent
node the reply's share is taken inside each band, among the games of the
last `trendYears` years and drawn towards all the games as above, and the
shares are averaged with the band weights:

    q_kernel(m) = sum_i w_i · share_i(m)  /  sum_i w_i

over the bands with games. Averaging shares rather
than games corrects for the database's make-up: a base full of masters'
games does not drown the bands near the target. The weight of a band
centred at `c` for a target `t`:

- below the target, a normal curve, `exp(-(c-t)² / (2·133²))`, and nothing
  past 400 points (`sigmaBelow`, `reachBelow`);
- above it a long tail that halves every 200 points (`halfAbove`): stronger
  opponents than expected are met often enough in open tournaments.

The cost is five more tree searches per opponent position.

## Critical replies

With an expected Elo (and `criticals` on, the default), replies of the
expected opponents that fall below the threshold can still enter, with a
short line and a comment naming why. Candidates are the `critCands`
replies with the largest kernel share whose `p` is at least
`critFloor × pCutoff` and that have `minGames` games; at most
`critPerNode` per position and `maxCriticals` per file. The first test
that holds names the reply:

1. **Trap**: who plays it scores well above their rating:
   `perf − avgElo ≥ trapPerf` (150) over at least `trapGames` (10) games.
   Comment `Tricky: its players score 180 Elo above their rating`; my answer is my best scoring move.
2. **The natural answer fails**: my most played answer scores below
   `naturalScore` (45%) and another answer scores better. Comment
   `Tricky: the natural Nxe5 scores only 38%`; the line gives the better answer.
3. **Only move** (cloud evaluation): the best line leads the second by at
   least `onlyGap` (25) win% points, with Lichess' win% of a score,
   `50 + 50·(2/(1+e^(−0.00368208·cp)) − 1)`. Comment `Tricky: only Nf3 holds`.
4. **Mistake** (cloud evaluation), only when it is worth the space: the
   best line gives me at least `errorCp` (200) **and** either
   - the win is quick and not obvious: I am `quickGain` (2) points of
     material up within `quickPlies` (6) plies of the best line, or it
     mates, and the first move neither takes a piece left hanging
     (`::facts::hangingPieces`, tools/comment_facts.tcl) nor is already
     the answer played most with a score of 70% or more; or
   - the position stays sharp after the refutation: another only move two
     plies down the best line, or at most `sharpGames` (30) games with at
     least `sharpDecisive` (70%) decisive results.

   The line follows the best line up to the clear advantage, ending on my
   move. Comment `Mistake: punish it (+2.5)` (from White's view) and the
   NAG `$143` (worse move).

A trivial punishment (a hanging queen taken) stays out. Critical lines are
not grown further.

## Worse replies

Any opponent's reply in the file gets the NAG `$143` (worse move) when,
over at least `weakGames` (50) games, its players beat their rating
(`perf − avgElo`) by at least `weakMargin` (80) less than the players of
the other replies at the position that have `weakGames` games too, weighted
by games (a rare reply's lucky score stays out). A recapture on the square
of my last move is never marked: next to a trap's alternatives it only
looks worse (3...Nd4 4.Nxd4 exd4 against 4...Qg5). The performance
against the rating stands in for a deeper look: a reply that scores badly
only because weaker players choose it is not marked. The comparison is with
the other replies, not with zero: on Lumbra's the players of almost every
Black reply score below their rating (the first move's edge). Critical
replies of the mistake kind get `$143` too.

An only move that recaptures on the square the reply moved to is not a
critical reply: nobody needs told. The book is not asked: an
engine book's red or `?` marks the moves it will not play, main lines among
them (in Hiarcs 15, 5...d6 in the Giuoco Pianissimo is red).

## Parameters

The level fills in every field; changing one shows "Custom".

| Field | Key | What it does |
| --- | --- | --- |
| Probability threshold | `pCutoff` | An opponent's reply is included only if at least this share of the games from the root reaches it. Lower = bigger file. |
| Minimum games | `minGames` | Below this number of games the percentages are not reliable: the line stops. |
| Minimum games for my moves | `minGamesMine` | One of my moves is a candidate only if strong players played it at least this many times. |
| Maximum depth | `maxPly` | Half-moves beyond the root. |
| Maximum lines | `maxLines` | A cap on the number of lines (leaves): the most probable ones stay. |
| Replies per position | `maxReplies` | How many opponent replies at most for each position. |
| My alternatives | `myAlternatives` | Second choices for my side; each starts at `p × altFactor`, so its lines are shorter. |
| Weight of the alternatives | `altFactor` | See above. |
| Theory Elo | `theoryElo` | Who counts as strong when choosing my moves. |
| Recent years | `trendYears` | How many recent years count as current, for the opponent's replies and for the Trending style. |
| Opponents' minimum Elo | `replyElo` | The replies are weighed on the recent games of opponents rated at least this much ("Which games count"); 0 = every opponent. |
| Model games | `modelGames` | Ends every line with the strongest game won by my side (a draw if none was won). |
| Continue lines | `extendMain` | Below the threshold a line goes on with the most played reply instead of stopping. |
| How far lines continue | `extendFloor` | A line goes on below the threshold while its `p` is at least this share of the threshold; default 0.5. Higher = shorter lines, the rare ones first; 0 = up to the maximum depth. |
| Games to continue | `extendGames` | A line goes on below the threshold only while the next reply has at least this many games (and `minGames`); default 3. Neither a games threshold nor a book reproduces where ChessBase stops its lines (calibration notes), so it is tuned by eye. |
| Statistic comments | `statComments` | Adds `p 12% · 3456 games · 54%` (the mover's score) to every move. |
| Expected opponents' Elo | `expectedElo` | 0 = off. Adds the replies usual among opponents around this rating; the file gets bigger. |
| Critical replies | `criticals` | With an expected Elo: rare replies that matter get a short marked line. |

### Presets

| Level | `pCutoff` | `minGames` | `maxPly` | `maxLines` | `theoryElo` | Basis |
| --- | --- | --- | --- | --- | --- | --- |
| Beginner | 0.1 | 20 | 8 | 3 | 2000 | tuned on ChessBase Easy surveys |
| Club | 0.025 | 10 | 16 | 15 | 2200 | geometric mean of Beginner and Tournament |
| Tournament | 0.006 | 3 | 30 | 60 | 2300 | tuned on hand-enriched repertoire files |
| Master | 0.002 | 3 | 40 | 120 | 2450 | extrapolated (a third of Tournament) |

Club and Master are provisional until they are measured on untouched surveys
of those levels. `minGamesMine` equals `minGames`.

## Calibration

For each ChessBase survey the root was the first node of the trunk that
branches (the moves before it only lead there). On Lumbra's Gigabase OTB the
opponent-only `p` of every reply in the database was computed relative to
that root, and the threshold that best separates the replies the survey
**includes** from those the database has but the survey **leaves out** was
searched for.

| Survey (root) | Level | Lines | Depth after root | Best threshold | Errors |
| --- | --- | --- | --- | --- | --- |
| Italian, White | Easy | 4 | 10 | 0.080 | 3/144 |
| Sicilian, White | Easy | 3 | 8 | 0.082 | 3/107 |
| Scotch, Black | Easy | 4 | 14 | 0.095 | 4/151 |
| Italian, Black | Easy | 6 | 14 | 0.041 | 16/175 |
| Pirc Austrian, White | Tournament | 15 | 22 | 0.013 | 15/239 |
| Alekhine Four Pawns, Black | Tournament | 22 | 20 | 0.010 | 18/135 |
| Ponziani, Black | Tournament | 10 | 20 | 0.015 | 18/97 |
| Grünfeld 5.Bf4, Black | Tournament | 20 | 26 | 0.014 | 45/159 |
| Larsen, Black | Tournament | 69 | 19 | 0.011 | 32/153 |
| English 1...a6, Black (root of 184 games) | Master | 24 | 36 | 0.060 | 11/37 |

- On untouched surveys one threshold on the opponent-only `p` explains
  97-98 % of ChessBase's choices.
- Easy / Tournament ≈ 7× (0.08 against 0.012).
- My moves are almost always the most played (85-95 % of the nodes, also in
  the Fashion and Side Lines styles): the style matters mostly in the first
  choices.
- ChessBase goes on with very few games (median 0-40 games at the leaves), so
  `minGames` stays low.
- The Master survey's root is too small to constrain the threshold.

### Tuning the presets

A frozen dump of the reference base around each survey's root (the moves,
games, results, Elo and Elo bands of every node the survey or a low
threshold reaches) stands in for the database, so the builder runs on it
in a second and every preset can be scored. The targets were ChessBase's
Easy surveys for Beginner and, for Tournament, five repertoire files
enriched by hand, about twice as deep as ChessBase's Tournament surveys,
which stay the lower bound. In the scored runs my moves follow the survey
where it has one, so that the score measures what a preset decides (which
replies, how deep, how many lines) apart from the style.

Two scores, on the nodes below the root:

- **node Jaccard** of the skeleton and the survey, without each line's
  closing move;
- **reply F1**: at the opponent's positions in both trees, the replies both
  include against those only one includes, whatever the length of the
  lines.

| Target | Preset | Node Jaccard | Bound | Reply F1 |
| --- | --- | --- | --- | --- |
| Easy surveys (4) | Beginner | 0.51 | 0.80 | 0.82 |
| Enriched files (5) | Tournament | 0.16 | 0.43 | 0.68 |
| ChessBase Tournament surveys (9) | Tournament | 0.20 | 0.60 | 0.67 |

The old presets (0.08 / 16 plies / 8 lines and 0.012 / 30 / 30, lines
stopping at the threshold) scored 0.49 and 0.12 node Jaccard, 0.79 and 0.64
reply F1. "Bound" is the best node Jaccard any fixed
depth could reach with the survey's own branching: lines cut or grown to
one depth. The surveys' lines do not end at a depth, a `p` or a number of
games (no threshold on any of them separates the last move of a line from
the moves that go on), and one reply different from the survey's in a long
line costs every node below it. So the node Jaccard of 0.7 aimed for is out
of reach for the enriched files; the reply F1 is what the threshold
controls, and Tournament's threshold is the one that maximises it there.
`minGames` is not tuned beyond the values above: the values the dump
prefers (around 2000 for Beginner) are counts on a 13-million-game base
and would stop every line on a smaller one.

### Which games count

The same surveys at three levels (Italian for White, French for Black, made
for this purpose) against a 12.6-million-game base: which of the replies
with at least 3 games, the most played one aside, does ChessBase include?
F1 of the best threshold on `p`:

| Games counted | Club | Tournament | Master |
| --- | --- | --- | --- |
| all | 0.72 | 0.65 | 0.66 |
| opponent 1800+, any year | 0.79 | 0.69 | 0.69 |
| last 5 years, any opponent | 0.82 | 0.72 | 0.65 |
| last 5 years, opponent 1800+ | 0.87 | 0.73 | 0.68 |

- The choice is not delicate: 3 to 10 years, 1600 to 2200 and `bayesK` from
  0 to 100 stay within 0.04 of the last row.
- A second threshold on a reply's share relative to the most played one,
  or on its share at the position, adds at most 0.02: it is not used.
- Nine other Tournament surveys, several of them retouched by hand, do not
  tell the four rows apart (0.55 to 0.59).

### How far lines continue

The Italian for White at Tournament, Main lines style, 12.6-million-game
base: plies a line runs after the last position where it branched off
(median), by its `p` there. With the Solid style 0.5 takes the
file from 441 to 406 moves and leaves the medians as they are (7, 5 and 5).

| `extendFloor` | Moves | `p` 3 % and more | 1-3 % | below 1 % |
| --- | --- | --- | --- | --- |
| 0 or 0.1 | 469 | 9 | 7 | 5 |
| 0.25 | 449 | 9 | 7 | 5 |
| 0.5 | 411 | 9 | 6 | 3 |
| 1 | 347 | 9 | 3 | 3 |

## Output

- Tags: `Event "White/Main lines/Tournament"` (colour / style / level),
  `White` the opening's name at the root (ECO book), `Black` the moves to the
  root, `Annotator "Opening Builder"`, `Result "*"`. The moves from the start
  to the root are included; a game that starts from a set-up position gets
  `SetUp` and `FEN`.
- The main line is the most probable; variations follow in order of their
  share at the position.
- **Model game** (`modelGames`, on by default) at the end of every line: the
  strongest game of the line's last node with a result good for my side -
  a win, else a draw, never a loss. Strongest is the highest average Elo,
  then the most recent. Written "Carlsen 2837 - So 2745, 2025 1-0 (75)".
- **Open as new game** (in the Clipbase), **Copy PGN**, **Save PGN**. A
  game opened in the Clipbase can fill a Tree mask with
  `::tree::mask::fillWithGame`.
