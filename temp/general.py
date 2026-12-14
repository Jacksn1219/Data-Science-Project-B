"""Loading, checking and cleaning functions for the ATP data."""
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

from utils import *          # load_tennis_data and your other existing helpers

TABLES = ("singles", "futures", "challengers", "players", "rankings")
DATE_COLUMNS = {"singles": "tourney_date", "futures": "tourney_date",
                "challengers": "tourney_date", "rankings": "ranking_date", "players": "dob"}


# ---------- loading ----------
def load_all(data_dir):
    """Load the five tables into a dictionary: {name: dataframe}."""
    frames = {"singles": load_tennis_data(data_dir)}
    for name in TABLES[1:]:
        frames[name] = load_tennis_data(data_dir, **{name: True})
    return {name: pd.DataFrame(df) for name, df in frames.items()}


# ---------- understanding ----------
def _years(df, column):
    if pd.api.types.is_datetime64_any_dtype(df[column]):
        return df[column].dt.year
    return pd.to_numeric(df[column], errors="coerce") // 10000


def overview(frames):
    """Rows, columns and first and last year of every table."""
    rows = []
    for name, df in frames.items():
        years = _years(df, DATE_COLUMNS[name]).dropna()
        years = years[years > 0]
        rows.append({"table": name, "rows": len(df), "columns": df.shape[1],
                     "first_year": int(years.min()), "last_year": int(years.max())})
    return pd.DataFrame(rows).set_index("table")


def duplicate_report(frames):
    """Extra copies of rows, and repeated match keys."""
    rows = []
    for name, df in frames.items():
        row = {"table": name, "extra_duplicate_rows": int(df.duplicated().sum())}
        if "match_num" in df:
            row["repeated_match_keys"] = int(df.duplicated(["tourney_id", "match_num"]).sum())
        rows.append(row)
    return pd.DataFrame(rows).set_index("table")


def missing_percent(df):
    """Percentage missing per column, only columns that have gaps."""
    pct = (df.isna().mean() * 100).round(1)
    return pct[pct > 0].sort_values(ascending=False).to_frame("missing_%")


def missing_by_year(df, columns, from_year=1968):
    years = _years(df, "tourney_date")
    keep = years >= from_year
    return df.loc[keep, columns].isna().groupby(years[keep]).mean().mul(100)


def plot_lines(table, title):
    ax = table.plot(figsize=(12, 5), title=title)
    ax.set_xlabel("Year")
    ax.set_ylabel("Missing (%)")
    ax.set_ylim(0, 100)
    plt.tight_layout()
    plt.show()


def missing_by_level(df, columns, from_year=1991):
    part = df[_years(df, "tourney_date") >= from_year]
    out = part[columns].isna().groupby(part["tourney_level"]).mean().mul(100).round(1)
    out.insert(0, "matches", part.groupby("tourney_level").size())
    return out


def special_results(frames):
    """Walkovers, retirements and defaults per match table."""
    rows = {}
    for name in ("singles", "challengers", "futures"):
        score = frames[name]["score"].astype(str)
        rows[name] = {code: int(score.str.contains(code, regex=False).sum())
                      for code in ("W/O", "RET", "DEF")}
    return pd.DataFrame(rows).T


# ---------- cleaning ----------
def drop_exact_duplicates(frames):
    for name, df in frames.items():
        frames[name] = df.drop_duplicates().reset_index(drop=True)
        print(f"{name}: removed {len(df) - len(frames[name]):,} extra copies")
    return frames


def convert_date_columns(frames):
    """Turn YYYYMMDD numbers into real dates. Invalid dates become empty."""
    for name, column in DATE_COLUMNS.items():
        text = frames[name][column].astype("string").str.strip().str.replace(r"\.0$", "", regex=True)
        dates = pd.to_datetime(text, format="%Y%m%d", errors="coerce")
        bad = int((text.notna() & text.ne("") & dates.isna()).sum())
        if bad:
            print(f"{name}.{column}: {bad} invalid date(s) left empty")
        frames[name][column] = dates
    return frames


# ---------- filling gaps (your enrichment code, logic unchanged) ----------
MATCH_TYPES = ("singles", "futures", "challengers")
# Avoid using implausible ages caused by bad or mismatched dates.
MIN_ENRICHMENT_AGE = 10.0
MAX_ENRICHMENT_AGE = 100.0


def _player_keys(values):
    """Normalize player IDs so IDs from different dataframes can be matched."""
    return (
        values.astype("string")
        .str.strip()
        .str.replace(r"\.0$", "", regex=True)
        .replace("", pd.NA)
    )


