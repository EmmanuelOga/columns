# Level audit

An audit of the 15 levels and the endless mode, made with headless play only: scripted players of
different skill play every level many times straight through core.sim, a search looks for winning
lines, and static checks read each level file. Everything here is reproducible with
tools/levelstats.lua (mise run levelstats); the commands are at the end of each section and in
"Reproducing" below. Proposed changes are files in levels-proposed/; levels/ is untouched.

## Method

**Players** (tools/levelstats/players.lua). They act at piece level: when a piece spawns they
choose a resting place (any place the piece can reach, including sliding sideways under an
overhang while it falls) and a rotation; tools/levelstats/play.lua then presses the inputs one tick
at a time: rotation, moves along the top row, then the piece is left to fall by itself for 40 ticks
of "thinking" before soft drops and a hard drop. Weakest first:

* **random**: a uniformly random resting place and rotation.
* **greedy**: the placement that clears most now (selected gems count 30 times a gem), ties to the
  lowest place.
* **planner**: two plies (every placement of this piece, then for the best four every placement of
  the known next piece), valuing gems cleared, cascade rounds, selected gems hit, room at the top,
  pairs that can grow into runs, and how far each selected gem is from being in a run (through
  arrow chains too).
* **rewinder**: the planner; when it loses it goes back 3 pieces (6, 12 when it loses again near the
  same place) and plays on with noise, up to 20 times a game.
* **combo** (experiments only): the planner valuing a cascade round 16 times higher.

Every player is deterministic for a seed; game i of a run uses the same seed, so the same pieces,
for every player. Game time is ticks / 60 and includes the clear animations (42 ticks a round) and
the players' pace (roughly 1.5 to 2 s a piece); pieces are the pace-free measure.

**Measurements** (tools/levelstats/aggregate.lua), per level and player: win / loss (by the rising
floor) / timeout (400 pieces or 20 minutes of game time); pieces and seconds to win (median and
quartiles); the piece at which 25/50/75% of the goal is reached and the longest run of pieces
without progress ("stall"); gems cleared per piece and share of pieces that clear; cascade depth
(share of clearing pieces that set off 2 / 3+ rounds) and cascades per 100 pieces; combo share (the
39 x combo part of the score: about half of any score by construction, since a single run earns 39
combo points, so not informative) and **cascade share** (score earned in rounds after the first);
median stack height; "near death" (pieces after which no column has 6 free rows); "meaningful"
(share of pieces where the best immediate outcome among the placements beats the median one); floor
rises per game; specials seen against used. **Skill against luck**: a two-way decomposition of
log(pieces to win) (a game not won counts as the cap) over the seeds all players played: the share
of variation explained by the player and by the seed.

**Checks** (tools/levelstats/checks.lua): the goal read from checkObjectives (by probing it), the
message against it, unused legend characters, runs already on the map, selected gems and whether a
piece can reach a neighbour, map arrows and what their lines hit, the share of pieces dealt with
each special (20000 drawn exactly as core.sim draws them), the timer.

**Search** (tools/levelstats/search.lua): a beam search (width 40, 150 pieces) over the pieces a
seed deals; with unlimited rewind a person can explore exactly these lines. Every line found is
played again through core.sim with the players' inputs ("confirmed"). No line found within the
budget does not prove a level unsolvable.

## Soundness checks of the shipped levels

#### level 1: checks

- goal (from checkObjectives): 50 gems cleared
- pieces with: a wildcard 0.0%, a burn gem 0.0%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 0.0%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 9 places it can rest

#### level 2: checks

- goal (from checkObjectives): 100 gems cleared
- pieces with: a wildcard 7.0%, a burn gem 0.0%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 7.0%)
- first piece: normal(color=1), wild, normal(color=4); 9 places it can rest

#### level 3: checks

- goal (from checkObjectives): 100 gems cleared
- pieces with: a wildcard 6.8%, a burn gem 0.0%, a bomb 0.0%, an obstacle 2.0%, a counter 0.0% (any special 8.8%)
- first piece: normal(color=1), obstacle, normal(color=4); 9 places it can rest

#### level 4: checks

- goal (from checkObjectives): 200 gems cleared
- message: the message counts "200 matches"; the goal counts gems cleared (levelMatches)
- pieces with: a wildcard 6.8%, a burn gem 0.0%, a bomb 0.0%, an obstacle 2.0%, a counter 0.0% (any special 8.8%)
- first piece: normal(color=1), obstacle, normal(color=4); 9 places it can rest
- timer: the floor rises after 7.3 s without a clear

#### level 5: checks

- goal (from checkObjectives): every selected gem cleared
- selected gems: 6 (6 clears in all, counters included); 0 with a neighbour a piece can reach at the start
- map bomb at (2, 6) pointing r: 1 matchable cells on its line at the start
- map bomb at (8, 6) pointing d: 3 matchable cells on its line at the start
- map bomb at (8, 13) pointing l: 1 matchable cells on its line at the start
- map bomb at (2, 20) pointing u: 1 matchable cells on its line at the start
- map bomb at (8, 20) pointing l: 1 matchable cells on its line at the start
- pieces with: a wildcard 10.2%, a burn gem 0.0%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 10.2%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 21 places it can rest

#### level 6: checks

- goal (from checkObjectives): every selected gem cleared
- selected gems: 3 (3 clears in all, counters included); 0 with a neighbour a piece can reach at the start
- pieces with: a wildcard 9.9%, a burn gem 9.1%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 19.0%)
- first piece: normal(color=1), normal(color=1), burn; 9 places it can rest

#### level 7: checks

- goal (from checkObjectives): every selected gem cleared
- selected gems: 4 (14 clears in all, counters included); 4 with a neighbour a piece can reach at the start
- pieces with: a wildcard 9.9%, a burn gem 9.1%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 19.0%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 9 places it can rest

#### level 8: checks

