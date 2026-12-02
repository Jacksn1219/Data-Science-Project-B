import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'data/taxi_data.dart';
import 'widgets/zone_map.dart';

void main() {
  runApp(const TaxiDataViewerApp());
}

class TaxiDataViewerApp extends StatelessWidget {
  const TaxiDataViewerApp({super.key});

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF17323B);
    return MaterialApp(
      title: 'NYC Taxi Data Viewer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF087F73),
          surface: Colors.white,
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F7F6),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF4F7F6),
          foregroundColor: ink,
          elevation: 0,
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: const BorderSide(color: Color(0xFFE5EBE9)),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        textTheme: const TextTheme(
          headlineSmall: TextStyle(
            color: ink,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: TextStyle(color: ink, fontWeight: FontWeight.w700),
          bodyMedium: TextStyle(color: Color(0xFF52656B)),
        ),
        useMaterial3: true,
      ),
      home: const TaxiDashboard(),
    );
  }
}

class TaxiDashboard extends StatefulWidget {
  const TaxiDashboard({super.key});

  @override
  State<TaxiDashboard> createState() => _TaxiDashboardState();
}

class _TaxiDashboardState extends State<TaxiDashboard> {
  static const _defaultFolder =
      r'C:\Users\csvad\Downloads\datasets\C - NYC taxi trips';
  static const _years = [2017, 2018, 2019, 2020];

  final _folderController = TextEditingController(text: _defaultFolder);
  final _tableSearchController = TextEditingController();
  final Set<int> _selectedYears = {2020};
  List<TaxiZone> _zones = [];
  TaxiDataset? _dataset;
  String? _borough;
  int? _selectedZoneId;
  bool _showPickups = true;
  bool _loading = false;
  String? _error;
  String _status = 'Choose years, then analyze the CSV files.';
  String _progressFile = '';
  int _progressRows = 0;
  int _tablePage = 0;