def audit_enrichment_inputs(dataframes):
    """Check required columns and date ranges before enriching anything."""
    required = {
        "players": {"player_id", "dob", "height", "ioc"},
        "rankings": {"ranking_date", "player", "rank", "points"},
    }
    for name in MATCH_TYPES:
        required[name] = {
            "tourney_date", "winner_id", "loser_id",
            "winner_age", "loser_age", "winner_ht", "loser_ht",
            "winner_ioc", "loser_ioc",
            "winner_rank", "loser_rank",
            "winner_rank_points", "loser_rank_points",
        }

    for name, columns in required.items():
        frame = dataframes.get(name)
        if frame is None:
            print(f"{name}: unavailable; skipped")
            continue

        missing = columns - set(frame.columns)
        if missing:
            raise KeyError(f"{name} is missing required columns: {sorted(missing)}")

        date_col = "dob" if name == "players" else (
            "ranking_date" if name == "rankings" else "tourney_date"
        )
        if not pd.api.types.is_datetime64_any_dtype(frame[date_col]):
            raise TypeError(
                f"{name}.{date_col} must be datetime; run the date-conversion step first."
            )

        valid_dates = frame[date_col].dropna()
        date_range = (
            f"{valid_dates.min().date()} to {valid_dates.max().date()}"
            if not valid_dates.empty else "no valid dates"
        )
        print(f"{name}: {len(frame):,} rows; {date_col}: {date_range}")


def _ioc_codes(values):
    """Normalize IOC codes for matching without changing stored values."""
    codes = values.astype("string").str.strip().str.upper()
    return codes.replace({"": pd.NA, "UNK": pd.NA})


def _valid_height_values(values):
    heights = pd.to_numeric(values, errors="coerce")
    return heights.where(heights.between(100, 250))


def _build_dated_attribute_reference(dataframes, field, normalize):
    """Build dated, conflict-aware references from match records only."""
    records = []
    for name in MATCH_TYPES:
        frame = dataframes.get(name)
        if frame is None:
            continue
        for side in ("winner", "loser"):
            keys = _player_keys(frame[f"{side}_id"])
            values = normalize(frame[f"{side}_{field}"])
            dates = frame["tourney_date"]
            valid = keys.notna() & values.notna() & dates.notna()
            if valid.any():
                records.append(
                    pd.DataFrame(
                        {
                            "_player_key": keys.loc[valid].reset_index(drop=True),
                            "reference_date": dates.loc[valid].reset_index(drop=True),
                            "_value": values.loc[valid].reset_index(drop=True),
                        }
                    )
                )

    if not records:
        empty = pd.DataFrame(
            columns=["_player_key", "reference_date", "_value"]
        )
        return empty, {}

    observations = pd.concat(records, ignore_index=True)
    observations = observations.drop_duplicates(
        ["_player_key", "reference_date", "_value"]
    )
    observed = (
        observations.groupby("_player_key", sort=False)["_value"]
        .agg(set)
        .to_dict()
    )

    first_dates = observations.groupby("_player_key", sort=False)["reference_date"].min()
    first_rows = observations.loc[
        observations["reference_date"].eq(observations["_player_key"].map(first_dates))
    ]
    first_value_counts = first_rows.groupby("_player_key")["_value"].nunique()
    valid_keys = first_value_counts[first_value_counts == 1].index
    initial_rows = first_rows[first_rows["_player_key"].isin(valid_keys)]
    initial_rows = initial_rows.drop_duplicates("_player_key")
    initial_values = initial_rows.set_index("_player_key")["_value"]

    comparable = observations[observations["_player_key"].isin(valid_keys)].copy()
    comparable["_initial_value"] = comparable["_player_key"].map(initial_values)
    conflicts = comparable.loc[
        comparable["_value"].ne(comparable["_initial_value"])
    ]
    conflict_dates = conflicts.groupby("_player_key")["reference_date"].min()

    snapshots = initial_rows[["_player_key", "reference_date", "_value"]].copy()
    if not conflict_dates.empty:
        invalidations = conflict_dates.rename("reference_date").reset_index()
        invalidations["_value"] = np.nan
        snapshots = pd.concat([snapshots, invalidations], ignore_index=True)
    snapshots["_player_key"] = snapshots["_player_key"].astype("string")
    snapshots["reference_date"] = pd.to_datetime(snapshots["reference_date"])
    snapshots = snapshots.sort_values(["reference_date", "_player_key"])
    return snapshots, observed


