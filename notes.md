# EDA notes: ATP singles match data

These notes summarize the guided first-pass EDA of `atp_matches_2024.csv`. They record observations and interpretations, not cleaning decisions. The raw data has not been changed.

## Scope and data shape

- Start with tour-level singles. Doubles are out of scope for now: there is no 2024 doubles file in this project, the available doubles files run through 2020, and doubles have four player IDs and a different schema. Their match statistics are team-level, which adds complexity.
- The 2024 singles file contains **3,076 rows and 49 columns**. A row represents a match, with winner and loser attributes on the same row.
- This file also includes team competitions such as Davis Cup, Laver Cup, and United Cup; it is not just a collection of standard knockout ATP tournaments.

## Initial structure and integrity checks

- No exact duplicate rows were found.
- `tourney_id` and `match_num` have no missing values. Their combination had **zero duplicate combinations** in this file, so it is a candidate match key for this dataset. Recheck this when combining years or other match types.
- The `tourney_id` is an event identifier, not a human-readable name. Davis Cup IDs can identify individual ties and differ substantially from the corresponding `tourney_name`.
- `match_num` is match-specific but not a dependable chronological order. It may count down (for example, later rounds can have higher values); treat it as an identifier, not a timestamp.
- A raw `draw_size` by `round` crosstab counts matches across many different events. Its zero cells are usually combinations not present in the event formats represented, not missing data or outliers.

## Column interpretations and cautions

- `tourney_date` is stored as `YYYYMMDD`; it is generally the tournament's start date, often a Monday, rather than the date of each individual match.
- `tourney_name` is the event label. It is not necessarily a venue name. `surface` describes the playing surface.
- `winner_seed` and `loser_seed` are missing often. This commonly means the player was unseeded, rather than that a seed value was lost; investigate before treating these as data errors.
- `winner_entry` and `loser_entry` are not entirely empty. In the 2024 file, 477 winner-entry and 718 loser-entry values are present; the first five rows happened to be blank. Entry codes mark special entry statuses (for example, qualifier or wild card); blank means no code is recorded, often for direct acceptance.
- `winner_ht` / `loser_ht` are player heights in centimetres. `winner_ioc` / `loser_ioc` are three-letter sporting nationality codes, not necessarily birthplace. Ages are fractional years, so decimal values are expected.
- `score` contains set-by-set game scores, not point-by-point data. For example, `7-6(5) 6-4` represents two sets; the parentheses give the tiebreak score. Special results such as walkovers and retirements also occur.
- `best_of` is the maximum number of sets in the match, not the number actually played. In this file, 2,553 matches are best-of-three and 523 are best-of-five.
- `round` values include knockout stages such as `R128`, `R64`, `R32`, `R16`, `QF`, `SF`, and `F`, plus `RR` (round robin) and `BR` (bronze-medal match). `F` means different things in `round` (final) and `tourney_level` (Finals-type event).
- `minutes` is whole-match duration in minutes where recorded. It is post-match information; it must not be used as a pre-match predictor for that same match. Past match durations could be used later for fatigue features.
- `w_*` and `l_*` are winner-side and loser-side match statistics. Examples include `ace`, `df` (double faults), `svpt` (serve points), `1stIn` (first serves in), `1stWon` (first-serve points won), `2ndWon` (second-serve points won), `SvGms` (service games), and break-point statistics. These are post-match totals; later features should use rates or properly lagged historical summaries to avoid leakage.
- The ranking and ranking-point columns are recorded with the match row and can be useful pre-match features. If using the separate rankings table, join by player and the latest ranking date on or before the tournament date; joining by player ID alone would match each player to many ranking snapshots.
- Player IDs are suitable links to the player table. A separate match-participant junction table is not required just to represent the two singles roles, though a player-match view with one row per participant may be useful for player-specific feature engineering.

## Tournament-level codes and counts

The 2024 match counts by `tourney_level` are:

| Code | Matches | Interpretation |
|---|---:|---|
| A | 1,519 | Other tour-level events |
| D | 260 | Davis Cup |
| F | 30 | Tour Finals and other season-ending events |
| G | 508 | Grand Slams |
| M | 695 | Masters events |
| O | 64 | Olympics in this file (Paris 2024) |

These are categorical event codes, not a numeric ranking from “high” to “low.” The 30 `F`-level match rows consist of 15 Tour Finals matches (best-of-three) and 15 Next Gen Finals matches (best-of-five).

Surface counts are 1,769 Hard, 980 Clay, and 327 Grass match rows. Grass is not exclusive to Wimbledon: the 2024 file also includes Eastbourne, Halle, Mallorca, Newport, Queen's Club, Stuttgart, and s'Hertogenbosch, as well as a Davis Cup tie.

Counts are match rows, not tournament counts. For example, the 508 Grand Slam rows correspond to four 128-draw knockout events with 127 matches each.

## Round and draw-format findings

- Wimbledon is a standard 128-player knockout draw: match counts by round are R128 64, R64 32, R32 16, R16 8, QF 4, SF 2, and F 1. This is the expected halving of matches as winners advance, for 127 matches total.
- Acapulco shows the analogous pattern for a 32-draw knockout: R32 16, R16 8, QF 4, SF 2, and F 1.
- The Tour Finals has draw size 8, with 12 RR matches, 2 semifinals, and 1 final. The eight players play in two groups of four; each player plays three group matches, and standings determine who advances. The RR matches themselves do not eliminate four players one by one.
- RR is not one universal format. In 2024, draw sizes 12 and 18 correspond to Laver Cup and United Cup (both level A), not Davis Cup. Laver Cup has 9 singles rows labelled RR and 12 distinct singles players. United Cup has 18 RR singles rows plus 4 QF, 2 SF, and 1 F rows; its draw size represents a team-event field, not the number of unique male singles players in this file.
- In the 2024 data, Davis Cup (`D`) rows have draw sizes 2 or 4 and are all labelled `RR` in the `round` column, even when `tourney_name` contains stages such as QF, SF, or F. Preserve this as a source-specific coding quirk for now; investigate before deriving a normalized tournament-stage feature.
- `draw_size` is repeated across every match in an event and may be rounded to a bracket size (the data dictionary notes this). A match in a 128-slot draw has `draw_size` 128 regardless of its round. Small round-robin/team-event draw sizes should not be interpreted using knockout-bracket assumptions.

## Modeling implications and open questions

- Same-match serve statistics, score, and minutes describe what happened during or after the match. They would leak information if used to predict that match before it starts.
- Potential player-specific features include pre-match ranking, historical form, and fatigue measures, but they must be calculated using matches played before the target match. Elo is a possible rating feature to discuss during feature engineering; no Elo feature has been built yet.
- Keep `round` categorical at this stage. It is useful for describing tournament progression, but RR, BR, and Davis Cup conventions mean a single numeric ordering would need careful design.
- The current EDA is a first pass on one year's singles file. Missingness patterns across years, unusual values, cross-year key uniqueness, special-event normalization, and historical player-level feature construction remain to be investigated.
