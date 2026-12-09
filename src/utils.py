import pandas as pd
from pathlib import Path

def load_csv_data(file_path):
    """
    Load data from a CSV file into a pandas DataFrame.

    Parameters:
    file_path (str): The path to the CSV file.

    Returns:
    pd.DataFrame: The loaded DataFrame.
    """
    try:
        df = pd.read_csv(file_path)
        return df
    except FileNotFoundError:
        print(f"File not found: {file_path}")
        return None
    except pd.errors.EmptyDataError:
        print(f"No data: {file_path} is empty.")
        return None
    except pd.errors.ParserError:
        print(f"Parsing error: Could not parse {file_path}.")
        return None

def load_tennis_data(folder_path, doubles=False, futures=False, challengers=False, players=False, rankings=False) -> pd.DataFrame|None:
    """
    Load tennis data from a CSV file into a pandas DataFrame.
    ONLY ONE of the data types (doubles, futures, challengers, players, rankings) can be requested at a time.
    If none are specified, singles data will be loaded by default.

    Parameters:
    folder_path (str): The path to the folder containing the CSV files.
    doubles (bool): Whether to load doubles data.
    futures (bool): Whether to load futures data.
    challengers (bool): Whether to load challengers data.
    players (bool): Whether to load players data.
    rankings (bool): Whether to load rankings data.

    Returns:
    pd.DataFrame: The loaded DataFrame.
    """
    if sum((doubles, futures, challengers, players, rankings)) > 1:
        raise ValueError("Only one data type can be requested at a time.")

    requested = {
        "singles": not any((doubles, futures, challengers, players, rankings)),
        "doubles": doubles,
        "futures": futures,
        "challengers": challengers,
        "players": players,
        "rankings": rankings,
    }
    patterns = {
        "singles": ("atp_matches_*.csv",),
        "doubles": ("atp_matches_doubles_*.csv",),
        "futures": ("atp_matches_futures*.csv",),
        "challengers": ("atp_matches_qual_chall*.csv",),
        "players": ("atp_players*.csv",),
        "rankings": ("atp_rankings*.csv",),
    }
    files_paths = {
        path
        for kind, selected in requested.items()
        if selected
        for pattern in patterns[kind]
        for path in Path(folder_path).glob(pattern)
        if kind != "singles"
        or not path.name.startswith(("atp_matches_doubles_", "atp_matches_futures", "atp_matches_qual_chall", "atp_players", "atp_rankings"))
    }

    files_paths = sorted(files_paths)
    dataframes = [load_csv_data(file_path) for file_path in files_paths]
    dataframes = [dataframe for dataframe in dataframes if dataframe is not None]
    df = pd.concat(dataframes, ignore_index=True) if dataframes else None

    return df

