"""Fatigue feature. Input: tour-level matches in the Sackmann column layout."""
import re

import pandas as pd

ROUND_ORDER = {r: i for i, r in enumerate(
    ["Q1", "Q2", "Q3", "Q4", "ER", "RR", "R128", "R64", "R32", "R16", "QF", "SF", "BR", "F"])}
SET_SCORE = re.compile(r"(?<![\[\d])(\d+)-(\d+)")   # skips match tiebreaks like [10-8]


def count_games(score):
    """Total games in a score: '6-4 7-6(3)' -> 23."""
    return sum(int(a) + int(b) for a, b in SET_SCORE.findall(str(score)))


def add_fatigue(matches):
    """Add per winner/loser: games and matches earlier in this tournament,
    and whether the previous match ended in a retirement."""
    df = matches.copy()
    df["round_order"] = df["round"].map(ROUND_ORDER).fillna(0)
    df = df[~df["score"].astype(str).str.contains("W/O")]          # walkover = not played
    df = df.sort_values(["tourney_date", "round_order", "tourney_id", "match_num"])

    in_tournament = {}   # (tourney_id, player) -> (games, matches)
    retired = {}         # player -> retired in previous match?
    rows = []
    for m in df.itertuples(index=False):
        games, ret = count_games(m.score), "RET" in str(m.score)
        row = {}
        for side, player in (("w", m.winner_id), ("l", m.loser_id)):
            g, n = in_tournament.get((m.tourney_id, player), (0, 0))
            row[f"{side}_games_before"] = g
            row[f"{side}_matches_before"] = n
            row[f"{side}_ret_last"] = retired.get(player, False)
            in_tournament[(m.tourney_id, player)] = (g + games, n + 1)
        rows.append(row)
        retired[m.winner_id] = False
        retired[m.loser_id] = ret          # the loser is the one who retired
    return pd.concat([df.reset_index(drop=True), pd.DataFrame(rows)], axis=1)


def similar_rank(df, from_year=1991, max_ratio=1.5):
    """Completed matches between players of similar ranking, e.g. 20 vs 30."""
    ranks = df[["winner_rank", "loser_rank"]]
    ratio = ranks.max(axis=1) / ranks.min(axis=1)
    keep = ((df["tourney_date"] // 10000 >= from_year)
            & ranks.notna().all(axis=1) & (ratio <= max_ratio)
            & ~df["score"].astype(str).str.contains("RET|DEF"))
    return df[keep]


def _win_rate(label, player_won_as_winner, player_won_as_loser):
    wins, losses = int(player_won_as_winner.sum()), int(player_won_as_loser.sum())
    n = wins + losses
    return {"group": label, "matches": n, "win_rate": round(100 * wins / n, 1) if n else None}


def games_table(df, bins=((1, 6), (7, 12), (13, 24), (25, 999))):
    """Win rate of the player with MORE games in this tournament."""
    same = df["w_matches_before"] == df["l_matches_before"]
    diff = df["w_games_before"] - df["l_games_before"]
    rows = []
    for lo, hi in bins:
        label = f"{lo}+ more games" if hi == 999 else f"{lo}-{hi} more games"
        rows.append(_win_rate(label, same & diff.between(lo, hi), same & diff.between(-hi, -lo)))
    return pd.DataFrame(rows)


def retirement_table(df):
    """Win rate of a player who retired in the previous match, against one who did not."""
    w, l = df["w_ret_last"].astype(bool), df["l_ret_last"].astype(bool)
    return pd.DataFrame([_win_rate("retired last match", w & ~l, l & ~w)])


def plot_win_rates(table, title):
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(figsize=(8, 0.6 * len(table) + 1.5))
    ax.barh(table["group"], table["win_rate"], color="#4a6fa5")
    ax.axvline(50, color="black", linestyle="--", linewidth=1)
    ax.invert_yaxis()
    ax.set_xlim(0, 60)
    ax.set_xlabel("Win rate (%). Dashed line: 50%, no effect")
    ax.set_title(title)
    plt.tight_layout()
    return fig


def player_path(df, tourney_name, year):
    """Follow the champion of one tournament to see the load build up."""
    t = df[(df["tourney_name"] == tourney_name) & (df["tourney_date"] // 10000 == year)]
    champion = t.loc[t["round"] == "F", "winner_id"].iloc[0]
    won = t["winner_id"] == champion
    t = t[won | (t["loser_id"] == champion)].copy()
    won = t["winner_id"] == champion
    t["champion_games_before"] = t["w_games_before"].where(won, t["l_games_before"])
    t["opponent_games_before"] = t["l_games_before"].where(won, t["w_games_before"])
    return t[["round", "winner_name", "loser_name", "score",
              "champion_games_before", "opponent_games_before"]]
