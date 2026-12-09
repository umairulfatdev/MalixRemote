import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../services/api_service.dart';

const Color _background = Color(0xFF08090C);
const Color _panel = Color(0xFF12151B);
const Color _panelLight = Color(0xFF191D25);
const Color _gold = Color(0xFFE5B84B);
const Color _muted = Color(0xFF9299A6);
const Color _green = Color(0xFF42D69A);
const Color _red = Color(0xFFFF6474);
const Color _blue = Color(0xFF55C7D9);

class CommandsScreen extends StatefulWidget {
  final ApiService api;
  final List<Map<String, dynamic>> devices;
  final int selectedIndex;
  final ValueChanged<int> onDeviceChanged;

  const CommandsScreen({
    super.key,
    required this.api,
    required this.devices,
    required this.selectedIndex,
    required this.onDeviceChanged,
  });

  @override
  State<CommandsScreen> createState() => _CommandsScreenState();
}

class _CommandsScreenState extends State<CommandsScreen> {
  final TextEditingController _messageController = TextEditingController();
  bool _sending = false;
  String? _lastResult;
  String? _lastError;
  List<Map<String, dynamic>> _history = [];
  bool _loadingHistory = false;

  Map<String, dynamic>? get _selectedDevice =>
      widget.devices.isEmpty ? null : widget.devices[widget.selectedIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadHistory());
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final device = _selectedDevice;
    if (device == null) return;
    setState(() => _loadingHistory = true);
    try {
      final data = await widget.api.getCommandHistory('${device['deviceId']}');
      final raw = data['history'];
      if (!mounted) return;
      setState(() {
        _history = raw is List
            ? raw
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : [];
        _loadingHistory = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingHistory = false);
    }
  }

