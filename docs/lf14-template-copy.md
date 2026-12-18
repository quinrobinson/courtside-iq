# LF14 template notes: copy for review

Template notes are written by code, not a model. They appear when:
- the iPhone's reply fails the fact check twice (about 4 in 20 games in the v10-od run),
- the phone has no on-device model (older iPhones),
- the phone is Android (until Gemini Nano is tested).

Every note is built from slots. Code picks one option per slot from the game id, so the same
game always reads the same, and different games read differently. With 3 to 4 options per slot,
each area has 30 to 60 combinations before a sentence repeats in the same order.

`{name}` is the first name. Numbers come from the box score. `{level}` is Solid, Good or Elite,
and code writes "an Elite" where it follows "a".
The one-line summary on the games list is already written in code (v8-od), so it is not here.

Every finished note must also pass the same fact check the iPhone's replies pass: no "they", no
lowercase "solid", no app labels, no invented plays or places, no em dashes. A test will hold
every combination to that.

---

## 1. Per-game note: Scoring is the highlight

**Opening (pick 1 of 4)**
1. {name} scored {points} points, and that is {level} level scoring efficiency.
2. {name} finished with {points} points at a {level} level for scoring efficiency.
3. {name} turned shot attempts into {points} points, which is {level} level scoring.
4. {name} put up {points} points and made good use of shot attempts, a {level} level game for scoring.

**What it means (pick 1 of 3, by level)**
- Solid
  1. Solid is the first level, and it means the shots {name} takes are starting to pay off.
  2. That is a real foundation: more of {name}'s shots are turning into points.
  3. Reaching Solid means {name}'s shot choices are working, and there is room to build from here.
- Good
  1. Getting to Good means {name} is choosing shots that pay off more often than not.
  2. That kind of efficiency comes from good shot choices, not just taking more shots.
  3. Good efficiency means {name} is making each attempt count.
- Elite
  1. Elite efficiency means very few of {name}'s shots went to waste.
  2. That is the top of the three levels, and it comes from choosing good shots.
  3. Scoring this efficiently is the highest level the app measures.

**Closing (pick 1 of 3)**
1. Next game, see whether that efficiency holds as the shots keep coming.
2. Games like this show where {name}'s scoring is headed.
3. Keep an eye on how those shot choices carry into the next game.

## 2. Per-game note: Playmaking is the highlight

`{turnovers}` reads "no turnovers", "just 1 turnover" or "only 2 turnovers".

**Opening (pick 1 of 3)**
1. {name} had {assists} assists and {turnovers}, which is {level} level playmaking.
2. {name} set up teammates for {assists} assists with {turnovers}, a {level} level game for playmaking.
3. With {assists} assists and {turnovers}, {name} reached a {level} level in playmaking.

**What it means (pick 1 of 3, by level)**
- Solid
  1. Solid playmaking means {name} is creating for teammates while mostly taking care of the ball.
  2. That is the first level, and it shows {name} is looking for teammates, not just the basket.
  3. Reaching Solid means {name}'s passes are helping teammates score.
- Good
  1. That balance of creating for teammates and protecting the ball is what Good playmaking looks like.
  2. Good playmaking means {name} is making more good passes than mistakes.
  3. Getting to Good shows {name} is seeing the floor and trusting teammates.
- Elite
  1. Creating that much while giving the ball away so rarely is Elite level decision making.
  2. Elite playmaking means {name} made the right pass far more often than not.
  3. That is the top of the three levels, and it comes from smart, careful passing.

**Closing (pick 1 of 3)**
1. Every assist is a good read, and those reads add up over a season.
2. Next game, look for more of those assists.
3. Games like this show how {name} is growing as a teammate who makes others better.

## 3. Per-game note: Defense and hustle is the highlight

`{counts}` lists only what happened: "2 steals and 5 rebounds", "1 block, 3 steals and 6 rebounds".

**Opening (pick 1 of 3)**
1. {name} had {counts}, which is {level} level defense and hustle.
2. {name} added {counts} for a {level} level game in defense and hustle.
3. With {counts}, {name} reached a {level} level in defense and hustle.

**What it means (pick 1 of 3, by level)**
- Solid
  1. That work does not depend on shots falling, and it is a steady place for {name} to build from.
  2. Solid is the first level, and it shows {name} is staying involved on both ends.
  3. Reaching Solid means {name} is adding to the team in ways the points column does not show.
- Good
  1. Good defense and hustle means {name} was involved in plays that do not show up in the points column.
  2. Getting to Good shows {name} is working for the ball, not waiting for it.
  3. That kind of effort is a real strength, and it does not depend on shots falling.