def calculate_fatigue_level(
    df: pd.DataFrame,
    date_col: str = "tourney_date",
    player_col: str = "player_name",
    id_col: str = "player_id",
    lookback_days: int = 14,
    minutes_col: str = "minutes",
    winner_age_col: str = "winner_age",
    loser_age_col: str = "loser_age",
) -> pd.DataFrame:
    """Calculate a recent workload-based fatigue index for each player + ID.

    Match minutes contribute to workload, recent matches count more, and
    playing on consecutive days adds a recovery penalty. Age modestly adjusts
    the minutes component for players older than 25; this is a transparent
    heuristic, not a medically validated age model.
    """
    required = {
        date_col, minutes_col,
        "winner_name", "winner_id", "loser_name", "loser_id",
    }
    missing = required.difference(df.columns)
    if missing:
        raise ValueError(f"Missing required columns: {', '.join(sorted(missing))}")
    if lookback_days < 1:
        raise ValueError("lookback_days must be at least 1.")

    # Both participants receive the same match duration, but each gets their
    # own age because the source data stores winners and losers separately.
    winner = df[[date_col, "winner_name", "winner_id", minutes_col]].rename(
        columns={"winner_name": player_col, "winner_id": id_col}
    )
    loser = df[[date_col, "loser_name", "loser_id", minutes_col]].rename(
        columns={"loser_name": player_col, "loser_id": id_col}
    )
    winner["player_age"] = df[winner_age_col] if winner_age_col in df else pd.NA
    loser["player_age"] = df[loser_age_col] if loser_age_col in df else pd.NA
    participants = pd.concat([winner, loser], ignore_index=True)

    # Convert source values safely; invalid or negative durations are treated
    # as missing rather than incorrectly reducing a player's workload.
    participants[date_col] = pd.to_datetime(participants[date_col], errors="coerce")
    participants[date_col] = participants[date_col].dt.normalize()
    participants[minutes_col] = pd.to_numeric(
        participants[minutes_col], errors="coerce"
    )
    participants.loc[participants[minutes_col] < 0, minutes_col] = pd.NA
    participants["player_age"] = pd.to_numeric(
        participants["player_age"], errors="coerce"
    )
    participants.loc[participants["player_age"] <= 0, "player_age"] = pd.NA
    participants = participants.dropna(subset=[date_col, player_col, id_col])

    if participants.empty:
        return pd.DataFrame(columns=[
            player_col, id_col, "matches_last_lookback_days",
            "minutes_last_lookback_days", "average_age",
            "imputed_duration_matches", "consecutive_match_days",
            "fatigue_level",
        ])

    # Median imputation avoids treating an unknown duration as zero workload.
    # Fail clearly if the input has no usable duration to base this on.
    typical_minutes = participants[minutes_col].median()
    if pd.isna(typical_minutes):
        raise ValueError(f"Column '{minutes_col}' has no valid match durations.")
    participants["duration_was_imputed"] = participants[minutes_col].isna()
    participants[minutes_col] = participants[minutes_col].fillna(typical_minutes)

    # Use the latest match date in the data as the reference so historical
    # datasets produce repeatable results.
    latest = participants[date_col].max()
    participants = participants[
        participants[date_col] >= latest - pd.Timedelta(days=lookback_days - 1)
    ].copy()
    participants["days_ago"] = (latest - participants[date_col]).dt.days

    # Recent minutes count more, using a one-week half-life.
    participants["recency_weight"] = 2 ** (-participants["days_ago"] / 7)

    # Apply a small, capped age adjustment only to the minutes workload.
    # Missing ages use a neutral factor, so they do not increase the score.
    participants["age_factor"] = (
        1 + (participants["player_age"] - 25).clip(lower=0) * 0.01
    ).clip(upper=1.25).fillna(1.0)
    participants["weighted_minutes"] = (
        participants[minutes_col]
        * participants["recency_weight"]
        * participants["age_factor"]
    )

    grouped = participants.groupby([player_col, id_col], dropna=False)
    result = grouped.agg(
        matches_last_lookback_days=(date_col, "size"),
        minutes_last_lookback_days=(minutes_col, "sum"),
        weighted_minutes=("weighted_minutes", "sum"),
        average_age=("player_age", "mean"),
        imputed_duration_matches=("duration_was_imputed", "sum"),
    ).reset_index()

    # Count the longest actual run of consecutive calendar days with a match.
    def longest_streak(dates: pd.Series) -> int:
        days = sorted(dates.drop_duplicates())
        if not days:
            return 0
        longest = current = 1
        for previous, current_day in zip(days, days[1:]):
            if (current_day - previous).days == 1:
                current += 1
                longest = max(longest, current)
            else:
                current = 1
        return longest

    streaks = (
        grouped[date_col]
        .apply(longest_streak)
        .rename("consecutive_match_days")
        .reset_index()
    )
    result = result.merge(streaks, on=[player_col, id_col], how="left")

    # 600 weighted minutes maps to 70 points; the consecutive-day streak adds
    # up to 30 points. Capping keeps the index within the stated 0–100 range.
    result["fatigue_level"] = (
        (result["weighted_minutes"] / 600 * 70)
        + (result["consecutive_match_days"].clip(upper=5) / 5 * 30)
    ).clip(upper=100).round(2)

    return result.drop(columns=["weighted_minutes"])

def print_dataframe_info(df: pd.DataFrame | None, transpose: bool = False) -> None:
    """
    Print information about a pandas DataFrame.

    Parameters:
    df (pd.DataFrame): The DataFrame to analyze.
    transpose (bool): Whether to transpose the summary table for better readability.

    Returns:
    None
    """
    if df is not None:
        print("DataFrame Info:")
        summary = pd.DataFrame({
            "dtype": df.dtypes,
            "non_null": df.notna().sum(),
            "missing": df.isna().sum(),
            "distinct": df.nunique(dropna=True),
        })
        if transpose == True:
            summary = summary.transpose()
        print(summary.to_string())
        print(f"\nExact duplicate rows: {df.duplicated().sum()}")
        print("\nDataFrame Description:")
        print(df.describe().to_string())
    else:
        print("No DataFrame to analyze.")



