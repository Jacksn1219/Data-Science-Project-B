# NYC Taxi Data Viewer

A Windows Flutter desktop app for exploring the Green Taxi trip CSVs and taxi
zone boundaries from the `C - NYC taxi trips` dataset.

## Run

From this directory:

```powershell
flutter pub get
flutter run -d windows
```

The source folder defaults to
`C:\Users\csvad\Downloads\datasets\C - NYC taxi trips`. Use **Browse** to pick
another copy of the dataset. Select one or more years, then choose **Analyze data**.
The app looks for the CSVs in `taxi_trips` (or directly in the selected folder)
and the boundary file at `taxi_zones_map\taxi_zones_map.json`.

The CSVs are streamed and summarized by pickup and drop-off taxi zone, so the
multi-gigabyte files are not loaded into memory at once. Scanning every year can
take a while; start with one year to explore more quickly. The map is shaded by
the selected pickup/drop-off count. Filter by borough or zone, click a zone for
its trip counts and average pickup fare, or use the ranked zone list.