def build_player_height_reference(dataframes):
    """Build dated height references and dated player-history values."""
    return _build_dated_attribute_reference(
        dataframes, "ht", _valid_height_values
    )


def build_player_ioc_reference(dataframes):
    """Build dated IOC references and dated player-history values."""
    snapshots, observed = _build_dated_attribute_reference(
        dataframes, "ioc", _ioc_codes
    )
    ambiguous = sum(len(values) > 1 for values in observed.values())
    print(
        f"IOC reference: {len(observed) - ambiguous:,} consistent histories; "
        f"{ambiguous:,} histories with conflicting codes"
    )
    return snapshots, observed


def build_ranking_snapshots(rankings):
    """Prepare one unambiguous rank/points record per player and ranking date."""
    source = rankings[["ranking_date", "player", "rank", "points"]].copy()
    source["_player_key"] = _player_keys(source["player"])
    source["rank"] = pd.to_numeric(source["rank"], errors="coerce")
    source["points"] = pd.to_numeric(source["points"], errors="coerce")
    source = source.dropna(subset=["ranking_date", "_player_key"])

    def unique_value(values):
        values = values.dropna().unique()
        return values[0] if len(values) == 1 else np.nan

    snapshots = (
        source.groupby(["_player_key", "ranking_date"], as_index=False)
        .agg(rank=("rank", unique_value), points=("points", unique_value))
    )
    return snapshots


def _latest_ranking_for_players(frame, snapshots, side):
    """Return rank and points from the latest snapshot on/before each match date."""
    result = pd.DataFrame(
        {
            "_row": np.arange(len(frame)),
            "tourney_date": frame["tourney_date"].to_numpy(),
        }
    )
    result["_player_key"] = _player_keys(frame[f"{side}_id"]).reset_index(drop=True)
    result = result.dropna(subset=["_player_key", "tourney_date"])

    if result.empty or snapshots.empty:
        return np.full(len(frame), np.nan), np.full(len(frame), np.nan)

    result = result.sort_values(["tourney_date", "_player_key"])
    lookup = snapshots.sort_values(["ranking_date", "_player_key"])

    matched = pd.merge_asof(
        result,
        lookup,
        left_on="tourney_date",
        right_on="ranking_date",
        by="_player_key",
        direction="backward",
        allow_exact_matches=True,
    )

    ranks = np.full(len(frame), np.nan)
    points = np.full(len(frame), np.nan)
    rows = matched["_row"].to_numpy(dtype=int)
    ranks[rows] = matched["rank"].to_numpy()
    points[rows] = matched["points"].to_numpy()
    return ranks, points


def _fill_missing_column(frame, column, candidates):
    """Fill null values positionally, preserving existing values and indexes."""
    existing = frame[column].to_numpy(copy=True)
    missing = pd.isna(existing) & pd.notna(candidates)
    count = int(missing.sum())
    existing[missing] = candidates[missing]
    frame[column] = existing
    return count


def _fill_missing_ioc_column(frame, column, candidates):
    """Treat blank and UNK IOC values as missing when a trusted value exists."""
    existing = frame[column].to_numpy(dtype=object, copy=True)
    missing = _ioc_codes(frame[column]).isna().to_numpy() & pd.notna(candidates)
    count = int(missing.sum())
    existing[missing] = candidates[missing]
    frame[column] = existing
    return count


def _latest_attribute_for_players(frame, snapshots, side):
    """Return the latest dated, conflict-free attribute reference per match row."""
    candidates = np.full(len(frame), np.nan, dtype=object)
    reference_dates = np.full(
        len(frame), np.datetime64("NaT"), dtype="datetime64[ns]"
    )
    if frame.empty or snapshots.empty:
        return candidates, reference_dates

    result = pd.DataFrame(
        {
            "_row": np.arange(len(frame)),
            "tourney_date": frame["tourney_date"].to_numpy(),
        }
    )
    result["_player_key"] = _player_keys(frame[f"{side}_id"]).reset_index(drop=True)
    result = result.dropna(subset=["_player_key", "tourney_date"])
    if result.empty:
        return candidates, reference_dates

    result = result.sort_values(["tourney_date", "_player_key"])
    lookup = snapshots.sort_values(["reference_date", "_player_key"])
    matched = pd.merge_asof(
        result,
        lookup,
        left_on="tourney_date",
        right_on="reference_date",
        by="_player_key",
        direction="backward",
        allow_exact_matches=True,
    )
    rows = matched["_row"].to_numpy(dtype=int)
    candidates[rows] = matched["_value"].to_numpy(dtype=object)
    reference_dates[rows] = matched["reference_date"].to_numpy(
        dtype="datetime64[ns]"
    )
    return candidates, reference_dates