- goal (from checkObjectives): 200 gems cleared
- pieces with: a wildcard 9.8%, a burn gem 8.5%, a bomb 16.5%, an obstacle 0.0%, a counter 0.0% (any special 32.9%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 9 places it can rest
- timer: the floor rises after 9.2 s without a clear

#### level 9: checks

- goal (from checkObjectives): 50 gems cleared
- pieces with: a wildcard 10.0%, a burn gem 9.4%, a bomb 10.0%, an obstacle 0.0%, a counter 0.0% (any special 27.6%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 9 places it can rest
- timer: the floor rises after 9.2 s without a clear

#### level 10: checks

- goal (from checkObjectives): 50 gems cleared
- pieces with: a wildcard 10.0%, a burn gem 9.4%, a bomb 10.0%, an obstacle 0.0%, a counter 0.0% (any special 27.6%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 9 places it can rest
- timer: the floor rises after 9.2 s without a clear

#### level 11: checks

- goal (from checkObjectives): 50 gems cleared
- pieces with: a wildcard 10.3%, a burn gem 9.1%, a bomb 9.8%, an obstacle 8.2%, a counter 0.0% (any special 35.0%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 12 places it can rest
- timer: the floor rises after 9.2 s without a clear

#### level 12: checks

- goal (from checkObjectives): 100 gems cleared and every selected gem cleared
- message: selected gems are required but the message does not say so
- selected gems: 42 (42 clears in all, counters included); 0 with a neighbour a piece can reach at the start
- pieces with: a wildcard 0.0%, a burn gem 0.0%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 0.0%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 9 places it can rest

#### level 13: checks

- goal (from checkObjectives): every selected gem cleared
- selected gems: 1 (1 clears in all, counters included); 1 with a neighbour a piece can reach at the start
- pieces with: a wildcard 9.9%, a burn gem 9.1%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 19.0%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 17 places it can rest

#### level 14: checks

- goal (from checkObjectives): every selected gem cleared
- selected gems: 3 (6 clears in all, counters included); 3 with a neighbour a piece can reach at the start
- pieces with: a wildcard 9.9%, a burn gem 9.1%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 19.0%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 16 places it can rest

#### level 15: checks

- goal (from checkObjectives): every selected gem cleared
- selected gems: 4 (4 clears in all, counters included); 4 with a neighbour a piece can reach at the start
- pieces with: a wildcard 9.9%, a burn gem 9.1%, a bomb 0.0%, an obstacle 0.0%, a counter 0.0% (any special 19.0%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 13 places it can rest
- timer: the floor rises after 22.0 s without a clear

#### level endless: checks

- goal (from checkObjectives): never won (endless)
- pieces with: a wildcard 10.3%, a burn gem 9.0%, a bomb 8.5%, an obstacle 0.0%, a counter 5.9% (any special 33.7%)
- first piece: normal(color=1), normal(color=1), normal(color=4); 9 places it can rest
- timer: the floor rises after 22.0 s without a clear

Reading the checks:

* **Level 4** says "200 matches"; the goal counts gems cleared (as every level does: levelMatches is
  the number of cleared cells). Levels 1, 2, 3, 8, 9, 10 and 11 say "complete / match / destroy N"
  without a unit or with "matches"; "gems" would be accurate.
* **Level 9**: "diabled". **Level 10**: the name "Non diagonals Disabled". **Level 12**: "bellow",
  and the message asks to "remove all the gems below the obstacles" and clear 100, while
  checkObjectives also demands all **42** selected gems (most of the pile), which the message does
  not mention. The "obstacles" it names are walls; the "one little obstacle" is a pinned gem.
* **Level 3** teaches obstacles, but the map is walls (the letters of LOVE down the left edge) and
  obstacle gems come in 2.0% of pieces (the first piece plus one in fifty): 1.6 obstacles a game.
  There are no burn gems in level 3, so the obstacles that do come never go away.
* **Level 5**: none of the six selected gems has a neighbour a piece can reach; only the bottom-right
  arrow (A) can be cleared by a run, and only after the gem on top of it, inside a pocket four rows
  high entered by sliding twice under walls. Every other selected gem is reached only through the
  arrow chain A -> B -> C -> D -> E -> G. The message does not say where to start.
* **Levels 13, 14, 15** can only be won by moving a piece sideways while it falls, under walls
  (the search and the players do it); no level mentions that a piece can do this.
* No level has unused legend entries or runs on the map at the start; every first piece has room.
* The timers: the floor rises after 7.3 s (level 4), 9.2 s (8 to 11) or 22 s (15, endless) without a
  clear; any clear winds the clock back.

## Results per level (shipped)

Commands: the R1, R2 and solve runs in "Reproducing". Full tables are in the appendix. pcs = pieces,
time in seconds of game time, medians with [quartiles]; luck = share of variation explained by
player / seed.

| level | planner: win, pcs, time | greedy: win, pcs | random: win | luck (player/seed) | verdict |
| --- | --- | --- | --- | --- | --- |
| 1 Beginning | 100%, 21 [21-22], 32 s | 100%, 23 | 94% | 79/7 | works |
| 2 Wildcards | 100%, 38 [37-38], 59 s | 100%, 41 | 75% | 65/12 | dull |
| 3 Obstacles | 100%, 39 [38-40], 59 s | 100%, 45 | 0% | 100/0 | misleading |
| 4 Time constraints | 100%, 72 [72-73], 113 s | 100%, 75 | 0% | 100/0 | dull |
| 5 Arrow Match! | 19%, 9 [9-16], 13 s | 0% | 0% | 13/29 | broken (too hard, luck-driven) |
| 6 Gem Destroyers | 100%, 14 [9-17], 25 s | 100%, 29 | 100% (178 pcs) | 75/8 | works |
| 7 Persistent Gems | 100%, 43 [40-52], 68 s | 100%, 111 | 0% | 91/4 | works |
| 8 Arrow Match Galore | 100%, 72 [72-73], 106 s | 100%, 73 | 81% | 28/25 | dull, luck-driven |
| 9 Diagonals Disabled | 100%, 22 [21-24], 31 s | 100%, 24 | 94% | 49/21 | works (typo) |
| 10 Non diagonals | 100%, 23 [22-24], 31 s | 100%, 26 | 81% | 40/25 | works (name) |
| 11 Long matches | 100%, 28 [27-29], 35 s | 100%, 34 | 38% | 56/19 | works |
| 12 One little obstacle | 13%, 27 [26-27], 39 s | 0% (all timeouts) | 0% | 9/30 | broken / misleading |
| 13 Path | 100%, 4 [3-5], 5 s | 50%, 125 | 0% | 79/9 | too easy, misleading |
| 14 Platform | 100%, 25 [17-44], 38 s | 75%, 187 | 0% | 84/7 | works |
| 15 Tower | 100%, 37 [19-61], 53 s | 0% (timeouts) | 0% | 89/4 | works |
| endless | survives 700 pieces | survives 700 | survives 700 | - | too easy |

**1. Beginning** (50 gems, plain pieces). Teaches matching. 21 planner pieces, 32 s; random play
wins 94% in 64 pieces. Short and forgiving, which is what a first level should be. *Works.*

**2. Let there be wildcards** (100 gems, a wildcard in 7% of pieces). It is level 1 twice over: the
planner needs 38 pieces (59 s) and sees **3.4 wildcards a game**, all of which it uses; random play
still wins 75%. The lesson happens three times. *Dull.*

**3. Let there be obstacles** (100 gems, map of walls, obstacles in 2.0% of pieces). Walls cut the
board to six columns: random play now always loses (0%, at piece 57), greedy and planner win in
45 / 39 pieces. But obstacles: **1.6 seen per game, 0 cleared** (there are no burn gems). The level
is about walls, the message about obstacles. *Misleading.*

**4. Time constraints** (200 gems, floor rises after 7.3 s without a clear). The timer never fires
for the greedy or planning player (**0.0 floor rises a game**); random play loses to the floor in 69%
of games. 72 pieces, **113 s**, the longest level before 8; planner and greedy within 4% (72 / 75):
nothing to decide but where to make the next small run. *Dull.*

**5. Arrow Match!** (6 selected arrow gems). The planner wins **19%** of games (when it wins, in 9
pieces), greedy and random never; the rewinder 25%. The search finds a line for **3 of 8 seeds**
(5, 12 and 20 pieces). Losses come early: median stack 17 of 21 rows, the planner near death after
44% of its pieces, because the map leaves one open column at the top. The level is solved by one
insight (clear the arrow at the bottom right, under its blocker, reached by two slides) and then
by luck in the colours while the single shaft fills. Second hardest level, at position 5. *Broken
(too hard, luck-driven).*

**6. Gem Destroyers** (3 selected gems at the bottom of a 4-row pile, burn gems in 9.1% of pieces).
Planner 14 pieces [9-17], greedy 29, random 178; every burn gem dealt destroys something
(planner 2.2 a game). Short and clearly about the new gem; luck in when burns come (planner IQR /
median 0.57). *Works.*

**7. Some Persistent Gems** (4 selected counters needing 2, 3, 4, 5 clears, each in its own walled
slot). The best skill separation of the set: planner 43, greedy 111, random never (timeout at 400);
player explains 91% of the variation. Every one of the 14 stays is taken off by vertical runs only.
68 s. *Works* (a grind for a person who matches each slot three gems at a time, but the numbers say
planning pays).

**8. Arrow Match Galore** (200 gems, timer 9.2 s, arrows in 16.5% of pieces, burn 8.5%). Planner 72
pieces, greedy 73: **planning gains nothing**; random play wins 81% in 85 pieces. Arrows: 11.3 a game,
10.9 fired; they hit 15 to 32 gems a game whatever the player does. Timer: 0.0 floor rises for
greedy and planner. 106 s, the second longest. *Dull, luck-driven* (player 28%, seed 25%).

**9. Diagonals Disabled** (50 gems, no diagonal runs, timer 9.2 s). Planner 22, greedy 24, random
94%. 31 s. Plays fine; the message misspells "disabled". *Works* (text fix).

**10. Non diagonals Disabled** (50 gems, diagonal runs only). Planner 23, greedy 26, random 81%. 31 s.
*Works* (the name).

**11. Long matches needed** (50 gems, runs of 4). The meaningful share drops to 33% (from 60-90%
elsewhere): few placements make a run of four. Planner 28, greedy 34, random 38% (63% lost to the
floor: the only shipped level where the timer beats someone). 35 s. *Works.*

**12. One little obstacle** (100 gems and 42 selected gems; a pinned gem closes the middle column).
Planner **13%** (when it wins: 27 pieces), greedy and rewinder **0%** (every game times out at 400
pieces with selected gems left: the planner's longest stall is 365 pieces). The search finds a line for **1
of 8** seeds (25 pieces); the best of the others reach 69% to 96%. The last gems sit in two pockets
four rows high under walls, entered sideways only through one column, so one wrong piece in the
pocket costs a long detour. With the message silent about the 42 selected gems, *broken /
misleading.*

**13. Path** (one selected gem at the end of a diagonal corridor). Once the slide under walls is
known, it is the shortest level: planner **4 pieces, 5 s**; search 8 of 8 seeds, median 4. Greedy
wins only 50% (it does not look for the corridor), random never. *Too easy, misleading* (the slide
is the whole level and is never explained).

**14. Platform** (3 selected counters of 2 under a ceiling, entered from the side columns). Planner
25 pieces [17-44], greedy 75% in 187, random 0%; player explains 84%. *Works* (again needs the slide).

**15. Tower** (4 selected gems on a walled tower, timer 22 s). Planner 37 [19-61], greedy and random
never. The timer never fires (0.0 floor rises). A fair final level. *Works.*

**Endless** (timer 22 s, every special). Random play survives **700 pieces** (about 12 minutes) in
every game; so do greedy and planner. There is no pressure and no end; only the score differs.
*Too easy.*

## Across the set

**Difficulty curve** (planner median time to win; greedy and random win rates):

| level | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| planner s | 32 | 59 | 59 | 113 | 13 (19% won) | 25 | 68 | 106 | 31 | 31 | 35 | 39 (13% won) | 5 | 38 | 53 |
| greedy win | 100 | 100 | 100 | 100 | 0 | 100 | 100 | 100 | 100 | 100 | 100 | 0 | 50 | 75 | 0 |
| random win | 94 | 75 | 0 | 0 | 0 | 100 | 0 | 81 | 94 | 81 | 38 | 0 | 0 | 0 | 0 |

Not monotone. Two walls, 5 and 12, each followed by one of the easiest levels (6: random play wins;
13: four pieces). 9 to 11 are a flat, short stretch (31 to 35 s, random wins 38 to 94%). The real
difficulty for players who can plan is in 7, 14 and 15, where greedy play falls behind or fails.

**Where skill shows.** In every level whose goal is a number of gems the planner is within 2 to 18%
of the greedy player (1: 21/23, 2: 38/41, 3: 39/45, 4: 72/75, 8: 72/73, 9: 22/24, 10: 23/26, 11: 28/34
pieces). In the selected-gem levels it is 2.6 to 30 times faster or wins where greedy cannot (7: 43
against 111, 13: 4 against 125, 14: 25 against 187, 15: 37 against never). Counting gems rewards
clearing now, which greedy already does; positions reward planning.

**Mechanics and where they matter.** Wildcards (2): 3.4 a game, all used, change little.
Obstacles (3): 1.6 a game, never removed; burn-on-obstacle (a burn gem on an obstacle clears every
obstacle) is never set up anywhere: in level 11 obstacles come in 8% of pieces with burn gems, and
0 of 2.2 a game were cleared. Timer (4): at the players' pace (1.5 to 2 s a piece) the floor rises
at most 0.1 times a game for greedy and planner in every timed level, except greedy in 11 (0.9);
it is random play that the timer catches. Map arrows (5): the level is the chain. Burn gems (6):
always used, they matter. Counters (7, 14): matter. Arrow pieces (8 to 11): fire 10.9 a game in 8,
about 1.6 to 2.0 in 9 to 11, and clear gems whatever the placement. Run rules (9 to 11): 11 changes play
(fewer meaningful decisions, 33%), 9 and 10 barely. Pinned gem (12): one, cleared in every planner
game. Sliding under walls (13 to 15): decisive, never taught.

**Pacing.** Medians from 5 s (13) to 113 s (4). The two longest levels (4: 113 s, 8: 106 s) are the
two timed gem grinds, the least decisive ones.

**Redundancy.** 2 is 1 at twice the length. 9, 10 and 11 share the piece mix, the timer and the goal
of 50. 4 and 8 are both long timed grinds.

**Missing.** A level that teaches sliding under walls before 13 needs it. Anything about cascades
(the score pays for them; no level asks). A puzzle where rewind is the tool (rewind is the game's
signature). Obstacles that can be removed (burn on obstacle). Counters in pieces (only endless has
them).

## Proposals

Files in levels-proposed/ (same format; lua tools/levelstats.lua --dir levels-proposed loads them in
the game's sandbox). Commands: R4, R4e and R5 in "Reproducing". Before = R1 / R2, after = R4.

| level | change | before | after |
| --- | --- | --- | --- |
| 2 | wildcard 1 in 6 (was 1 in 15), 60 gems (was 100), "gems" | planner 38 pcs / 59 s, 3.4 wild a game, greedy 41, random 75% | planner 23 / 36 s, 4.7 wild a game, greedy 26, random 100% |
| 3 | obstacles 1 in 12 (was 1 in 50), message tells walls from obstacles | 1.6 obstacles a game; planner 39 / 59 s; random 0% | 3.7 a game; planner 40 / 60 s; greedy 49 (was 45); random 6% |
| 4 | clock twice as fast (3.7 s), 120 gems (was 200), message explains the floor | floor rises 0.0 (greedy, planner); planner 72 / 113 s | floor rises 0.9 / 0.6; planner 45 / 69 s; random loses to the floor 94% (was 69%) |
| 5 | trigger arrow open from above, reached by one slide under the top-right box; middle boxes moved left, D fires down-left; message names the trigger | planner 19% won, greedy 0%, search 3/8 seeds | planner 100% in 43 [32-52] (65 s), greedy 63%, random 0%; search 8/8 (median 21); luck 52/22 (was 13/29) |
| 8 | clock twice as fast (4.6 s), 150 gems (was 200) | random 81%; planner 72 = greedy 73; 106 s | random 44% (56% lost to the floor); planner 55, greedy 57; 81 s. Planning still gains nothing: partly fixed |
| 9 | "disabled", "gems" | - | plays as before |
| 10 | name "Diagonals only", message | - | plays as before |
| 12 | selected gems are the six under the walls the message names (was 42); message says so | planner 13%, greedy 0%, search 1/8 | planner 44% (28 pcs when won), greedy 6%, search 5/8 (median 26). Still the hardest level |
| 13 | two selected gems at the end of the path (was one), wildcard 1 in 6, message names the slide | planner 4 pcs / 5 s, search median 4 | planner 11 [9-56] / 17 s, greedy 38%, search 7/8 (median 9). Luck-heavy (planner IQR / median 4.5) |
| endless | obstacles creep in from piece 50 (1 in 30) to 1 in 3 by piece 380; clock 13.8 s (was 22 s) | every player survives 700 pieces | random play dies at piece 410 (median); greedy and planner still survive 700: the ramp separates random from competent play but not yet good from great |

Not changed: 1, 6, 7, 9 and 10 (except text), 11, 14, 15. Suggested order with the new levels:
1, 2, 3, 4, **17**, 5, 6, 7, **18**, 8, 9, 10, 11, **16**, 12, 13, 14, 15.

**New levels**

| level | what for | numbers |
| --- | --- | --- |
| 16 Under the ledge | teaches the slide under walls, nothing else: a shelf over two selected gems | planner 4 pcs / 5 s, greedy 81% in 8, random 0%; player 81% |
| 17 Chain reaction | cascades: four colours, a starting pile picked by search for cascades (15.7% of placements of a random piece on it set off two rounds or more) | 150 gems: planner 42 / 73 s, greedy 43, random 100%; cascades per 100 pieces 27.6 (planner), cascade share of score 39% (level 1: 12.1 and 25%) |
| 18 Six pieces | a puzzle with a fixed sequence of six pieces, then only obstacles: rewind is the tool | the search finds a line that needs all six pieces (confirmed in core.sim); greedy, planner and random never win |

## The combo question

Experiments without changes to core/: levels-proposed/experiments/001 (level 1's rules, six colours)
and 002 (four colours), with objectives the level files cannot state, given by the tool
(--goal). Players: random, greedy, planner, and combo (the planner valuing each cascade round 400
instead of 25). 16 seeds each.

| objective | random | greedy | planner | combo | planner / greedy | luck (player/seed) | meaningful (planner) |
| --- | --- | --- | --- | --- | --: | --- | --: |
| X1: 50 gems, 6 colours (= level 1) | 94%, 65 pcs | 24 | 22 | 23 | 0.92 | 84/4 | 70% |
| X2: 5 cascades, 6 colours | 56%, 77 | 48 | 33 | 31 | 0.69 | 71/7 | 76% |
| X3: one 3-round cascade, 6 colours | 94%, 64 | 111 | 44 | 53 (94%) | 0.40 | 18/35 | 78% |
| X4: 50 gems, 4 colours | 100%, 41 | 21 | 20 | 20 | 0.95 | 91/4 | 71% |
| X5: 5 cascades, 4 colours | 100%, 61 | 52 | 27 | 27 | 0.52 | 77/9 | 74% |
| level 17 (map for cascades, 4 colours, 150 gems) | 100%, 70 | 43 | 42 | - | 0.98 | 91/3 | 87% |

What this says:

* **Stating the goal in cascades separates planning from greedy play** (planner / greedy pieces 0.69
  with six colours, 0.52 with four, against 0.92 to 0.95 for the same rules with a goal in gems),
  without raising the role of the seed (7 to 9%). The number of meaningful decisions moves little
  (70% to 74-76%): pieces offer as many real choices, the goal just rewards looking further.
* **A single long chain is a luck goal** under these rules: random play reaches a 3-round cascade
  faster than greedy play (64 against 111 pieces) and the seed explains more than the player (35%
  against 18%). Messy boards make deep cascades by accident.
* **Four colours raise cascades but not skill.** Cascades per 100 pieces go from 12 to 19 (planner),
  and in level 17 to 28, but with a goal in gems the planner is no faster than greedy (20 against 21;
  42 against 43) and random play always wins.
* **The current score** pays 39 x combo for each run, so a single plain run earns as much in "combo"
  points as in gem points: the combo share is about half of every score, for every player. Score
  from actual cascades (rounds after the first) is 10-22% of the greedy player's score and 17-35% of
  the planner's on the shipped levels (R1), so the score does reward cascades, but no level's goal does.
* The combo planner (cascades valued 16 times more) is barely better than the planner: a two-ply
  search cannot set up cascades it cannot see. A person who builds stairs deliberately might show a
  larger gap; the scripted players cannot.

Experiments that would need core/ changes (not made): (1) **cascades in checkObjectives' view**
(score.combos is kept but not passed): levels could then state "make N cascades", the most
promising emphasis above; small change in core/sim.lua won(). (2) **A multiplier per round instead
of the linear 39 x combo** (for example points x round): expected to make score races reward
deliberate cascades more and plain runs less; with the measured cascade rates (planner 2-3% of
clearing pieces reach 3 rounds) it would mostly widen score gaps between players rather than change
outcomes, unless a level's goal is a score. (3) **Fewer colours as a level setting** rather than a
newPiece trick: same effect as X4/X5.

Recommendation from the evidence: if the game leans towards combos, do it through goals stated in
cascades (with the core change 1) on levels where the map leaves room to build, not through more
colours or single long chains.

## Limits of the method

* **Fun is not measured.** The numbers say where skill pays, where luck rules, where time is spent
  without decisions; not whether it feels good. Slides under walls, the arrow chain of level 5 and
  the 4-row pockets of level 12 are about dexterity and insight that no scripted player models.
* **The planner is too strong where it sees what a person might not**: it knows every reachable
  resting place, including slides under walls a person has to discover (levels 13 to 16 look short
  for it), and the search can explore a seed's pieces freely (a person needs rewind for that).
* **The planner is too weak where planning beyond two pieces matters**: it never deliberately builds
  cascades (combo planner = planner), it fills the shared column in level 12 and level 5 and loses
  where a person who has understood the level would not. The rewinder only rewinds a few pieces on
  a loss; it cannot undo a strategic mistake made 50 pieces earlier, which is how a person would use
  rewind in 12.
* **Pace**: 40 ticks of thinking and fast moves; a slower person meets the timers more often.
  Seconds depend on this; pieces do not.
* **Samples**: 16 seeds per level and player (8 for the rewinder, 8 for the search); quartiles of
  rare wins (levels 5, 12) rest on 2 to 7 games.
* **A human should check by playing**: 5 and its proposal (is the chain readable, is one slide fair at
  position 5?), 12 and its proposal (still the hardest level), 13 and 16 (are slides under walls
  comfortable at a fall of one row per 0.75 s?), 8 (the proposal fixes the timer, not the lack of
  decisions), 18 (is the puzzle fun to rewind?), and endless (the ramp's pace).

## Reproducing

From the repository root, headless (plain Lua, no window). Times on this machine (12 cores) with the
jobs shown; they grow a lot when the machine is busy.

    # checks of every shipped level (2 s)
    lua tools/levelstats.lua --checks --markdown
    # R1: every shipped level, 16 seeds, three players (about 5 minutes with --jobs 6)
    lua tools/levelstats.lua --level 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,endless --games 16 --max-pieces 400 --jobs 6 --player random,greedy,planner --markdown
    # R1e: endless to 700 pieces (about 1 minute)
    lua tools/levelstats.lua --level endless --games 8 --max-pieces 700 --max-minutes 40 --jobs 8 --no-checks --player random,greedy,planner --markdown
    # R2: the rewinder where the planner loses (about 2 minutes)
    lua tools/levelstats.lua --level 5,12 --games 8 --max-pieces 400 --jobs 8 --no-checks --player rewinder --markdown
    # solve: winning lines for the selected-gem levels (about 4 minutes)
    lua tools/levelstats.lua --level 5,6,7,12,13,14,15 --games 8 --jobs 8 --solve --no-checks --markdown
    # R4, R4e, R5: the proposals (about 3, 1 and 2 minutes)
    lua tools/levelstats.lua --dir levels-proposed --level 2,3,4,5,8,12,13,16,17,18 --games 16 --max-pieces 400 --jobs 6 --player random,greedy,planner --markdown
    lua tools/levelstats.lua --dir levels-proposed --level endless --games 8 --max-pieces 700 --max-minutes 40 --jobs 8 --no-checks --player random,greedy,planner --markdown
    lua tools/levelstats.lua --dir levels-proposed --level 5,12,13,18 --games 8 --jobs 4 --solve --no-checks --markdown
    # X1 to X5: the combo experiments (under a minute each)
    lua tools/levelstats.lua --dir levels-proposed/experiments --level 1 --goal gems:50 --games 16 --max-pieces 300 --jobs 3 --no-checks --player random,greedy,planner,combo --markdown
    #   the same with --goal cascades:5, --goal chain:3, then --level 2 with --goal gems:50 and --goal cascades:5

The whole audit takes about 20 minutes of wall time on an idle 12-core machine. mise run levelstats
-- <options> is the same as lua tools/levelstats.lua <options>.

## Appendix: full tables

### R1: shipped levels


#### level 1, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 94% | 6% (0%) | 0% | 64 [60-67] | 66 [63-68] | 65 | 32/42/53 | 15 | 0.85 | 17% | 17%/7% | 4.3 | 56% | 43% | 8.6 | 1% | 89% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 23 [22-24] | 34 [33-35] | 23 | 8/14/19 | 2 | 2.18 | 63% | 9%/0% | 6.1 | 51% | 13% | 1.4 | 0% | 62% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 21 [21-22] | 32 [31-32] | 21 | 8/13/18 | 2 | 2.43 | 62% | 18%/2% | 12.1 | 53% | 25% | 0.7 | 0% | 70% | 0.0 | 0.0 |

skill against luck: the player explains 79% of the variation of log(pieces to win), the seed 7% (16 seeds); planner IQR / median of pieces to win: 0.05

#### level 2, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 75% | 25% (0%) | 0% | 86 [80-86] | 89 [85-91] | 86 | 44/63/76 | 15 | 1.17 | 22% | 15%/10% | 5.4 | 59% | 49% | 10.5 | 2% | 93% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 41 [40-41] | 62 [61-63] | 41 | 14/23/33 | 3 | 2.51 | 70% | 11%/0% | 8.0 | 50% | 14% | 1.6 | 0% | 69% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 38 [37-38] | 59 [58-59] | 38 | 12/20/29 | 2 | 2.68 | 65% | 24%/2% | 16.9 | 54% | 29% | 0.6 | 0% | 74% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 6.1 seen, 5.2 in runs | 3.5 seen, 3.5 in runs | 3.4 seen, 3.4 in runs |

skill against luck: the player explains 65% of the variation of log(pieces to win), the seed 12% (16 seeds); planner IQR / median of pieces to win: 0.03

#### level 3, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (0%) | 0% | - | - | 57 | 40/52/64 | 12 | 0.78 | 18% | 21%/3% | 4.3 | 54% | 31% | 13.3 | 7% | 79% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 45 [41-46] | 65 [63-66] | 45 | 14/23/35 | 3 | 2.30 | 63% | 12%/1% | 8.2 | 52% | 19% | 4.3 | 0% | 61% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 39 [38-40] | 59 [58-61] | 39 | 13/21/31 | 3 | 2.65 | 63% | 23%/3% | 16.1 | 53% | 29% | 2.7 | 0% | 70% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 3.5 seen, 2.2 in runs | 2.5 seen, 2.5 in runs | 2.4 seen, 2.4 in runs |
| obstacles (pieces) | 1.9 seen, 0.0 cleared | 1.7 seen, 0.0 cleared | 1.6 seen, 0.0 cleared |

skill against luck: the player explains 100% of the variation of log(pieces to win), the seed 0% (16 seeds); planner IQR / median of pieces to win: 0.05

#### level 4, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (69%) | 0% | - | - | 52 | 54/68/- | 10 | 0.83 | 18% | 16%/5% | 4.0 | 55% | 36% | 10.2 | 3% | 86% | 1.5 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 75 [74-79] | 115 [114-120] | 75 | 24/41/58 | 3 | 2.64 | 73% | 13%/0% | 9.9 | 51% | 17% | 3.8 | 0% | 72% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 72 [72-73] | 113 [112-113] | 72 | 22/39/55 | 3 | 2.79 | 66% | 24%/3% | 17.9 | 54% | 31% | 2.8 | 0% | 75% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 3.2 seen, 2.7 in runs | 4.6 seen, 4.6 in runs | 4.2 seen, 4.2 in runs |
| obstacles (pieces) | 2.0 seen, 0.0 cleared | 2.4 seen, 0.0 cleared | 2.2 seen, 0.0 cleared |

skill against luck: the player explains 100% of the variation of log(pieces to win), the seed 0% (16 seeds); planner IQR / median of pieces to win: 0.02

#### level 5, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (0%) | 0% | - | - | 32 | -/-/- | 31 | 0.47 | 12% | 6%/0% | 0.8 | 48% | 10% | 18.5 | 14% | 58% | 0.0 | 0.0 |
| greedy | 0% | 100% (0%) | 0% | - | - | 62 | -/-/- | 61 | 1.74 | 47% | 10%/0% | 5.0 | 50% | 14% | 17.4 | 39% | 46% | 0.0 | 0.0 |
| planner | 19% | 75% (0%) | 6% | 9 [9-16] | 13 [12-21] | 186 | 9/9/9 | 185 | 2.60 | 63% | 19%/2% | 13.1 | 52% | 25% | 17.5 | 44% | 70% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 2.8 seen, 1.3 in runs | 5.8 seen, 5.6 in runs | 15.4 seen, 15.2 in runs |
| bombs fired / gems hit | 0.0 / 0.0 | 0.0 / 0.0 | 0.9 / 1.9 |
| map: selected / bombs / counters / pinned | 6/5/0/0 | 6/5/0/0 | 6/5/0/0 |
| selected hits / pinned cleared | 0.0 / 0.0 | 0.0 / 0.0 | 1.1 / 0.0 |

skill against luck: the player explains 13% of the variation of log(pieces to win), the seed 29% (16 seeds); planner IQR / median of pieces to win: 0.78

#### level 6, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 100% | 0% (0%) | 0% | 178 [102-264] | 211 [123-319] | 178 | 49/85/178 | 96 | 2.82 | 29% | 21%/14% | 10.5 | 46% | 54% | 7.0 | 0% | 96% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 29 [16-55] | 48 [27-90] | 29 | 6/15/29 | 13 | 3.41 | 79% | 18%/1% | 15.6 | 46% | 22% | 2.5 | 0% | 77% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 14 [9-17] | 25 [15-29] | 14 | 2/9/14 | 6 | 4.20 | 82% | 31%/4% | 28.3 | 47% | 35% | 2.7 | 0% | 89% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 17.1 seen, 16.4 in runs | 3.4 seen, 3.4 in runs | 1.2 seen, 1.2 in runs |
| burn gems | 17.6 seen, 17.6 destroyed something | 3.9 seen, 3.9 destroyed something | 2.2 seen, 2.2 destroyed something |
| map: selected / bombs / counters / pinned | 3/0/0/0 | 3/0/0/0 | 3/0/0/0 |
| selected hits / pinned cleared | 3.0 / 0.0 | 3.0 / 0.0 | 3.0 / 0.0 |

skill against luck: the player explains 75% of the variation of log(pieces to win), the seed 8% (16 seeds); planner IQR / median of pieces to win: 0.57

#### level 7, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 0% (0%) | 100% | - | - | 401 | 137/265/261 | 128 | 2.79 | 29% | 22%/15% | 10.7 | 46% | 55% | 8.2 | 0% | 95% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 111 [89-132] | 170 [138-204] | 111 | 11/21/58 | 32 | 2.90 | 75% | 13%/0% | 10.4 | 47% | 16% | 3.3 | 0% | 72% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 43 [40-52] | 68 [61-83] | 43 | 6/13/25 | 9 | 2.95 | 71% | 21%/1% | 16.0 | 49% | 24% | 3.1 | 0% | 81% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 38.8 seen, 37.9 in runs | 10.8 seen, 10.8 in runs | 4.2 seen, 4.2 in runs |
| burn gems | 38.6 seen, 38.2 destroyed something | 10.2 seen, 10.0 destroyed something | 3.4 seen, 3.3 destroyed something |
| stays taken off | 6.6 | 10.0 | 10.0 |
| map: selected / bombs / counters / pinned | 4/0/4/0 | 4/0/4/0 | 4/0/4/0 |
| selected hits / pinned cleared | 8.3 / 0.0 | 14.0 / 0.0 | 14.0 / 0.0 |

skill against luck: the player explains 91% of the variation of log(pieces to win), the seed 4% (16 seeds); planner IQR / median of pieces to win: 0.27

#### level 8, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 81% | 19% (19%) | 0% | 85 [81-89] | 98 [93-99] | 84 | 33/51/73 | 11 | 2.30 | 28% | 20%/7% | 7.6 | 43% | 36% | 10.4 | 0% | 91% | 0.7 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 73 [72-74] | 105 [103-106] | 73 | 22/40/57 | 4 | 2.77 | 62% | 17%/1% | 11.3 | 49% | 20% | 6.4 | 0% | 60% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 72 [72-73] | 106 [104-108] | 72 | 21/38/55 | 2 | 2.79 | 66% | 21%/1% | 14.7 | 51% | 25% | 6.0 | 0% | 72% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 8.2 seen, 7.0 in runs | 7.8 seen, 7.8 in runs | 7.6 seen, 7.5 in runs |
| burn gems | 7.6 seen, 7.0 destroyed something | 6.6 seen, 6.4 destroyed something | 6.4 seen, 6.3 destroyed something |
| bombs (pieces) | 12.4 | 11.4 | 11.3 |
| bombs fired / gems hit | 10.0 / 31.6 | 10.9 / 21.2 | 10.9 / 15.1 |

skill against luck: the player explains 28% of the variation of log(pieces to win), the seed 25% (16 seeds); planner IQR / median of pieces to win: 0.02

#### level 9, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 94% | 6% (0%) | 0% | 42 [35-46] | 47 [39-50] | 43 | 21/27/33 | 14 | 1.39 | 19% | 18%/2% | 3.9 | 37% | 30% | 7.5 | 1% | 78% | 1.1 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 24 [23-27] | 34 [32-36] | 24 | 10/16/20 | 4 | 2.12 | 54% | 9%/0% | 5.0 | 46% | 10% | 3.6 | 0% | 51% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 22 [21-24] | 31 [30-34] | 22 | 8/13/18 | 2 | 2.32 | 58% | 18%/0% | 10.6 | 49% | 21% | 2.9 | 0% | 60% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 4.3 seen, 2.3 in runs | 2.1 seen, 2.1 in runs | 1.9 seen, 1.9 in runs |
| burn gems | 3.9 seen, 3.6 destroyed something | 2.2 seen, 2.2 destroyed something | 1.9 seen, 1.8 destroyed something |
| bombs (pieces) | 4.1 | 2.2 | 1.9 |
| bombs fired / gems hit | 1.9 / 6.9 | 2.0 / 3.9 | 1.6 / 3.1 |

skill against luck: the player explains 49% of the variation of log(pieces to win), the seed 21% (16 seeds); planner IQR / median of pieces to win: 0.15

#### level 10, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 81% | 19% (13%) | 0% | 43 [34-46] | 45 [36-48] | 43 | 22/27/33 | 13 | 1.29 | 17% | 20%/4% | 4.1 | 36% | 32% | 9.1 | 1% | 73% | 1.3 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 26 [24-30] | 34 [32-38] | 26 | 11/16/22 | 4 | 1.97 | 45% | 10%/1% | 4.7 | 45% | 16% | 5.8 | 0% | 42% | 0.1 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 23 [22-24] | 31 [31-32] | 23 | 10/14/19 | 3 | 2.21 | 53% | 18%/1% | 9.8 | 49% | 19% | 4.6 | 0% | 58% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 4.0 seen, 2.3 in runs | 2.6 seen, 2.5 in runs | 2.0 seen, 2.0 in runs |
| burn gems | 3.8 seen, 3.3 destroyed something | 2.6 seen, 2.6 destroyed something | 2.0 seen, 2.0 destroyed something |
| bombs (pieces) | 4.0 | 2.1 | 1.8 |
| bombs fired / gems hit | 1.6 / 5.8 | 1.8 / 4.5 | 1.6 / 2.4 |

skill against luck: the player explains 40% of the variation of log(pieces to win), the seed 25% (16 seeds); planner IQR / median of pieces to win: 0.09

#### level 11, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 38% | 63% (63%) | 0% | 35 [34-38] | 36 [36-40] | 38 | 21/28/32 | 18 | 0.83 | 11% | 7%/0% | 0.8 | 18% | 8% | 7.5 | 0% | 35% | 1.2 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 34 [31-43] | 39 [36-46] | 34 | 15/20/26 | 10 | 1.49 | 23% | 10%/2% | 2.7 | 35% | 15% | 5.9 | 1% | 20% | 0.9 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 28 [27-29] | 35 [34-36] | 28 | 12/18/24 | 6 | 1.84 | 33% | 15%/1% | 5.0 | 38% | 17% | 3.2 | 0% | 33% | 0.1 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 4.2 seen, 0.9 in runs | 3.9 seen, 3.2 in runs | 2.9 seen, 2.5 in runs |
| burn gems | 3.3 seen, 2.9 destroyed something | 2.8 seen, 2.8 destroyed something | 2.5 seen, 2.5 destroyed something |
| bombs (pieces) | 3.8 | 3.5 | 2.6 |
| bombs fired / gems hit | 1.1 / 2.2 | 2.0 / 5.9 | 1.7 / 3.9 |
| obstacles (pieces) | 3.2 seen, 0.2 cleared | 3.1 seen, 0.0 cleared | 2.2 seen, 0.0 cleared |

skill against luck: the player explains 56% of the variation of log(pieces to win), the seed 19% (16 seeds); planner IQR / median of pieces to win: 0.07

#### level 12, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (0%) | 0% | - | - | 51 | 43/-/- | 12 | 0.80 | 18% | 15%/6% | 3.7 | 54% | 35% | 15.0 | 10% | 79% | 0.0 | 0.0 |
| greedy | 0% | 0% (0%) | 100% | - | - | 401 | 16/24/35 | 359 | 2.94 | 77% | 16%/1% | 12.7 | 52% | 21% | 11.4 | 0% | 77% | 0.0 | 0.0 |
| planner | 13% | 0% (0%) | 88% | 27 [26-27] | 39 [39-39] | 401 | 9/17/22 | 365 | 2.99 | 71% | 24%/2% | 18.8 | 53% | 30% | 10.1 | 0% | 81% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| map: selected / bombs / counters / pinned | 42/0/0/1 | 42/0/0/1 | 42/0/0/1 |
| selected hits / pinned cleared | 1.4 / 0.2 | 17.5 / 1.0 | 26.7 / 1.0 |

skill against luck: the player explains 9% of the variation of log(pieces to win), the seed 30% (16 seeds); planner IQR / median of pieces to win: 0.02

#### level 13, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 75% (0%) | 25% | - | - | 200 | -/-/- | 199 | 2.50 | 30% | 24%/13% | 10.8 | 45% | 49% | 14.6 | 3% | 91% | 0.0 | 0.0 |
| greedy | 50% | 0% (0%) | 50% | 125 [45-294] | 176 [60-420] | 386 | 125/125/125 | 384 | 2.86 | 69% | 15%/1% | 10.8 | 46% | 19% | 10.3 | 0% | 66% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 4 [3-5] | 5 [4-7] | 4 | 4/4/4 | 2 | 1.50 | 50% | 3%/0% | 1.6 | 46% | 3% | 8.5 | 0% | 44% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 22.5 seen, 21.2 in runs | 27.1 seen, 27.0 in runs | 0.5 seen, 0.4 in runs |
| burn gems | 21.2 seen, 20.5 destroyed something | 25.4 seen, 25.4 destroyed something | 0.3 seen, 0.2 destroyed something |
| map: selected / bombs / counters / pinned | 1/0/0/0 | 1/0/0/0 | 1/0/0/0 |
| selected hits / pinned cleared | 0.0 / 0.0 | 0.5 / 0.0 | 1.0 / 0.0 |

skill against luck: the player explains 79% of the variation of log(pieces to win), the seed 9% (16 seeds); planner IQR / median of pieces to win: 0.64

#### level 14, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 56% (0%) | 44% | - | - | 318 | -/-/- | 247 | 2.58 | 30% | 20%/13% | 9.9 | 45% | 48% | 13.9 | 2% | 92% | 0.0 | 0.0 |
| greedy | 75% | 0% (0%) | 25% | 187 [176-204] | 285 [267-310] | 193 | 17/73/148 | 123 | 2.86 | 70% | 13%/0% | 9.2 | 44% | 14% | 9.5 | 0% | 67% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 25 [17-44] | 38 [27-71] | 25 | 4/7/14 | 9 | 2.72 | 65% | 24%/2% | 17.2 | 50% | 29% | 9.0 | 0% | 76% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 27.3 seen, 25.9 in runs | 22.8 seen, 22.7 in runs | 3.1 seen, 2.9 in runs |
| burn gems | 25.6 seen, 24.7 destroyed something | 22.8 seen, 22.7 destroyed something | 2.5 seen, 2.4 destroyed something |
| stays taken off | 0.1 | 2.9 | 3.0 |
| map: selected / bombs / counters / pinned | 3/0/3/0 | 3/0/3/0 | 3/0/3/0 |
| selected hits / pinned cleared | 0.1 / 0.0 | 5.6 / 0.0 | 6.0 / 0.0 |

skill against luck: the player explains 84% of the variation of log(pieces to win), the seed 7% (16 seeds); planner IQR / median of pieces to win: 1.10

#### level 15, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (6%) | 0% | - | - | 136 | 37/56/- | 94 | 2.24 | 27% | 27%/6% | 9.2 | 39% | 40% | 16.4 | 4% | 87% | 0.0 | 0.0 |
| greedy | 0% | 0% (0%) | 100% | - | - | 401 | 13/29/133 | 303 | 2.85 | 63% | 15%/2% | 10.9 | 44% | 22% | 12.5 | 0% | 60% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 37 [19-61] | 53 [28-95] | 37 | 3/6/12 | 27 | 2.50 | 62% | 21%/2% | 14.3 | 50% | 26% | 12.0 | 0% | 70% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 14.3 seen, 12.6 in runs | 38.8 seen, 38.7 in runs | 4.1 seen, 3.9 in runs |
| burn gems | 13.6 seen, 13.1 destroyed something | 38.6 seen, 38.4 destroyed something | 3.9 seen, 3.8 destroyed something |
| map: selected / bombs / counters / pinned | 4/0/0/0 | 4/0/0/0 | 4/0/0/0 |
| selected hits / pinned cleared | 0.6 / 0.0 | 3.0 / 0.0 | 4.0 / 0.0 |

skill against luck: the player explains 89% of the variation of log(pieces to win), the seed 4% (16 seeds); planner IQR / median of pieces to win: 1.14

#### level endless, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 0% (0%) | 100% | - | - | 401 | -/-/- | 0 | 2.86 | 30% | 22%/13% | 10.4 | 47% | 51% | 6.9 | 0% | 96% | 0.0 | 0.0 |
| greedy | 0% | 0% (0%) | 100% | - | - | 401 | -/-/- | 0 | 3.02 | 75% | 13%/1% | 10.2 | 47% | 15% | 1.7 | 0% | 73% | 0.0 | 0.0 |
| planner | 0% | 0% (0%) | 100% | - | - | 401 | -/-/- | 0 | 3.04 | 71% | 26%/2% | 19.6 | 51% | 29% | 0.8 | 0% | 77% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 41.8 seen, 39.9 in runs | 41.8 seen, 41.7 in runs | 41.8 seen, 41.5 in runs |
| burn gems | 36.3 seen, 35.2 destroyed something | 36.3 seen, 36.2 destroyed something | 36.3 seen, 35.4 destroyed something |
| bombs (pieces) | 31.2 | 31.2 | 31.2 |
| bombs fired / gems hit | 28.9 / 60.3 | 30.9 / 33.7 | 31.0 / 27.8 |
| counters (pieces) | 24.6 | 24.6 | 24.6 |
| stays taken off | 55.7 | 61.6 | 62.7 |

### R1e: endless to 700 pieces

#### level endless, 8 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 0% (0%) | 100% | - | - | 701 | -/-/- | 0 | 2.93 | 30% | 23%/14% | 10.9 | 47% | 52% | 7.1 | 0% | 96% | 0.0 | 0.0 |
| greedy | 0% | 0% (0%) | 100% | - | - | 701 | -/-/- | 0 | 3.04 | 76% | 13%/1% | 10.6 | 48% | 16% | 1.7 | 0% | 73% | 0.0 | 0.0 |
| planner | 0% | 0% (0%) | 100% | - | - | 701 | -/-/- | 0 | 3.05 | 71% | 26%/2% | 19.7 | 51% | 29% | 0.8 | 0% | 78% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 75.4 seen, 71.6 in runs | 75.4 seen, 75.4 in runs | 75.4 seen, 75.2 in runs |
| burn gems | 63.6 seen, 61.9 destroyed something | 63.6 seen, 63.0 destroyed something | 63.6 seen, 62.2 destroyed something |
| bombs (pieces) | 54.1 | 54.1 | 54.1 |
| bombs fired / gems hit | 51.5 / 112.1 | 53.8 / 62.6 | 53.6 / 50.0 |
| counters (pieces) | 43.1 | 43.1 | 43.1 |
| stays taken off | 101.2 | 108.6 | 109.0 |

### R2: rewinder

#### level 5, 8 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| rewinder | 25% | 38% (0%) | 38% | 16 [12-19] | 21 [17-25] | 297 | 16/16/16 | 296 | 2.77 | 67% | 18%/2% | 13.5 | 52% | 25% | 17.7 | 56% | 75% | 0.0 | 12.0 |

| per game | rewinder |
| --- | --: |
| wildcards | 24.0 seen, 23.9 in runs |
| bombs fired / gems hit | 1.2 / 2.4 |
| map: selected / bombs / counters / pinned | 6/5/0/0 |
| selected hits / pinned cleared | 1.5 / 0.0 |

#### level 12, 8 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| rewinder | 0% | 0% (0%) | 100% | - | - | 401 | 9/18/23 | 366 | 2.98 | 71% | 25%/2% | 19.1 | 53% | 30% | 10.1 | 0% | 80% | 0.0 | 0.0 |

| per game | rewinder |
| --- | --: |
| map: selected / bombs / counters / pinned | 42/0/0/1 |
| selected hits / pinned cleared | 25.0 / 1.0 |

### Search on the shipped levels

#### level 5: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | no | - | - | 0% at piece 0 | 54.0 |
| 100005 | no | - | - | 0% at piece 0 | 49.9 |
| 100006 | no | - | - | 0% at piece 0 | 51.7 |
| 100007 | yes | 12 | yes | - | 5.0 |
| 100008 | no | - | - | 0% at piece 0 | 55.4 |
| 100009 | yes | 20 | yes | - | 8.1 |
| 100010 | yes | 5 | yes | - | 1.7 |
| 100011 | no | - | - | 0% at piece 0 | 55.3 |

lines found for 3 of 8 seeds; median pieces 12

#### level 6: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 6 | yes | - | 1.5 |
| 100005 | yes | 6 | yes | - | 1.6 |
| 100006 | yes | 15 | yes | - | 4.8 |
| 100007 | yes | 6 | yes | - | 2.8 |
| 100008 | yes | 11 | yes | - | 3.4 |
| 100009 | yes | 9 | yes | - | 2.7 |
| 100010 | yes | 10 | yes | - | 2.6 |
| 100011 | yes | 10 | yes | - | 3.0 |

lines found for 8 of 8 seeds; median pieces 10

#### level 7: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 25 | yes | - | 8.4 |
| 100005 | yes | 27 | yes | - | 12.3 |
| 100006 | yes | 28 | yes | - | 8.3 |
| 100007 | yes | 25 | yes | - | 10.4 |
| 100008 | yes | 32 | yes | - | 10.0 |
| 100009 | yes | 41 | yes | - | 13.0 |
| 100010 | yes | 25 | yes | - | 9.8 |
| 100011 | yes | 21 | yes | - | 7.9 |

lines found for 8 of 8 seeds; median pieces 26

#### level 12: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | no | - | - | 71% at piece 34 | 69.4 |
| 100005 | no | - | - | 80% at piece 123 | 64.3 |
| 100006 | no | - | - | 83% at piece 30 | 58.4 |
| 100007 | yes | 25 | yes | - | 4.5 |
| 100008 | no | - | - | 95% at piece 36 | 53.4 |
| 100009 | no | - | - | 96% at piece 28 | 48.6 |
| 100010 | no | - | - | 95% at piece 93 | 47.3 |
| 100011 | no | - | - | 69% at piece 36 | 71.5 |

lines found for 1 of 8 seeds; median pieces 25

#### level 13: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 4 | yes | - | 0.6 |
| 100005 | yes | 6 | yes | - | 1.3 |
| 100006 | yes | 5 | yes | - | 0.9 |
| 100007 | yes | 5 | yes | - | 2.8 |
| 100008 | yes | 2 | yes | - | 0.0 |
| 100009 | yes | 3 | yes | - | 0.3 |
| 100010 | yes | 1 | yes | - | 0.0 |
| 100011 | yes | 3 | yes | - | 0.3 |

lines found for 8 of 8 seeds; median pieces 4

#### level 14: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 14 | yes | - | 6.0 |
| 100005 | yes | 21 | yes | - | 10.2 |
| 100006 | yes | 48 | yes | - | 18.1 |
| 100007 | yes | 17 | yes | - | 10.3 |
| 100008 | yes | 17 | yes | - | 6.8 |
| 100009 | yes | 25 | yes | - | 12.7 |
| 100010 | yes | 11 | yes | - | 5.3 |
| 100011 | yes | 13 | yes | - | 6.0 |

lines found for 8 of 8 seeds; median pieces 17

#### level 15: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 13 | yes | - | 4.7 |
| 100005 | yes | 13 | yes | - | 4.5 |
| 100006 | yes | 12 | yes | - | 2.9 |
| 100007 | yes | 11 | yes | - | 4.2 |
| 100008 | yes | 17 | yes | - | 4.8 |
| 100009 | yes | 30 | yes | - | 11.5 |
| 100010 | yes | 14 | yes | - | 6.8 |
| 100011 | yes | 10 | yes | - | 3.4 |

lines found for 8 of 8 seeds; median pieces 13

### R4: proposals


#### level 2, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 100% | 0% (0%) | 0% | 63 [52-68] | 67 [60-70] | 63 | 24/38/46 | 11 | 1.06 | 23% | 10%/6% | 3.7 | 54% | 34% | 7.3 | 0% | 92% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 26 [25-27] | 38 [38-40] | 26 | 8/14/20 | 2 | 2.39 | 67% | 9%/0% | 6.6 | 50% | 12% | 1.1 | 0% | 66% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 23 [23-24] | 36 [35-37] | 23 | 7/13/18 | 2 | 2.63 | 63% | 25%/1% | 15.9 | 52% | 25% | 0.3 | 0% | 72% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 9.7 seen, 7.9 in runs | 5.0 seen, 4.9 in runs | 4.7 seen, 4.6 in runs |

skill against luck: the player explains 93% of the variation of log(pieces to win), the seed 2% (16 seeds); planner IQR / median of pieces to win: 0.04

#### level 3, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 6% | 94% (0%) | 0% | 74 [74-74] | 75 [75-75] | 58 | 40/55/63 | 12 | 0.79 | 19% | 18%/2% | 3.8 | 52% | 24% | 13.3 | 8% | 76% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 49 [43-52] | 67 [63-72] | 49 | 16/24/34 | 3 | 2.11 | 57% | 12%/2% | 7.7 | 51% | 19% | 5.0 | 0% | 56% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 40 [39-41] | 60 [60-62] | 40 | 13/22/31 | 3 | 2.53 | 61% | 23%/3% | 15.8 | 54% | 30% | 3.0 | 0% | 69% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 3.6 seen, 2.6 in runs | 2.6 seen, 2.6 in runs | 2.4 seen, 2.4 in runs |
| obstacles (pieces) | 5.4 seen, 0.0 cleared | 4.4 seen, 0.0 cleared | 3.7 seen, 0.0 cleared |

skill against luck: the player explains 94% of the variation of log(pieces to win), the seed 2% (16 seeds); planner IQR / median of pieces to win: 0.06

#### level 4, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (94%) | 0% | - | - | 37 | 31/51/- | 10 | 0.69 | 17% | 13%/3% | 2.8 | 52% | 25% | 9.5 | 1% | 83% | 4.8 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 48 [47-50] | 73 [71-75] | 48 | 16/28/39 | 3 | 2.51 | 70% | 13%/0% | 9.0 | 51% | 16% | 4.2 | 0% | 69% | 0.9 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 45 [45-46] | 69 [68-71] | 45 | 15/25/35 | 2 | 2.71 | 64% | 26%/3% | 18.3 | 54% | 33% | 3.0 | 0% | 72% | 0.6 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 2.4 seen, 1.4 in runs | 2.8 seen, 2.8 in runs | 2.6 seen, 2.6 in runs |
| obstacles (pieces) | 1.6 seen, 0.0 cleared | 1.8 seen, 0.0 cleared | 1.7 seen, 0.0 cleared |

skill against luck: the player explains 100% of the variation of log(pieces to win), the seed 0% (16 seeds); planner IQR / median of pieces to win: 0.03

#### level 5, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (0%) | 0% | - | - | 44 | -/-/- | 43 | 0.74 | 18% | 10%/6% | 2.8 | 52% | 29% | 18.8 | 9% | 75% | 0.0 | 0.0 |
| greedy | 63% | 38% (0%) | 0% | 34 [22-46] | 52 [32-69] | 47 | 34/34/34 | 45 | 2.51 | 67% | 12%/1% | 8.5 | 51% | 16% | 17.1 | 10% | 66% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 43 [32-52] | 65 [47-81] | 43 | 43/43/43 | 41 | 2.88 | 67% | 19%/1% | 13.4 | 53% | 23% | 17.0 | 0% | 77% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 3.7 seen, 2.6 in runs | 6.6 seen, 6.5 in runs | 4.4 seen, 4.3 in runs |
| bombs fired / gems hit | 0.0 / 0.0 | 3.1 / 5.5 | 5.0 / 9.8 |
| map: selected / bombs / counters / pinned | 6/5/0/0 | 6/5/0/0 | 6/5/0/0 |
| selected hits / pinned cleared | 0.0 / 0.0 | 3.8 / 0.0 | 6.0 / 0.0 |

skill against luck: the player explains 52% of the variation of log(pieces to win), the seed 22% (16 seeds); planner IQR / median of pieces to win: 0.48

#### level 8, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 44% | 56% (56%) | 0% | 69 [66-71] | 77 [74-78] | 64 | 27/42/57 | 10 | 2.03 | 28% | 19%/6% | 7.0 | 43% | 36% | 11.3 | 0% | 89% | 3.1 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 57 [56-57] | 80 [78-81] | 57 | 18/32/44 | 4 | 2.70 | 61% | 17%/1% | 11.0 | 49% | 20% | 6.6 | 0% | 59% | 0.4 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 55 [54-55] | 81 [79-82] | 55 | 17/29/42 | 2 | 2.77 | 66% | 22%/1% | 14.8 | 51% | 24% | 6.0 | 0% | 72% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 5.8 seen, 5.0 in runs | 6.1 seen, 6.1 in runs | 5.7 seen, 5.7 in runs |
| burn gems | 5.4 seen, 4.8 destroyed something | 4.9 seen, 4.8 destroyed something | 4.9 seen, 4.9 destroyed something |
| bombs (pieces) | 8.9 | 8.9 | 8.6 |
| bombs fired / gems hit | 5.8 / 16.5 | 8.3 / 16.0 | 8.3 / 11.9 |

skill against luck: the player explains 55% of the variation of log(pieces to win), the seed 15% (16 seeds); planner IQR / median of pieces to win: 0.02

#### level 12, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (0%) | 0% | - | - | 51 | 48/-/- | 12 | 0.80 | 18% | 15%/6% | 3.7 | 54% | 35% | 15.0 | 10% | 79% | 0.0 | 0.0 |
| greedy | 6% | 0% (0%) | 94% | 31 [31-31] | 43 [43-43] | 401 | 21/41/28 | 359 | 2.94 | 77% | 15%/1% | 12.5 | 52% | 21% | 11.4 | 0% | 77% | 0.0 | 0.0 |
| planner | 44% | 0% (0%) | 56% | 28 [28-29] | 41 [41-44] | 401 | 9/13/18 | 300 | 3.01 | 71% | 24%/2% | 18.4 | 53% | 30% | 10.1 | 0% | 80% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| map: selected / bombs / counters / pinned | 6/0/0/1 | 6/0/0/1 | 6/0/0/1 |
| selected hits / pinned cleared | 0.0 / 0.2 | 0.9 / 1.0 | 3.9 / 1.0 |

skill against luck: the player explains 27% of the variation of log(pieces to win), the seed 30% (16 seeds); planner IQR / median of pieces to win: 0.04

#### level 13, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 63% (0%) | 38% | - | - | 223 | 163/163/- | 222 | 2.55 | 32% | 22%/11% | 10.5 | 46% | 47% | 14.7 | 3% | 93% | 0.0 | 0.0 |
| greedy | 38% | 0% (0%) | 63% | 321 [258-377] | 454 [363-537] | 401 | 161/161/321 | 290 | 2.87 | 70% | 13%/1% | 10.0 | 46% | 17% | 10.3 | 0% | 67% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 11 [9-56] | 17 [12-79] | 11 | 3/3/11 | 8 | 2.78 | 66% | 22%/2% | 15.3 | 49% | 25% | 9.5 | 0% | 71% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 44.0 seen, 42.2 in runs | 63.3 seen, 63.2 in runs | 9.9 seen, 9.9 in runs |
| burn gems | 20.1 seen, 19.8 destroyed something | 30.7 seen, 30.6 destroyed something | 5.1 seen, 4.9 destroyed something |
| map: selected / bombs / counters / pinned | 2/0/0/0 | 2/0/0/0 | 2/0/0/0 |
| selected hits / pinned cleared | 0.1 / 0.0 | 1.1 / 0.0 | 2.0 / 0.0 |

skill against luck: the player explains 74% of the variation of log(pieces to win), the seed 10% (16 seeds); planner IQR / median of pieces to win: 4.50

#### level 16, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (0%) | 0% | - | - | 76 | 11/11/- | 75 | 1.14 | 23% | 18%/6% | 5.5 | 55% | 39% | 13.7 | 8% | 89% | 0.0 | 0.0 |
| greedy | 81% | 0% (0%) | 19% | 8 [5-11] | 11 [7-16] | 9 | 2/2/8 | 6 | 2.79 | 74% | 15%/1% | 11.8 | 52% | 21% | 8.9 | 0% | 73% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 4 [3-5] | 5 [5-8] | 4 | 2/2/4 | 1 | 2.21 | 63% | 7%/0% | 4.4 | 49% | 8% | 7.0 | 0% | 69% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 8.7 seen, 7.2 in runs | 8.2 seen, 8.2 in runs | 0.6 seen, 0.6 in runs |
| map: selected / bombs / counters / pinned | 2/0/0/0 | 2/0/0/0 | 2/0/0/0 |
| selected hits / pinned cleared | 0.1 / 0.0 | 1.8 / 0.0 | 2.0 / 0.0 |

skill against luck: the player explains 81% of the variation of log(pieces to win), the seed 6% (16 seeds); planner IQR / median of pieces to win: 0.64

#### level 17, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 100% | 0% (0%) | 0% | 70 [68-77] | 88 [86-93] | 70 | 23/43/56 | 9 | 2.18 | 31% | 20%/18% | 11.8 | 62% | 64% | 7.6 | 0% | 99% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 43 [43-43] | 73 [73-75] | 43 | 7/18/31 | 2 | 3.50 | 85% | 20%/2% | 18.9 | 53% | 27% | 1.1 | 0% | 84% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 42 [42-42] | 73 [71-74] | 42 | 7/18/30 | 2 | 3.62 | 77% | 31%/5% | 27.6 | 55% | 39% | 0.6 | 0% | 87% | 0.0 | 0.0 |

skill against luck: the player explains 91% of the variation of log(pieces to win), the seed 3% (16 seeds); planner IQR / median of pieces to win: 0.01

#### level 18, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (0%) | 0% | - | - | 57 | -/-/- | 56 | 0.02 | 1% | 0%/0% | 0.0 | 50% | 0% | 11.3 | 6% | 8% | 0.0 | 0.0 |
| greedy | 0% | 100% (0%) | 0% | - | - | 64 | 2/-/- | 62 | 0.28 | 6% | 25%/0% | 1.6 | 54% | 23% | 10.4 | 17% | 6% | 0.0 | 0.0 |
| planner | 0% | 100% (0%) | 0% | - | - | 62 | 2/4/- | 58 | 0.19 | 5% | 33%/0% | 1.6 | 56% | 33% | 11.1 | 18% | 8% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| obstacles (pieces) | 154.5 seen, 0.0 cleared | 174.0 seen, 0.0 cleared | 168.0 seen, 0.0 cleared |
| map: selected / bombs / counters / pinned | 3/0/0/0 | 3/0/0/0 | 3/0/0/0 |
| selected hits / pinned cleared | 0.0 / 0.0 | 1.0 / 0.0 | 2.0 / 0.0 |

### R4e: proposed endless

#### level endless, 8 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 0% | 100% (25%) | 0% | - | - | 410 | -/-/- | 0 | 2.63 | 27% | 24%/13% | 9.7 | 46% | 51% | 9.2 | 2% | 92% | 0.4 | 0.0 |
| greedy | 0% | 0% (0%) | 100% | - | - | 701 | -/-/- | 0 | 2.99 | 69% | 13%/1% | 10.1 | 47% | 19% | 3.2 | 0% | 67% | 0.0 | 0.0 |
| planner | 0% | 0% (0%) | 100% | - | - | 701 | -/-/- | 0 | 3.02 | 68% | 24%/2% | 17.4 | 50% | 28% | 1.8 | 0% | 74% | 0.0 | 0.0 |

| per game | random | greedy | planner |
| --- | --: | --: | --: |
| wildcards | 38.0 seen, 37.1 in runs | 55.4 seen, 55.1 in runs | 55.4 seen, 55.1 in runs |
| burn gems | 33.5 seen, 32.6 destroyed something | 51.6 seen, 51.5 destroyed something | 51.6 seen, 51.5 destroyed something |
| bombs (pieces) | 28.9 | 46.0 | 46.0 |
| bombs fired / gems hit | 26.0 / 55.1 | 45.4 / 56.8 | 45.9 / 48.1 |
| counters (pieces) | 23.9 | 34.5 | 34.5 |
| stays taken off | 50.5 | 84.0 | 86.1 |
| obstacles (pieces) | 44.4 seen, 2.0 cleared | 142.1 seen, 134.1 cleared | 142.1 seen, 135.0 cleared |

### R5: search on the proposals

#### level 5: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 45 | yes | - | 22.0 |
| 100008 | yes | 22 | yes | - | 9.2 |
| 100005 | yes | 11 | yes | - | 5.7 |
| 100009 | yes | 20 | yes | - | 8.4 |
| 100006 | yes | 35 | yes | - | 16.9 |
| 100010 | yes | 5 | yes | - | 1.6 |
| 100007 | yes | 9 | yes | - | 3.5 |
| 100011 | yes | 22 | yes | - | 13.4 |

lines found for 8 of 8 seeds; median pieces 21

#### level 12: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 26 | yes | - | 7.8 |
| 100008 | yes | 32 | yes | - | 9.8 |
| 100005 | yes | 26 | yes | - | 6.5 |
| 100009 | no | - | - | 92% at piece 28 | 47.4 |
| 100006 | no | - | - | 75% at piece 32 | 51.6 |
| 100010 | yes | 26 | yes | - | 4.1 |
| 100007 | yes | 25 | yes | - | 3.7 |
| 100011 | no | - | - | 50% at piece 35 | 52.6 |

lines found for 5 of 8 seeds; median pieces 26

#### level 13: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 6 | yes | - | 1.4 |
| 100008 | no | - | - | 50% at piece 2 | 61.5 |
| 100005 | yes | 9 | yes | - | 6.7 |
| 100009 | yes | 13 | yes | - | 5.8 |
| 100006 | yes | 5 | yes | - | 0.9 |
| 100010 | yes | 10 | yes | - | 2.4 |
| 100007 | yes | 12 | yes | - | 4.6 |
| 100011 | yes | 6 | yes | - | 2.9 |

lines found for 7 of 8 seeds; median pieces 9

#### level 18: search for a winning line, beam 40, 8 seeds

| seed | line found | pieces | confirmed in core.sim | best progress (no line) | cpu s |
| --- | --: | --: | --: | --: | --: |
| 100004 | yes | 6 | yes | - | 1.1 |
| 100008 | yes | 6 | yes | - | 1.1 |
| 100005 | yes | 6 | yes | - | 1.1 |
| 100009 | yes | 6 | yes | - | 1.1 |
| 100006 | yes | 6 | yes | - | 1.1 |
| 100010 | yes | 6 | yes | - | 1.1 |
| 100007 | yes | 6 | yes | - | 1.1 |
| 100011 | yes | 6 | yes | - | 1.1 |

lines found for 8 of 8 seeds; median pieces 6

### X1 to X5: combo experiments

##### X1

#### level 1, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 94% | 6% (0%) | 0% | 65 [61-68] | 66 [63-68] | 66 | -/-/- | 0 | 0.85 | 17% | 17%/7% | 4.3 | 56% | 43% | 8.6 | 1% | 89% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 24 [23-25] | 34 [33-35] | 24 | -/-/- | 0 | 2.18 | 63% | 9%/0% | 6.1 | 51% | 13% | 1.4 | 0% | 62% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 22 [22-23] | 32 [31-32] | 22 | -/-/- | 0 | 2.43 | 62% | 18%/2% | 12.1 | 53% | 25% | 0.7 | 0% | 70% | 0.0 | 0.0 |
| combo | 100% | 0% (0%) | 0% | 23 [22-23] | 32 [32-33] | 23 | -/-/- | 0 | 2.41 | 61% | 21%/1% | 13.7 | 53% | 26% | 0.8 | 0% | 70% | 0.0 | 0.0 |

skill against luck: the player explains 84% of the variation of log(pieces to win), the seed 4% (16 seeds); planner IQR / median of pieces to win: 0.05

##### X2

#### level 1, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 56% | 44% (0%) | 0% | 77 [74-83] | 81 [79-84] | 84 | -/-/- | 0 | 1.07 | 20% | 16%/10% | 5.2 | 56% | 46% | 10.7 | 4% | 89% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 48 [45-65] | 72 [66-100] | 48 | -/-/- | 0 | 2.56 | 70% | 13%/1% | 9.7 | 51% | 17% | 2.0 | 0% | 69% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 33 [31-36] | 49 [45-54] | 33 | -/-/- | 0 | 2.66 | 65% | 21%/2% | 15.0 | 53% | 27% | 0.9 | 0% | 76% | 0.0 | 0.0 |
| combo | 100% | 0% (0%) | 0% | 31 [27-33] | 47 [39-50] | 31 | -/-/- | 0 | 2.61 | 64% | 24%/2% | 16.9 | 54% | 29% | 0.9 | 0% | 74% | 0.0 | 0.0 |

skill against luck: the player explains 71% of the variation of log(pieces to win), the seed 7% (16 seeds); planner IQR / median of pieces to win: 0.15

##### X3

#### level 1, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 94% | 6% (0%) | 0% | 64 [45-70] | 63 [47-68] | 64 | -/-/- | 0 | 0.93 | 18% | 15%/9% | 4.5 | 57% | 45% | 8.6 | 1% | 89% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 111 [74-175] | 174 [115-274] | 111 | -/-/- | 0 | 2.77 | 75% | 13%/1% | 10.8 | 52% | 19% | 2.5 | 0% | 75% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 44 [28-57] | 67 [39-89] | 44 | -/-/- | 0 | 2.83 | 69% | 23%/3% | 17.3 | 54% | 29% | 1.0 | 0% | 78% | 0.0 | 0.0 |
| combo | 94% | 0% (0%) | 6% | 53 [27-63] | 82 [39-97] | 54 | -/-/- | 0 | 2.82 | 69% | 25%/2% | 18.3 | 54% | 30% | 1.2 | 0% | 79% | 0.0 | 0.0 |

skill against luck: the player explains 18% of the variation of log(pieces to win), the seed 35% (16 seeds); planner IQR / median of pieces to win: 0.67

##### X4

#### level 2, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 100% | 0% (0%) | 0% | 41 [36-45] | 47 [43-51] | 41 | -/-/- | 0 | 1.48 | 27% | 15%/7% | 5.9 | 57% | 47% | 4.3 | 0% | 90% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 21 [20-21] | 30 [29-31] | 21 | -/-/- | 0 | 2.64 | 72% | 12%/0% | 8.3 | 50% | 14% | 0.4 | 0% | 69% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 20 [20-20] | 30 [29-30] | 20 | -/-/- | 0 | 2.74 | 63% | 28%/2% | 19.1 | 54% | 30% | 0.0 | 0% | 71% | 0.0 | 0.0 |
| combo | 100% | 0% (0%) | 0% | 20 [20-20] | 30 [29-30] | 20 | -/-/- | 0 | 2.74 | 63% | 29%/2% | 19.7 | 53% | 31% | 0.1 | 0% | 71% | 0.0 | 0.0 |

skill against luck: the player explains 91% of the variation of log(pieces to win), the seed 4% (16 seeds); planner IQR / median of pieces to win: 0.00

##### X5

#### level 2, 16 games per player, seed 1, pace 40

| player | win | lost (floor) | timeout | pieces to win [IQR] | time to win s [IQR] | pieces played | 25/50/75% at piece | longest stall | gems/piece | clearing pieces | cascades 2/3+ | cascades /100 pieces | combo share | cascade share | stack | near death | meaningful | floor rises | rewinds |
| --- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| random | 100% | 0% (0%) | 0% | 61 [57-71] | 76 [69-82] | 61 | -/-/- | 0 | 1.70 | 29% | 17%/11% | 8.1 | 58% | 52% | 5.7 | 0% | 94% | 0.0 | 0.0 |
| greedy | 100% | 0% (0%) | 0% | 52 [43-57] | 81 [67-89] | 52 | -/-/- | 0 | 2.86 | 78% | 13%/0% | 10.2 | 51% | 16% | 0.7 | 0% | 76% | 0.0 | 0.0 |
| planner | 100% | 0% (0%) | 0% | 27 [22-29] | 40 [34-44] | 27 | -/-/- | 0 | 2.83 | 65% | 28%/2% | 19.8 | 54% | 31% | 0.1 | 0% | 74% | 0.0 | 0.0 |
| combo | 100% | 0% (0%) | 0% | 27 [22-29] | 40 [34-44] | 27 | -/-/- | 0 | 2.83 | 65% | 28%/3% | 19.8 | 54% | 32% | 0.1 | 0% | 74% | 0.0 | 0.0 |

skill against luck: the player explains 77% of the variation of log(pieces to win), the seed 9% (16 seeds); planner IQR / median of pieces to win: 0.27
