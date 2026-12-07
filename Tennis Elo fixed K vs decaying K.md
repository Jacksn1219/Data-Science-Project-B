# Tennis Elo: fixed K vs decaying K

A short guide with Python code for computing pre-match Elo ratings on the three ATP match file types (tour-level main draw, qualifying/challenger, futures), once with a fixed K and once with a decaying K.

## 1. What Elo does

Every player has a rating. Before a match, the ratings give an expected win probability for each player. After the match, ratings move toward the result:

- Expected win probability of A against B: `1 / (1 + 10^((R_B - R_A) / 400))`
- Update: `R_new = R_old + K * (actual - expected)`, where `actual` is 1 for a win and 0 for a loss.

Beating a stronger player moves your rating more than beating a weaker one. **K** controls how far one result can move a rating.

The important rule for modelling: store each player's rating **before** the match. A rating taken after the match already contains the result and leaks it.

## 2. Load and prepare the data

**What and why:** the three file types are combined into one table with a `tier` column, so one Elo can run across all tiers. Players move between Futures, Challenger and tour level, and a single rating over all three keeps the numbers comparable. Matches must be processed in chronological order. `tourney_date` is the tournament's start date, so within a tournament the round is used to order matches.

```python
import glob
import numpy as np
import pandas as pd
from collections import defaultdict

# Adjust the folder to where your CSV files are.
PATTERNS = {
    "tour":    "atp_matches_[0-9][0-9][0-9][0-9].csv",
    "qual_ch": "atp_matches_qual_chall_*.csv",
    "futures": "atp_matches_futures_*.csv",
}

ROUND_ORDER = {
    "Q1": 0, "Q2": 1, "Q3": 2,
    "R128": 3, "R64": 4, "R32": 5, "R16": 6,
    "RR": 7, "QF": 8, "SF": 9, "BR": 10, "F": 11,
}

def load_matches(patterns=PATTERNS):
    frames = []
    for tier, pattern in patterns.items():
        for path in sorted(glob.glob(pattern)):
            df = pd.read_csv(path, low_memory=False)
            df["tier"] = tier
            frames.append(df)
    return pd.concat(frames, ignore_index=True)

def prepare(df):
    df = df.dropna(subset=["winner_id", "loser_id", "tourney_date"]).copy()
    # Walkovers: no match was played, so they should not change ratings.
    df = df[~df["score"].astype(str).str.contains("W/O", na=False)]
    df["round_rank"] = df["round"].map(ROUND_ORDER).fillna(5)
    df = df.sort_values(
        ["tourney_date", "round_rank", "match_num"], kind="stable"
    ).reset_index(drop=True)
    return df

matches = prepare(load_matches())
```

Retirements (`RET`) are kept here. Whether to keep them is a modelling choice: the match was partly played, but the result can say little about the players' strength.

## 3. The Elo engine

**What and why:** one function runs through the matches in order and takes the K rule as a parameter. That makes fixed K and decaying K the same code with a different `k_fn`, so the comparison is fair.

```python
def expected(r_a, r_b):
    return 1.0 / (1.0 + 10 ** ((r_b - r_a) / 400))

def run_elo(df, k_fn, start=1500.0):
    rating = defaultdict(lambda: start)
    played = defaultdict(int)          # matches played so far per player
    rows = []

    for w, l in zip(df["winner_id"], df["loser_id"]):
        r_w, r_l = rating[w], rating[l]
        p_w = expected(r_w, r_l)
        rows.append((r_w, r_l, p_w))   # pre-match values, stored BEFORE the update

        k_w, k_l = k_fn(played[w]), k_fn(played[l])
        rating[w] = r_w + k_w * (1 - p_w)
        rating[l] = r_l - k_l * (1 - p_w)
        played[w] += 1
        played[l] += 1

    cols = pd.DataFrame(
        rows, columns=["winner_elo", "loser_elo", "p_winner"], index=df.index
    )
    return pd.concat([df, cols], axis=1), rating
```

## 4. Option A: fixed K

