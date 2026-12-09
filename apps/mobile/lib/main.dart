import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/chat_screen.dart';
import 'screens/commands_screen.dart';
import 'screens/screen_view.dart'; // Naya import
import 'services/api_service.dart';
import 'services/ws_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MalixRemoteApp());
}

const Color _background = Color(0xFF08090C);
const Color _panel = Color(0xFF12151B);
const Color _panelLight = Color(0xFF191D25);
const Color _gold = Color(0xFFE5B84B);
const Color _muted = Color(0xFF9299A6);
const Color _green = Color(0xFF42D69A);
const Color _red = Color(0xFFFF6474);

class MalixRemoteApp extends StatelessWidget {
  const MalixRemoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MALIX REMOTE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: _background,
        colorScheme: const ColorScheme.dark(
          primary: _gold,
          secondary: _gold,
          surface: _panel,
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const RootShell(),
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  final ApiService _api = ApiService();
  final WsService _ws = WsService();

  int _tabIndex = 0;
  String _serverUrl = 'http://10.0.2.2:8787';
  String _adminToken = '';
  bool _configured = false;

  List<Map<String, dynamic>> _devices = [];
  List<Map<String, dynamic>> _alerts = [];
  int _selectedDeviceIndex = 0;

  @override
  void initState() {
    super.initState();
    _loadSavedConfig();
  }

  @override
  void dispose() {
    _api.dispose();
    _ws.dispose();
    super.dispose();
  }

  Future<void> _loadSavedConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final url = prefs.getString('serverUrl');
      final token = prefs.getString('adminToken');
      if (url != null && token != null && url.isNotEmpty && token.isNotEmpty) {
        setState(() {
          _serverUrl = url;
          _adminToken = token;
        });
        _applyConfig(url, token);
      }
    } catch (_) {}
  }

  Future<void> _saveConfig(String url, String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('serverUrl', url);
      await prefs.setString('adminToken', token);
    } catch (_) {}
  }

  // Naya Logout Function
  Future<void> _logout() async {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _panel,
        title: const Text('Disconnect'),
        content: const Text(
          'Are you sure you want to disconnect from the server?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _red,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.clear();

              if (!mounted) return;
              Navigator.pop(context);

              setState(() {
                _configured = false;
                _serverUrl = 'http://10.0.2.2:8787';
                _adminToken = '';
                _devices = [];
                _alerts = [];
              });
            },
            child: const Text('DISCONNECT'),
          ),
        ],
      ),
    );
  }

  void _applyConfig(String url, String token) {
    _api.configure(baseUrl: url, adminToken: token);
    _ws.configure(baseUrl: url, adminToken: token);
    setState(() {
      _serverUrl = url;
      _adminToken = token;
      _configured = true;
    });
  }

  // QR Scanner Function
  Future<void> _scanQRCode() async {
    final qrResult = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const QrScannerScreen()),
    );

    if (qrResult != null && qrResult is Map<String, dynamic>) {
      final url = qrResult['url'];
      final token = qrResult['token'];

      _applyConfig(url, token);
      await _saveConfig(url, token);
      await _refreshDevices();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Connected successfully!'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _refreshDevices() async {
    if (!_configured) return;
    try {
      final data = await _api.getMonitoring();
      final rawDevices = data['devices'];
      final rawAlerts = data['alerts'];
      final devices = rawDevices is List
          ? rawDevices
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : <Map<String, dynamic>>[];
      final alerts = rawAlerts is List
          ? rawAlerts
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _alerts = alerts;
        if (devices.isNotEmpty) {
          _selectedDeviceIndex = _selectedDeviceIndex.clamp(
            0,
            devices.length - 1,
          );
        }
      });
    } catch (_) {}
  }

  void _onDeviceChanged(int index) {
    setState(() => _selectedDeviceIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    if (!_configured) {
      return Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.security_rounded, color: _gold, size: 52),
                  const SizedBox(height: 18),
                  const Text(
                    'Welcome to MALIX REMOTE',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Scan the QR Code on your PC to connect instantly.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted, fontSize: 12, height: 1.5),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _scanQRCode,
                    style: FilledButton.styleFrom(
                      backgroundColor: _gold,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 14,
                      ),
                    ),
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('SCAN QR CODE'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: _background,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          DashboardTab(
            api: _api,
            devices: _devices,
            alerts: _alerts,
            selectedIndex: _selectedDeviceIndex,
            onDeviceChanged: _onDeviceChanged,
            onRefresh: _refreshDevices,
            onOpenSettings: _scanQRCode,
            onLogout: _logout,
            serverUrl: _serverUrl,
          ),
          CommandsScreen(
            api: _api,
            devices: _devices,
            selectedIndex: _selectedDeviceIndex,
            onDeviceChanged: _onDeviceChanged,
          ),
          ChatScreen(
            ws: _ws,
            devices: _devices,
            selectedIndex: _selectedDeviceIndex,
            onDeviceChanged: _onDeviceChanged,
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: _panel,
          border: Border(top: BorderSide(color: Color(0xFF1F232C))),
        ),
        child: BottomNavigationBar(
          currentIndex: _tabIndex,
          onTap: (i) => setState(() => _tabIndex = i),
          backgroundColor: Colors.transparent,
          selectedItemColor: _gold,
          unselectedItemColor: _muted,
          type: BottomNavigationBarType.fixed,
          selectedFontSize: 10,
          unselectedFontSize: 10,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_rounded),
              label: 'DASHBOARD',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.bolt_rounded),
              label: 'COMMANDS',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.forum_rounded),
              label: 'CHAT',
            ),
          ],
        ),
      ),
    );
  }
}