def enrich_match_dataframe(
    frame, name, height_snapshots, ioc_snapshots, snapshots, dob_map
):
    """Fill missing match age, height, IOC, rank, and rank-points fields."""
    if frame is None:
        return

    report = {}
    dates = frame["tourney_date"]
    for side in ("winner", "loser"):
        keys = _player_keys(frame[f"{side}_id"])

        # Age is calculated at the tournament date from the player's recorded DOB.
        birth_dates = pd.to_datetime(keys.map(dob_map), errors="coerce")
        age = (dates - birth_dates).dt.days.to_numpy(dtype=float) / 365.2425
        valid_age = (age >= MIN_ENRICHMENT_AGE) & (age <= MAX_ENRICHMENT_AGE)
        age[~valid_age] = np.nan
        report[f"{side}_age"] = _fill_missing_column(
            frame, f"{side}_age", age
        )

        heights, _ = _latest_attribute_for_players(
            frame, height_snapshots, side
        )
        report[f"{side}_ht"] = _fill_missing_column(
            frame, f"{side}_ht", heights
        )

        iocs, _ = _latest_attribute_for_players(frame, ioc_snapshots, side)
        report[f"{side}_ioc"] = _fill_missing_ioc_column(
            frame, f"{side}_ioc", iocs
        )

        ranks, points = _latest_ranking_for_players(frame, snapshots, side)
        report[f"{side}_rank"] = _fill_missing_column(
            frame, f"{side}_rank", ranks
        )
        report[f"{side}_rank_points"] = _fill_missing_column(
            frame, f"{side}_rank_points", points
        )

    print(f"{name}: filled {report}")


def enrich_players(players, observed_heights, observed_iocs):
    """Fill player height and IOC only where dated match histories agree."""
    if players is None:
        return

    keys = _player_keys(players["player_id"])
    candidates = keys.map(
        lambda key: (
            next(iter(observed_heights[key]))
            if pd.notna(key)
            and key in observed_heights
            and len(observed_heights[key]) == 1
            else np.nan
        )
    ).to_numpy(dtype=float)

    count = _fill_missing_column(players, "height", candidates)
    print(f"players: filled {count:,} missing heights")

    ioc_candidates = keys.map(
        lambda key: (
            next(iter(observed_iocs[key]))
            if pd.notna(key)
            and key in observed_iocs
            and len(observed_iocs[key]) == 1
            else pd.NA
        )
    ).to_numpy(dtype=object)
    ioc_count = _fill_missing_ioc_column(players, "ioc", ioc_candidates)
    print(f"players: filled {ioc_count:,} missing IOC codes")

def enrich_all(frames):
    """Fill gaps in age, height, country, rank and rank points.
    Returns the number of filled values per table and column."""
    fields = [f"{s}_{f}" for s in ("winner", "loser")
              for f in ("age", "ht", "ioc", "rank", "rank_points")]
    before = {name: frames[name][fields].isna().sum() for name in MATCH_TYPES}

    audit_enrichment_inputs(frames)
    height_snapshots, observed_heights = build_player_height_reference(frames)
    ioc_snapshots, observed_iocs = build_player_ioc_reference(frames)
    dob_map = (frames["players"].assign(_player_key=_player_keys(frames["players"]["player_id"]))
               .dropna(subset=["_player_key"]).drop_duplicates("_player_key")
               .set_index("_player_key")["dob"].to_dict())
    ranking_snapshots = build_ranking_snapshots(frames["rankings"])
    for name in MATCH_TYPES:
        enrich_match_dataframe(frames[name], name, height_snapshots, ioc_snapshots,
                               ranking_snapshots, dob_map)
    enrich_players(frames["players"], observed_heights, observed_iocs)

    return pd.DataFrame({name: before[name] - frames[name][fields].isna().sum()
                         for name in MATCH_TYPES})


# ---------- saving ----------
def save_cleaned(frames, folder):
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    for name, df in frames.items():
        df.to_csv(folder / f"{name}.csv", index=False, date_format="%Y%m%d")
        print(f"saved {name}.csv ({len(df):,} rows)")


def load_cleaned(folder, name="singles"):
    return pd.read_csv(Path(folder) / f"{name}.csv", low_memory=False)