- Elite
  1. Elite effort like this is one of the most reliable parts of any player's game, and {name} brought it.
  2. That is the top of the three levels, and it comes from wanting the ball every play.
  3. Elite defense and hustle means {name} kept making winning plays all game.

**Closing (pick 1 of 3)**
1. Next game, see whether that effort carries over.
2. Effort like this tends to travel from game to game.
3. Games like this show how much {name} gives the team without needing to score.

## 4. Per-game note: a quieter game (no area reached a level)

Built around the one real positive, which code already picks (v8-od):

**Opening (by positive)**
- Points: {name} scored {points} in this game.
- Assists: {name} set up teammates for {assists}.
- Rebounds: {name} pulled down {rebounds}.
- Steals or blocks: {name} added {steals and blocks}.
- Shots only: {name} kept looking for a shot, with {attempts}.
- Nothing recorded: {name} put in another game of work.

**Middle (pick 1 of 3)**
1. Not every game reaches a level, and that is a normal part of growing as a player.
2. Quieter games are part of every season, and each one still counts toward the bigger picture. (Was "they still count"; changed in build because the fact check refuses "they".)
3. Staying involved when the numbers are small is part of how players grow.

**Closing (pick 1 of 2)**
1. The trends on {name}'s profile show where things are heading over time.
2. Each game adds to the picture of where {name} is growing.

---

## 5. Player story (last 5 games)

The headline is already written in code (v7-od). The growth area is already picked in code.

**What's working (by strength)**
- Scoring: {name} has made good use of shots in {n} of the last 5 games{, with {m} at an Elite level}.
- Playmaking: {name} has averaged {ratio} assists for every turnover across the last 5 games, creating for teammates while taking care of the ball.
- Defense and hustle: {name}'s defense and hustle has stayed at a Good level across the last 5 games, through steals, blocks and rebounds.
- Consistency: {name} has reached at least a Solid level of scoring efficiency in {n} of the last 5 games, a steady base.
  - If no game reached Solid yet (added in build): {name} has played each of the last 5 games, building the base the next level grows from.

Then one sentence on the scoring trend:
- Improving: Scoring efficiency is moving up compared with the 5 games before.
- Stable: Scoring efficiency is holding steady compared with the 5 games before.
- Declining: Scoring efficiency is a little lower than the 5 games before, a normal part of any season.

**Room to grow**
- The next layer is {growth area}. (Same wording the iPhone gets, for example "playmaking: reading when to pass and when to attack".)

**Growth edge (pick 1 of 3, by growth area)**
- Playmaking
  1. When a defender closes in on {name}, watch where the ball goes next.
  2. After {name} grabs a rebound, watch whether the first look is up the floor to a teammate.
  3. When a drive gets cut off, watch whether {name} finds the open teammate.
- Scoring
  1. Watch whether {name} passes up a rushed shot for a better one.
  2. Notice which shots {name} takes when a defender is close.
  3. Watch how many of {name}'s shots come in rhythm, right off a catch.
- Defense and hustle
  1. After every shot goes up, watch whether {name} heads for the rebound.
  2. Notice how quickly {name} gets back on defense after a turnover.
  3. Watch for {name}'s hands in the passing lanes.

---

## 6. Rendered examples (made-up players)

**Scoring, Good:** Maya finished with 14 points at a Good level for scoring efficiency. That kind of efficiency comes from good shot choices, not just taking more shots. Next game, see whether that efficiency holds as the shots keep coming.

**Playmaking, Elite:** Leo set up teammates for 6 assists with just 1 turnover, an Elite level game for playmaking. Creating that much while giving the ball away so rarely is Elite level decision making. Every assist is a good read, and those reads add up over a season.

**Defense and hustle, Solid:** Ava had 2 steals and 4 rebounds, which is Solid level defense and hustle. That work does not depend on shots falling, and it is a steady place for Ava to build from. Effort like this tends to travel from game to game.

**Quieter game:** Sam kept looking for a shot, with 6 attempts. Not every game reaches a level, and that is a normal part of growing as a player. Each game adds to the picture of where Sam is growing.

**Story, playmaking, stable:** Jordan has averaged 2.5 assists for every turnover across the last 5 games, creating for teammates while taking care of the ball. Scoring efficiency is holding steady compared with the 5 games before. The next layer is scoring efficiency: shot selection, choosing good shots. Watch whether Jordan passes up a rushed shot for a better one.