// ===== QR SCANNER SCREEN =====
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController controller = MobileScannerController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        title: const Text('Scan QR Code'),
        backgroundColor: _panel,
        iconTheme: const IconThemeData(color: _gold),
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: controller,
            onDetect: (capture) {
              final List<Barcode> barcodes = capture.barcodes;
              for (final barcode in barcodes) {
                if (barcode.rawValue != null) {
                  try {
                    final data = jsonDecode(barcode.rawValue!);
                    if (data is Map &&
                        data.containsKey('url') &&
                        data.containsKey('token')) {
                      controller.stop();
                      Navigator.pop(context, data);
                      break;
                    }
                  } catch (e) {
                    // Ignore invalid QR codes
                  }
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(color: _gold, width: 2),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          Positioned(
            bottom: 50,
            left: 0,
            right: 0,
            child: const Text(
              'Point camera at QR Code on PC screen',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DashboardTab extends StatefulWidget {
  final ApiService api;
  final List<Map<String, dynamic>> devices;
  final List<Map<String, dynamic>> alerts;
  final int selectedIndex;
  final ValueChanged<int> onDeviceChanged;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenSettings;
  final VoidCallback onLogout;
  final String serverUrl;

  const DashboardTab({
    super.key,
    required this.api,
    required this.devices,
    required this.alerts,
    required this.selectedIndex,
    required this.onDeviceChanged,
    required this.onRefresh,
    required this.onOpenSettings,
    required this.onLogout,
    required this.serverUrl,
  });

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  Timer? _poller;
  List<Map<String, dynamic>> _history = [];
  bool _loading = false;
  DateTime? _updatedAt;

  Map<String, dynamic>? get _selectedDevice =>
      widget.devices.isEmpty ? null : widget.devices[widget.selectedIndex];

  Map<String, dynamic>? get _metrics {
    final value = _selectedDevice?['metrics'];
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  @override
  void initState() {
    super.initState();
    _poller = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _refreshAll(silent: true),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshAll());
  }

  @override
  void dispose() {
    _poller?.cancel();
    super.dispose();
  }

  Future<void> _refreshAll({bool silent = false}) async {
    if (_loading) return;
    _loading = true;
    if (!silent) setState(() {});
    try {
      await widget.onRefresh();
      final device = _selectedDevice;
      if (device != null) {
        final id = Uri.encodeComponent('${device['deviceId']}');
        final data = await widget.api.getHistory(id, limit: 60);
        final raw = data['history'];
        if (!mounted) return;
        setState(() {
          _history = raw is List
              ? raw
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList()
              : <Map<String, dynamic>>[];
          _updatedAt = DateTime.now();
        });
      }
    } catch (_) {
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final onlineCount = widget.devices.where((d) => d['online'] == true).length;
    final metrics = _metrics;

    return SafeArea(
      child: RefreshIndicator(
        color: _gold,
        backgroundColor: _panel,
        onRefresh: _refreshAll,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _buildHeader(onlineCount)),
            SliverToBoxAdapter(child: _buildConnectionState()),
            if (widget.devices.isEmpty)
              SliverFillRemaining(hasScrollBody: false, child: _emptyState())
            else ...[
              SliverToBoxAdapter(
                child: _sectionTitle(
                  'SYSTEM OVERVIEW',
                  'Live device telemetry',
                ),
              ),
              SliverToBoxAdapter(child: _buildDeviceSelector()),
              SliverToBoxAdapter(child: _buildMetricGrid(metrics)),
              SliverToBoxAdapter(child: _buildAlerts()),
              SliverToBoxAdapter(
                child: _sectionTitle(
                  'PERFORMANCE HISTORY',
                  'Last 60 telemetry samples',
                ),
              ),
              SliverToBoxAdapter(child: _buildHistoryChart()),
              SliverToBoxAdapter(
                child: _sectionTitle(
                  'DEVICE INVENTORY',
                  '${widget.devices.length} registered devices',
                ),
              ),
              SliverList.builder(
                itemCount: widget.devices.length,
                itemBuilder: (context, index) =>
                    _deviceTile(widget.devices[index], index),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 28)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(int onlineCount) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              gradient: const LinearGradient(
                colors: [_gold, Color(0xFF8C641E)],
              ),
              boxShadow: [
                BoxShadow(color: _gold.withValues(alpha: .18), blurRadius: 18),
              ],
            ),
            child: const Icon(Icons.hub_rounded, color: Colors.black, size: 25),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MALIX REMOTE',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
                Text(
                  'ADVANCED SYSTEM CONTROL',
                  style: TextStyle(
                    fontSize: 9,
                    color: _muted,
                    letterSpacing: 1.6,
                  ),
                ),
              ],
            ),
          ),
          _statusPill('$onlineCount ONLINE', onlineCount > 0),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Connection settings',
            onPressed: widget.onOpenSettings,
            icon: const Icon(Icons.tune_rounded, color: _gold),
          ),
          // Naya Screen View Button
          IconButton(
            tooltip: 'View Screen',
            onPressed: () {
              final device = _selectedDevice;
              if (device != null) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ScreenView(
                      api: widget.api,
                      deviceId: '${device['deviceId']}',
                      deviceName: '${device['deviceName']}',
                    ),
                  ),
                );
              }
            },
            icon: const Icon(Icons.monitor_rounded, color: _gold),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout_rounded, color: _red),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionState() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Row(
        children: [
          const Icon(Icons.circle, size: 7, color: _green),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              'SERVER CONNECTED  •  ${widget.serverUrl.replaceFirst(RegExp(r'^https?://'), '')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _muted,
                fontSize: 10,
                letterSpacing: 1.1,
              ),
            ),
          ),
          if (_updatedAt != null)
            Text(
              'Updated ${_time(_updatedAt!.toIso8601String())}',
              style: const TextStyle(color: _muted, fontSize: 10),
            ),
          if (_loading) ...[
            const SizedBox(width: 8),
            const SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(strokeWidth: 2, color: _gold),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
              color: _gold,
            ),
          ),
        ),
        Text(subtitle, style: const TextStyle(fontSize: 10, color: _muted)),
      ],
    ),
  );

  Widget _buildDeviceSelector() {
    final device = _selectedDevice;
    if (device == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: .06)),
        ),
        child: Row(
          children: [
            const Icon(Icons.computer_rounded, color: _gold, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: widget.selectedIndex,
                  isExpanded: true,
                  dropdownColor: _panelLight,
                  items: List.generate(widget.devices.length, (index) {
                    final d = widget.devices[index];
                    return DropdownMenuItem(
                      value: index,
                      child: Text(
                        '${d['deviceName']}  •  ${d['platform']}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }),
                  onChanged: (value) {
                    if (value != null) widget.onDeviceChanged(value);
                  },
                ),
              ),
            ),
            _statusPill(
              device['online'] == true ? 'ONLINE' : 'OFFLINE',
              device['online'] == true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricGrid(Map<String, dynamic>? m) {
    final diskPercent = m == null || (m['diskTotalGB'] as num? ?? 0) <= 0
        ? 0.0
        : ((m['diskUsedGB'] as num).toDouble() /
                  (m['diskTotalGB'] as num).toDouble() *
                  100)
              .clamp(0, 100)
              .toDouble();
    final battery = m?['batteryPercent'] as num?;
    final batteryCharging = m?['batteryCharging'] == true;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth - 12) / 2;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: width,
                child: _metricCard(
                  'CPU USAGE',
                  _percent(m?['cpuUsagePercent']),
                  _number(m?['cpuUsagePercent']) / 100,
                  Icons.memory_rounded,
                  _number(m?['cpuUsagePercent']) >= 85 ? _red : _gold,
                  'Processor load',
                ),
              ),
              SizedBox(
                width: width,
                child: _metricCard(
                  'MEMORY',
                  _percent(m?['ramUsedPercent']),
                  _number(m?['ramUsedPercent']) / 100,
                  Icons.storage_rounded,
                  _number(m?['ramUsedPercent']) >= 90 ? _red : _gold,
                  m == null
                      ? 'Waiting for telemetry'
                      : '${_fixed(m['ramAvailableGB'])} GB available / ${_fixed(m['ramTotalGB'])} GB',
                ),
              ),
              SizedBox(
                width: width,
                child: _metricCard(
                  'DISK SPACE',
                  '${diskPercent.toStringAsFixed(1)}%',
                  diskPercent / 100,
                  Icons.disc_full_rounded,
                  diskPercent >= 90 ? _red : _gold,
                  m == null
                      ? 'Waiting for telemetry'
                      : '${_fixed(m['diskFreeGB'])} GB free of ${_fixed(m['diskTotalGB'])} GB',
                ),
              ),
              SizedBox(
                width: width,
                child: _metricCard(
                  'BATTERY',
                  battery == null ? 'N/A' : '${battery.toInt()}%',
                  battery == null ? 0 : battery.toDouble() / 100,
                  Icons.battery_charging_full_rounded,
                  battery != null && battery <= 15 && !batteryCharging
                      ? _red
                      : _gold,
                  battery == null
                      ? 'Not reported'
                      : batteryCharging
                      ? 'Charging'
                      : 'On battery',
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _metricCard(
    String title,
    String value,
    double progress,
    IconData icon,
    Color accent,
    String subtitle,
  ) {
    final safeProgress = progress.clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colors.white.withValues(alpha: .055)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: accent),
              const Spacer(),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 9,
                  color: _muted,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Text(
            value,
            style: const TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w800,
              letterSpacing: -.8,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: safeProgress,
              minHeight: 5,
              backgroundColor: Colors.white.withValues(alpha: .08),
              valueColor: AlwaysStoppedAnimation(accent),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: _muted),
          ),
        ],
      ),
    );
  }

  Widget _buildAlerts() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'SYSTEM ALERTS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                    color: _gold,
                  ),
                ),
              ),
              _statusPill(
                '${widget.alerts.length} ACTIVE',
                widget.alerts.isNotEmpty,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (widget.alerts.isEmpty)
            _panelBox(
              Row(
                children: [
                  const Icon(
                    Icons.verified_user_outlined,
                    color: _green,
                    size: 19,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _metrics == null
                          ? 'No telemetry received yet.'
                          : 'No active resource alerts. System looks healthy.',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            )
          else
            ...widget.alerts.take(6).map((alert) {
              final critical = alert['severity'] == 'critical';
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _panelBox(
                  Row(
                    children: [
                      Icon(
                        critical
                            ? Icons.error_rounded
                            : Icons.warning_amber_rounded,
                        color: critical ? _red : _gold,
                        size: 19,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${alert['deviceName'] ?? 'Device'}  •  ${alert['message'] ?? 'Resource warning'}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${alert['value'] ?? ''}%  •  Threshold ${alert['threshold'] ?? ''}%',
                              style: const TextStyle(
                                fontSize: 10,
                                color: _muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        critical ? 'CRITICAL' : 'WARNING',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: critical ? _red : _gold,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildHistoryChart() {
    if (_history.length < 2) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: _panelBox(
          const SizedBox(
            height: 110,
            child: Center(
              child: Text(
                'Collecting history samples…',
                style: TextStyle(color: _muted, fontSize: 12),
              ),
            ),
          ),
        ),
      );
    }
    final cpu = _history
        .map((e) => (e['cpuUsagePercent'] as num?)?.toDouble() ?? 0)
        .toList();
    final ram = _history
        .map((e) => (e['ramUsedPercent'] as num?)?.toDouble() ?? 0)
        .toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: _panelBox(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _legend(_gold, 'CPU'),
                const SizedBox(width: 18),
                _legend(const Color(0xFF55C7D9), 'RAM'),
                const Spacer(),
                Text(
                  '${_history.length} samples',
                  style: const TextStyle(color: _muted, fontSize: 10),
                ),
              ],
            ),
            const SizedBox(height: 15),
            SizedBox(
              height: 125,
              width: double.infinity,
              child: CustomPaint(painter: _HistoryPainter(cpu, ram)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legend(Color color, String label) => Row(
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 10, color: _muted)),
    ],
  );

  Widget _deviceTile(Map<String, dynamic> device, int index) {
    final selected = index == widget.selectedIndex;
    final online = device['online'] == true;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 9),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => widget.onDeviceChanged(index),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: selected ? _panelLight : _panel,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? _gold.withValues(alpha: .35)
                  : Colors.white.withValues(alpha: .05),
            ),
          ),
          child: Row(
            children: [
              Icon(
                device['platform'] == 'Windows'
                    ? Icons.desktop_windows_rounded
                    : Icons.devices_other_rounded,
                color: _gold,
                size: 21,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${device['deviceName'] ?? 'Unknown device'}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${device['platform'] ?? 'Device'}  •  ${_time('${device['lastSeen'] ?? ''}')}',
                      style: const TextStyle(fontSize: 10, color: _muted),
                    ),
                  ],
                ),
              ),
              _statusPill(online ? 'ONLINE' : 'OFFLINE', online),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusPill(String text, bool active) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: (active ? _green : _muted).withValues(alpha: .11),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: (active ? _green : _muted).withValues(alpha: .22),
      ),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 8,
        letterSpacing: .7,
        fontWeight: FontWeight.w800,
        color: active ? _green : _muted,
      ),
    ),
  );

  Widget _panelBox(Widget child) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _panel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white.withValues(alpha: .05)),
    ),
    child: child,
  );

  Widget _emptyState() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.devices_other_rounded, color: _gold, size: 46),
          const SizedBox(height: 16),
          const Text(
            'No registered devices',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Approve a device pairing request and start its agent. Then refresh this dashboard.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted, fontSize: 12),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: _refreshAll,
            icon: const Icon(Icons.refresh),
            label: const Text('REFRESH'),
          ),
        ],
      ),
    ),
  );

  String _percent(dynamic value) =>
      value is num ? '${value.toStringAsFixed(1)}%' : 'N/A';
  double _number(dynamic value) => value is num ? value.toDouble() : 0;
  String _fixed(dynamic value) =>
      value is num ? value.toStringAsFixed(1) : '0.0';
  String _time(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return 'No heartbeat';
    final local = date.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}:${local.second.toString().padLeft(2, '0')}';
  }
}

class _HistoryPainter extends CustomPainter {
  _HistoryPainter(this.cpu, this.ram);
  final List<double> cpu;
  final List<double> ram;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: .07)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    _drawLine(canvas, size, cpu, _gold);
    _drawLine(canvas, size, ram, const Color(0xFF55C7D9));
  }

  void _drawLine(Canvas canvas, Size size, List<double> values, Color color) {
    if (values.length < 2) return;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - (values[i].clamp(0, 100) / 100 * size.height);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _HistoryPainter oldDelegate) =>
      oldDelegate.cpu != cpu || oldDelegate.ram != ram;
}