  static const _tablePageSize = 50;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMapForFolder());
  }

  @override
  void dispose() {
    _folderController.dispose();
    _tableSearchController.dispose();
    super.dispose();
  }

  List<String> get _boroughs =>
      _zones.map((zone) => zone.borough).toSet().toList()..sort();

  List<TaxiZone> get _visibleZones {
    final visible = _zones.where((zone) {
      return (_borough == null || zone.borough == _borough) &&
          (_selectedZoneId == null || zone.id == _selectedZoneId);
    }).toList();
    visible.sort((a, b) => _countFor(b).compareTo(_countFor(a)));
    return visible;
  }

  int _countFor(TaxiZone zone) {
    final zoneStats = _dataset?.zoneStats[zone.id];
    return _showPickups ? zoneStats?.pickups ?? 0 : zoneStats?.dropoffs ?? 0;
  }

  List<TaxiTripRow> get _matchingRows {
    final dataset = _dataset;
    if (dataset == null) return const [];

    final sampleByZone = _showPickups
        ? dataset.pickupRowsByZone
        : dataset.dropoffRowsByZone;
    final candidates = <TaxiTripRow>[];
    if (_selectedZoneId != null) {
      candidates.addAll(sampleByZone[_selectedZoneId] ?? const []);
    } else if (_borough != null) {
      for (final zone in _zones.where((zone) => zone.borough == _borough)) {
        candidates.addAll(sampleByZone[zone.id] ?? const []);
      }
    } else {
      candidates.addAll(dataset.sampleRows);
    }

    final seen = <int>{};
    final query = _tableSearchController.text.trim().toLowerCase();
    return candidates.where((row) {
      if (!seen.add(row.sequence)) return false;
      if (query.isEmpty) return true;
      return row.year.toString().contains(query) ||
          dataset.headers.any(
            (header) => row.valueFor(header).toLowerCase().contains(query),
          );
    }).toList()..sort((a, b) => a.sequence.compareTo(b.sequence));
  }

  String get _tableAreaDescription {
    if (_selectedZoneId != null) {
      final zone = _zones
          .where((item) => item.id == _selectedZoneId)
          .firstOrNull;
      if (zone != null) return '${zone.name} · ${zone.borough}';
    }
    return _borough ?? 'all zones';
  }

  Future<void> _chooseFolder() async {
    final directoryUri = await FilePicker.pickDirectory(
      dialogTitle: 'Choose the NYC taxi dataset folder',
      initialDirectory: _folderController.text,
    );
    final path = directoryUri?.toFilePath();
    if (path == null || !mounted) return;
    setState(() {
      _folderController.text = path;
      _error = null;
      _dataset = null;
      _tablePage = 0;
      _status = 'Folder selected. Choose years and analyze.';
    });
  }

  Future<void> _loadMapForFolder() async {
    try {
      final file = _findZoneMap(_folderController.text.trim());
      if (file == null) {
        if (mounted) {
          setState(() => _zones = []);
        }
        return;
      }
      final zones = await TaxiDataLoader.loadZones(file);
      if (mounted) setState(() => _zones = zones);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not load zone map: $error');
    }
  }

  File? _findZoneMap(String folder) {
    final directory = Directory(folder);
    if (!directory.existsSync()) return null;
    final candidates = [
      p.join(folder, 'taxi_zones_map', 'taxi_zones_map.json'),
      p.join(p.dirname(folder), 'taxi_zones_map', 'taxi_zones_map.json'),
    ];
    for (final candidate in candidates) {
      final file = File(candidate);
      if (file.existsSync()) return file;
    }
    return null;
  }

  Future<void> _analyze() async {
    if (_loading) return;
    final folder = _folderController.text.trim();
    if (folder.isEmpty) {
      setState(
        () => _error = 'Choose the folder containing the taxi CSV files.',
      );
      return;
    }
    if (_selectedYears.isEmpty) {
      setState(() => _error = 'Select at least one year to analyze.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _progressFile = '';
      _progressRows = 0;
      _status = 'Preparing selected files...';
    });

    try {
      final zoneMap = _findZoneMap(folder);
      if (zoneMap == null) {
        throw FileSystemException(
          'Could not find taxi_zones_map\\taxi_zones_map.json next to this folder.',
          folder,
        );
      }
      final tripsFolder = Directory(p.join(folder, 'taxi_trips')).existsSync()
          ? p.join(folder, 'taxi_trips')
          : folder;
      final files = _selectedYears
          .toList()
          .sorted()
          .map((year) => File(p.join(tripsFolder, '${year}_taxi_trips.csv')))
          .toList();
      final missingFiles = files.where((file) => !file.existsSync()).toList();
      if (missingFiles.isNotEmpty) {
        throw FileSystemException(
          'Missing selected CSV file(s): ${missingFiles.map((file) => p.basename(file.path)).join(', ')}',
          tripsFolder,
        );
      }

      final zones = await TaxiDataLoader.loadZones(zoneMap);
      final dataset = await TaxiDataLoader.loadTrips(
        files,
        onProgress: (fileName, rows) {
          if (!mounted) return;
          setState(() {
            _progressFile = fileName;
            _progressRows = rows;
            _status = 'Scanning $fileName · ${_formatNumber(rows)} rows';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _zones = zones;
        _dataset = dataset;
        _selectedZoneId = null;
        _tablePage = 0;
        _status =
            'Analyzed ${_selectedYears.toList()..sort()} · ${_formatNumber(dataset.tripCount)} trips';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _selectBorough(String? borough) {
    setState(() {
      _borough = borough;
      _tablePage = 0;
      if (_selectedZoneId != null &&
          borough != null &&
          !_zones.any(
            (zone) => zone.id == _selectedZoneId && zone.borough == borough,
          )) {
        _selectedZoneId = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final visibleCount = _visibleZones.fold<int>(
      0,
      (total, zone) => total + _countFor(zone),
    );
    final activeZones = _visibleZones
        .where((zone) => _countFor(zone) > 0)
        .length;
    final averageFare = _dataset?.averageFare ?? 0;
    final maxCount = _zones.fold<int>(
      0,
      (maximum, zone) => maximum > _countFor(zone) ? maximum : _countFor(zone),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.local_taxi_rounded, color: Color(0xFF087F73)),
            SizedBox(width: 10),
            Text('NYC taxi explorer'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: Text(
              'GREEN TAXI · 2017–2020',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: const Color(0xFF718187),
                letterSpacing: 1.1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1500),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
              children: [
                Text(
                  'Explore trips by neighborhood',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 5),
                Text(
                  'Stream the source CSVs and compare activity across NYC taxi zones.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                _buildDataControls(),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  _ErrorBanner(
                    message: _error!,
                    onDismiss: () => setState(() => _error = null),
                  ),
                ],
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth < 650 ? 2 : 4;
                    final gap = 12.0;
                    final itemWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        SizedBox(
                          width: itemWidth,
                          child: _MetricCard(
                            label: _showPickups
                                ? 'PICKUPS IN VIEW'
                                : 'DROPOFFS IN VIEW',
                            value: _formatNumber(visibleCount),
                            icon: Icons.route_rounded,
                            color: const Color(0xFF087F73),
                          ),
                        ),
                        SizedBox(
                          width: itemWidth,
                          child: _MetricCard(
                            label: 'TRIPS LOADED',
                            value: _formatNumber(_dataset?.tripCount ?? 0),
                            icon: Icons.dataset_rounded,
                            color: const Color(0xFF4666A8),
                          ),
                        ),
                        SizedBox(
                          width: itemWidth,
                          child: _MetricCard(
                            label: 'AVG. PICKUP FARE',
                            value: '\$${averageFare.toStringAsFixed(2)}',
                            icon: Icons.payments_outlined,
                            color: const Color(0xFFB17728),
                          ),
                        ),
                        SizedBox(
                          width: itemWidth,
                          child: _MetricCard(
                            label: 'ACTIVE ZONES',
                            value:
                                '${_formatNumber(activeZones)} / ${_formatNumber(_visibleZones.length)}',
                            icon: Icons.map_outlined,
                            color: const Color(0xFF78599D),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 930) {
                      return Column(
                        children: [
                          _buildMapCard(maxCount, height: 500),
                          const SizedBox(height: 16),
                          _buildZonePanel(height: 440),
                        ],
                      );
                    }
                    return SizedBox(
                      height: 650,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 7, child: _buildMapCard(maxCount)),
                          const SizedBox(width: 16),
                          SizedBox(width: 340, child: _buildZonePanel()),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 18),
                _buildTripTable(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDataControls() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('DATA SOURCE', style: _eyebrowStyle),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _folderController,
                    onChanged: (_) {
                      setState(() {
                        _dataset = null;
                        _zones = [];
                        _error = null;
                      });
                    },
                    decoration: const InputDecoration(
                      hintText: r'C:\path\to\C - NYC taxi trips',
                      prefixIcon: Icon(Icons.folder_open_outlined),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _chooseFolder,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Browse'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('YEARS', style: _eyebrowStyle),
                for (final year in _years)
                  FilterChip(
                    label: Text('$year'),
                    selected: _selectedYears.contains(year),
                    onSelected: _loading
                        ? null
                        : (selected) {
                            setState(() {
                              if (selected) {
                                _selectedYears.add(year);
                              } else {
                                _selectedYears.remove(year);
                              }
                            });
                          },
                  ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: _loading ? null : _analyze,
                  icon: _loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: Text(_loading ? 'Analyzing…' : 'Analyze data'),
                ),
                if (_dataset != null && !_loading)
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _dataset = null;
                        _status = 'Choose years, then analyze the CSV files.';
                      });
                    },
                    icon: const Icon(Icons.clear),
                    label: const Text('Clear'),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: 10,
                      height: 10,
                      child: CircularProgressIndicator(strokeWidth: 1.5),
                    ),
                  ),
                Expanded(
                  child: Text(
                    _loading && _progressFile.isNotEmpty
                        ? '$_status · ${_formatNumber(_progressRows)} rows in current file'
                        : _status,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!_loading && _dataset == null)
                  const Text(
                    'Only selected years are scanned',
                    style: TextStyle(fontSize: 12, color: Color(0xFF7C8B90)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMapCard(int maxCount, {double? height}) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Trips by taxi zone',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Darker zones have more ${_showPickups ? 'pickups' : 'dropoffs'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: true,
                        label: Text('Pickups'),
                        icon: Icon(Icons.login_rounded),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text('Dropoffs'),
                        icon: Icon(Icons.logout_rounded),
                      ),
                    ],
                    selected: {_showPickups},
                    onSelectionChanged: (selection) => setState(() {
                      _showPickups = selection.first;
                      _tablePage = 0;
                    }),
                    showSelectedIcon: false,
                  ),
                ],
              ),
            ),
            Expanded(
              child: _zones.isEmpty
                  ? const _MapPlaceholder()
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: ZoneMap(
                        zones: _zones,
                        stats: _dataset?.zoneStats ?? const {},
                        borough: _borough,
                        selectedZoneId: _selectedZoneId,
                        showPickups: _showPickups,
                        onZoneSelected: (id) {
                          final zone = _zones.firstWhere(
                            (item) => item.id == id,
                          );
                          setState(() {
                            _borough = zone.borough;
                            _selectedZoneId = id;
                            _tablePage = 0;
                          });
                        },
                      ),
                    ),
            ),
            _MapLegend(maxCount: maxCount),
          ],
        ),
      ),
    );
  }

  Widget _buildZonePanel({double? height}) {
    final filteredZones = _visibleZones;
    final selectedZone = _selectedZoneId == null
        ? null
        : _zones.where((zone) => zone.id == _selectedZoneId).firstOrNull;
    final selectedStats = selectedZone == null
        ? null
        : _dataset?.zoneStats[selectedZone.id];

    return Card(
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AREA FILTERS', style: _eyebrowStyle),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: _borough,
                    decoration: const InputDecoration(
                      labelText: 'Borough',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All boroughs'),
                      ),
                      for (final borough in _boroughs)
                        DropdownMenuItem<String?>(
                          value: borough,
                          child: Text(borough),
                        ),
                    ],
                    onChanged: _selectBorough,
                  ),
                  const SizedBox(height: 9),
                  DropdownButtonFormField<int?>(
                    initialValue: _selectedZoneId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Taxi zone',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('All zones'),
                      ),
                      for (final zone in _zones.where(
                        (item) => _borough == null || item.borough == _borough,
                      ))
                        DropdownMenuItem<int?>(
                          value: zone.id,
                          child: Text('${zone.name} · ${zone.id}'),
                        ),
                    ],
                    onChanged: (id) => setState(() {
                      _selectedZoneId = id;
                      _tablePage = 0;
                    }),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (selectedZone != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: _SelectedZoneDetails(
                  zone: selectedZone,
                  stats: selectedStats,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Text(
                  'Select a zone on the map or from the list.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Zones in view',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${_formatNumber(filteredZones.length)} zones',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Expanded(
              child: filteredZones.isEmpty
                  ? const Center(child: Text('No taxi zones found.'))
                  : ListView.builder(
                      itemCount: filteredZones.length,
                      itemBuilder: (context, index) {
                        final zone = filteredZones[index];
                        final count = _countFor(zone);
                        return ListTile(
                          dense: true,
                          selected: zone.id == _selectedZoneId,
                          selectedTileColor: const Color(0xFFEAF4F2),
                          onTap: () => setState(() {
                            _borough = zone.borough;
                            _selectedZoneId = zone.id;
                            _tablePage = 0;
                          }),
                          title: Text(
                            zone.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text('${zone.borough} · Zone ${zone.id}'),
                          trailing: Text(
                            _formatNumber(count),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF17323B),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTripTable() {
    final rows = _matchingRows;
    final pageCount = (rows.length / _tablePageSize).ceil();
    final currentPage = pageCount == 0 ? 0 : _tablePage.clamp(0, pageCount - 1);
    final start = currentPage * _tablePageSize;
    final pageRows = rows.skip(start).take(_tablePageSize).toList();
    final dataset = _dataset;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final title = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Trip rows',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Showing sampled ${_showPickups ? 'pickup' : 'drop-off'} rows for $_tableAreaDescription',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                );
                final search = SizedBox(
                  width: constraints.maxWidth < 700 ? double.infinity : 250,
                  child: TextField(
                    controller: _tableSearchController,
                    onChanged: (_) => setState(() => _tablePage = 0),
                    decoration: InputDecoration(
                      hintText: 'Search rows',
                      prefixIcon: const Icon(Icons.search, size: 19),
                      suffixIcon: _tableSearchController.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _tableSearchController.clear();
                                setState(() => _tablePage = 0);
                              },
                              icon: const Icon(Icons.close, size: 17),
                              tooltip: 'Clear search',
                            ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                );
                if (constraints.maxWidth < 700) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, const SizedBox(height: 10), search],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 12),
                    search,
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              dataset == null
                  ? 'Analyze a year to load trip rows. Rows are sampled while the source files are streamed.'
                  : '${_formatNumber(rows.length)} sampled rows match · up to ${TaxiDataLoader.sampleLimitPerZonePerYear} rows per zone and year are retained to limit memory use',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (dataset == null)
              const _TablePlaceholder(
                message: 'Trip rows will appear here after analysis.',
              )
            else if (pageRows.isEmpty)
              _TablePlaceholder(
                message: _tableSearchController.text.isNotEmpty
                    ? 'No sampled rows match "${_tableSearchController.text}".'
                    : 'No sampled rows for this area and direction. Try another zone or switch between pickups and drop-offs.',
              )
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 42,
                    dataRowMinHeight: 38,
                    dataRowMaxHeight: 46,
                    horizontalMargin: 14,
                    columnSpacing: 20,
                    columns: [
                      const DataColumn(label: Text('Year')),
                      for (final header in dataset.headers)
                        DataColumn(label: Text(header)),
                    ],
                    rows: [
                      for (final row in pageRows)
                        DataRow(
                          cells: [
                            DataCell(Text('${row.year}')),
                            for (final header in dataset.headers)
                              DataCell(
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 180,
                                  ),
                                  child: Text(
                                    row.valueFor(header).isEmpty
                                        ? '—'
                                        : row.valueFor(header),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            if (dataset != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      rows.isEmpty
                          ? '0 rows'
                          : '${start + 1}–${start + pageRows.length} of ${rows.length}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: currentPage > 0
                          ? () => setState(() => _tablePage = currentPage - 1)
                          : null,
                      tooltip: 'Previous page',
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      '${pageCount == 0 ? 0 : currentPage + 1} / $pageCount',
                    ),
                    IconButton(
                      onPressed: currentPage + 1 < pageCount
                          ? () => setState(() => _tablePage = currentPage + 1)
                          : null,
                      tooltip: 'Next page',
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      letterSpacing: 0.7,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF7B8A8F),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF17323B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectedZoneDetails extends StatelessWidget {
  const _SelectedZoneDetails({required this.zone, required this.stats});

  final TaxiZone zone;
  final ZoneTripStats? stats;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          zone.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          '${zone.borough} · Zone ${zone.id}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _DetailValue(
                label: 'Pickups',
                value: _formatNumber(stats?.pickups ?? 0),
              ),
            ),
            Expanded(
              child: _DetailValue(
                label: 'Dropoffs',
                value: _formatNumber(stats?.dropoffs ?? 0),
              ),
            ),
            Expanded(
              child: _DetailValue(
                label: 'Avg. fare',
                value: '\$${(stats?.averageFare ?? 0).toStringAsFixed(2)}',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DetailValue extends StatelessWidget {
  const _DetailValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF17323B),
          ),
        ),
      ],
    );
  }
}

class _MapLegend extends StatelessWidget {
  const _MapLegend({required this.maxCount});

  final int maxCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: const Color(0xFFE7ECEF),
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: const Color(0xFFA8B5BA)),
            ),
          ),
          const SizedBox(width: 6),
          const Text('No trips', style: TextStyle(fontSize: 11)),
          const SizedBox(width: 14),
          const Text('Fewer', style: TextStyle(fontSize: 11)),
          const SizedBox(width: 7),
          Container(
            width: 78,
            height: 9,
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(99)),
              gradient: LinearGradient(
                colors: [Color(0xFFD8EEE9), Color(0xFF087F73)],
              ),
            ),
          ),
          const SizedBox(width: 7),
          const Text('More', style: TextStyle(fontSize: 11)),
          const Spacer(),
          Text(
            'Max ${_formatNumber(maxCount)}',
            style: const TextStyle(fontSize: 11, color: Color(0xFF718187)),
          ),
        ],
      ),
    );
  }
}

class _MapPlaceholder extends StatelessWidget {
  const _MapPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.map_outlined, size: 46, color: Color(0xFF9BA9AD)),
            const SizedBox(height: 10),
            Text(
              'Choose the dataset folder to load its taxi zone map.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _TablePlaceholder extends StatelessWidget {
  const _TablePlaceholder({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9F8),
        border: Border.all(color: const Color(0xFFE5EBE9)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1EF),
        border: Border.all(color: const Color(0xFFF1C7C0)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFAE4535), size: 19),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFF8C392D), fontSize: 13),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: onDismiss,
            icon: const Icon(Icons.close, size: 17),
            tooltip: 'Dismiss',
          ),
        ],
      ),
    );
  }
}

const _eyebrowStyle = TextStyle(
  fontSize: 10,
  letterSpacing: 0.9,
  fontWeight: FontWeight.w700,
  color: Color(0xFF74848A),
);

String _formatNumber(int value) => value.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (match) => ',',
);

extension _SortedList<T extends Comparable<T>> on List<T> {
  List<T> sorted() => [...this]..sort();
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
