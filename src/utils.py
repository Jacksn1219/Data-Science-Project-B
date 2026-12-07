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