**What:** every match moves ratings with the same K, for example 32.

**Why:** it is the simplest version and a good baseline. It is easy to explain and has one parameter. The weakness is a compromise: a high K makes established players' ratings jumpy, a low K makes new players slow to reach their true level.

```python
def k_fixed(n, k=32):
    return k

res_fixed, ratings_fixed = run_elo(matches, k_fixed)
```

## 5. Option B: decaying K

**What:** K depends on `n`, the number of matches the player has already played: `K = a / (n + b)^c`. A new player starts with a large K, and K shrinks as their rating becomes better established.

**Why:** it fits the data better when many players have few recorded matches, which is typical for Futures and Challenger players. New players find their level quickly, and veterans are not thrown around by a single upset. The constants below (`a=250`, `b=5`, `c=0.4`) are a commonly cited starting point from FiveThirtyEight's tennis Elo write-up, recalled from memory, so treat them as something to tune. With these values K is about 131 for a new player and about 30 after 200 matches.

```python
def k_decay(n, a=250.0, b=5.0, c=0.4):
    return a / (n + b) ** c

res_decay, ratings_decay = run_elo(matches, k_decay)
```

Note: with decaying K the winner and loser can have different K values, so the update is no longer zero-sum. That is normal for this method.

## 6. Compare the two

**What and why:** a rating is only useful if it predicts results. Two simple measures:

- **Accuracy:** how often the player with the higher pre-match Elo wins. A coin flip gives 0.50.
- **Log loss:** how good the predicted probabilities are, lower is better. A coin flip gives about 0.693.

Skip the early years so ratings have time to settle (burn-in), and ideally compare on years that were not used to pick the constants.

```python
def evaluate(res, from_date=20100101):
    sub = res[res["tourney_date"] >= from_date]
    acc = (sub["winner_elo"] > sub["loser_elo"]).mean()
    p = sub["p_winner"].clip(1e-9, 1 - 1e-9)
    return acc, -np.log(p).mean()

for name, res in [("fixed K=32", res_fixed), ("decaying K", res_decay)]:
    acc, ll = evaluate(res)
    print(f"{name:12s} accuracy={acc:.3f}  log loss={ll:.4f}")
```

If you also want to see the effect per tier, run `evaluate` on `res[res["tier"] == "futures"]` and so on. Futures players tend to have the fewest matches, so that is where decaying K should help most.

## 7. Tuning the decaying K constants

**What and why:** tune on one block of years and test on a later block. Otherwise you pick constants that happen to fit the same data you report on.

```python
import itertools

train_from, test_from = 20000101, 20150101
best = None

for a, b, c in itertools.product([150, 250, 350], [3, 5, 10], [0.3, 0.4, 0.5]):
    res, _ = run_elo(matches, lambda n: k_decay(n, a, b, c))
    sub = res[(res["tourney_date"] >= train_from) & (res["tourney_date"] < test_from)]
    p = sub["p_winner"].clip(1e-9, 1 - 1e-9)
    ll = -np.log(p).mean()
    if best is None or ll < best[0]:
        best = (ll, a, b, c)

print("best on train years:", best)
# Then report evaluate(res, from_date=test_from) for those constants.
```

This runs the full Elo 27 times, so on all years it can take a while. Restrict `matches` to a smaller range while experimenting.

## 8. Choices to document in your report

Elo numbers are only comparable when built the same way, so write down what you used:

- starting rating (1500) and the K rule
- which tiers were included (all three here)
- how walkovers and retirements were treated
- overall Elo only, or also per-surface Elo
- the burn-in period and the years used for tuning versus testing

## 9. Possible extensions

- **Surface Elo:** keep a separate rating per `(player_id, surface)` and use it next to the overall rating.
- **Inactivity:** pull a rating toward the mean, or raise K, after a long break or injury.
- **Features for a model:** use `winner_elo`, `loser_elo` and their difference as inputs, together with the serve statistics (`w_ace`, `w_svpt`, `w_1stIn`, and so on). Remember that serve statistics are often missing in Futures files.