  Future<void> _sendCommand(
    String type, {
    Map<String, dynamic>? payload,
  }) async {
    final device = _selectedDevice;
    if (device == null) return;
    setState(() {
      _sending = true;
      _lastResult = null;
      _lastError = null;
    });
    try {
      await widget.api.sendCommand(
        '${device['deviceId']}',
        type,
        payload: payload,
      );
      if (!mounted) return;
      setState(() {
        _lastResult =
            'Command "$type" queued. Agent will execute in a few seconds.';
        _sending = false;
      });
      await _loadHistory();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _lastError = e.toString();
        _sending = false;
      });
    }
  }

  Future<void> _confirmAndSend(
    String type,
    String title,
    String description,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _panel,
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('CONFIRM'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _sendCommand(type);
    }
  }

  Future<void> _sendMessageDialog() async {
    _messageController.clear();
    final sent = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _panel,
        title: const Text('Send Message to PC'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _messageController,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Message',
                hintText: 'Type message to display on PC',
                prefixIcon: Icon(Icons.message_outlined),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('SEND'),
          ),
        ],
      ),
    );
    if (sent == true) {
      final text = _messageController.text.trim();
      if (text.isNotEmpty) {
        await _sendCommand('message', payload: {'text': text});
      }
    }
  }

  Future<void> _uploadFile() async {
    final device = _selectedDevice;
    if (device == null) return;

    setState(() {
      _sending = true;
      _lastResult = null;
      _lastError = null;
    });

    try {
      // Naye file_picker (v8+) ke liye sahi tareeqa
      final List<PlatformFile> result = await FilePicker.pickFiles();

      if (result != null && result.isNotEmpty && result.first.path != null) {
        final file = result.first;
        final fileName = file.name;

        // File ka data read karein
        final fileBytes = await File(file.path!).readAsBytes();

        setState(() {
          _lastResult = 'Uploading $fileName... Please wait.';
        });

        await widget.api.uploadFile(
          '${device['deviceId']}',
          fileBytes,
          fileName,
        );

        if (!mounted) return;
        setState(() {
          _lastResult =
              'File "$fileName" sent to PC successfully! Check PC Downloads folder.';
          _sending = false;
        });
        await _loadHistory();
      } else {
        setState(() {
          _sending = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _lastError = e.toString();
        _sending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: RefreshIndicator(
          color: _gold,
          backgroundColor: _panel,
          onRefresh: _loadHistory,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
            children: [
              _header(),
              const SizedBox(height: 16),
              if (widget.devices.isEmpty)
                _emptyState()
              else ...[
                _deviceSelector(),
                const SizedBox(height: 18),
                _sectionTitle('QUICK COMMANDS', 'Choose an action to send'),
                const SizedBox(height: 10),
                _commandGrid(),
                const SizedBox(height: 18),
                _sectionTitle('MESSAGE', 'Display a message on PC'),
                const SizedBox(height: 10),
                _messageButton(),
                const SizedBox(height: 10),
                _sectionTitle('FILE TRANSFER', 'Send files to PC'),
                const SizedBox(height: 10),
                _fileUploadButton(),
                const SizedBox(height: 18),
                if (_sending) _statusBox('Sending...', _blue),
                if (_lastResult != null) _statusBox(_lastResult!, _green),
                if (_lastError != null) _statusBox(_lastError!, _red),
                const SizedBox(height: 18),
                _sectionTitle(
                  'RECENT COMMANDS',
                  _loadingHistory ? 'Loading...' : '${_history.length} entries',
                ),
                const SizedBox(height: 10),
                if (_history.isEmpty)
                  _panelBox(
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'No commands sent yet',
                          style: TextStyle(color: _muted, fontSize: 12),
                        ),
                      ),
                    ),
                  )
                else
                  ..._history.take(10).map(_historyItem),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() => Row(
    children: [
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          gradient: const LinearGradient(colors: [_gold, Color(0xFF8C641E)]),
        ),
        child: const Icon(Icons.bolt_rounded, color: Colors.black, size: 25),
      ),
      const SizedBox(width: 12),
      const Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'REMOTE COMMANDS',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
            Text(
              'POWER CONTROL',
              style: TextStyle(fontSize: 9, color: _muted, letterSpacing: 1.6),
            ),
          ],
        ),
      ),
      IconButton(
        tooltip: 'Refresh history',
        onPressed: _loadHistory,
        icon: const Icon(Icons.refresh_rounded, color: _gold),
      ),
    ],
  );

  Widget _emptyState() => _panelBox(
    const Padding(
      padding: EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(Icons.devices_other_rounded, color: _gold, size: 40),
          SizedBox(height: 10),
          Text(
            'No devices online',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 6),
          Text(
            'Connect to server and start an agent first.',
            style: TextStyle(color: _muted, fontSize: 12),
          ),
        ],
      ),
    ),
  );

  Widget _deviceSelector() => Container(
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
                final online = d['online'] == true;
                return DropdownMenuItem(
                  value: index,
                  child: Text(
                    '${d['deviceName']}  •  ${online ? "ONLINE" : "OFFLINE"}',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }),
              onChanged: (v) {
                if (v != null) {
                  widget.onDeviceChanged(v);
                  _loadHistory();
                }
              },
            ),
          ),
        ),
      ],
    ),
  );

  Widget _commandGrid() {
    final items = <_CommandDef>[
      _CommandDef(
        'ping',
        'Ping',
        'Check device response',
        Icons.wifi_tethering_rounded,
        _green,
        false,
      ),
      _CommandDef(
        'lock',
        'Lock',
        'Lock Windows session',
        Icons.lock_rounded,
        _gold,
        true,
      ),
      _CommandDef(
        'sleep',
        'Sleep',
        'Put PC to sleep',
        Icons.bedtime_rounded,
        _blue,
        true,
      ),
      _CommandDef(
        'restart',
        'Restart',
        'Restart in 30 seconds',
        Icons.restart_alt_rounded,
        _gold,
        true,
      ),
      _CommandDef(
        'shutdown',
        'Shutdown',
        'Shutdown in 30 seconds',
        Icons.power_settings_new_rounded,
        _red,
        true,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: items.map((cmd) {
            return SizedBox(width: width, child: _commandButton(cmd));
          }).toList(),
        );
      },
    );
  }

  Widget _commandButton(_CommandDef cmd) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: _sending
          ? null
          : () {
              if (cmd.confirm) {
                _confirmAndSend(
                  cmd.type,
                  cmd.title,
                  '${cmd.description}\n\nAre you sure?',
                );
              } else {
                _sendCommand(cmd.type);
              }
            },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: .06)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(cmd.icon, color: cmd.color, size: 26),
            const SizedBox(height: 12),
            Text(
              cmd.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              cmd.description,
              style: const TextStyle(fontSize: 10, color: _muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _messageButton() => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: _sending ? null : _sendMessageDialog,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .06)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _blue.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.message_rounded, color: _blue, size: 22),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Send Message',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 3),
                Text(
                  'Display text on PC agent console',
                  style: TextStyle(fontSize: 11, color: _muted),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: _muted),
        ],
      ),
    ),
  );

  Widget _fileUploadButton() => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: _sending ? null : _uploadFile,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .06)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _green.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.upload_file_rounded,
              color: _green,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Send File to PC',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 3),
                Text(
                  'Upload a file to PC Downloads folder',
                  style: TextStyle(fontSize: 11, color: _muted),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: _muted),
        ],
      ),
    ),
  );

  Widget _historyItem(Map<String, dynamic> cmd) {
    final status = '${cmd['status'] ?? 'unknown'}';
    final type = '${cmd['type'] ?? 'unknown'}';
    final createdAt = DateTime.tryParse('${cmd['createdAt'] ?? ''}');
    final time = createdAt != null
        ? '${createdAt.toLocal().hour.toString().padLeft(2, '0')}:${createdAt.toLocal().minute.toString().padLeft(2, '0')}:${createdAt.toLocal().second.toString().padLeft(2, '0')}'
        : '—';
    Color statusColor;
    switch (status) {
      case 'completed':
        statusColor = _green;
        break;
      case 'failed':
      case 'expired':
      case 'dropped':
        statusColor = _red;
        break;
      default:
        statusColor = _gold;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _panelBox(
        Row(
          children: [
            Icon(
              status == 'completed'
                  ? Icons.check_circle_rounded
                  : Icons.info_rounded,
              color: statusColor,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    type.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    time,
                    style: const TextStyle(fontSize: 10, color: _muted),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: .15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                status.toUpperCase(),
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w800,
                  color: statusColor,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) => Row(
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

  Widget _statusBox(String text, Color color) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: .22)),
    ),
    child: Row(
      children: [
        Icon(
          color == _green ? Icons.check_circle_outline : Icons.error_outline,
          color: color,
          size: 18,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 11, color: Colors.white70),
          ),
        ),
      ],
    ),
  );
}

class _CommandDef {
  final String type;
  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final bool confirm;
  const _CommandDef(
    this.type,
    this.title,
    this.description,
    this.icon,
    this.color,
    this.confirm,
  );
}
