import 'package:flutter/material.dart';

import '../services/ws_service.dart';

const Color _background = Color(0xFF08090C);
const Color _panel = Color(0xFF12151B);
const Color _panelLight = Color(0xFF191D25);
const Color _gold = Color(0xFFE5B84B);
const Color _muted = Color(0xFF9299A6);
const Color _green = Color(0xFF42D69A);
const Color _red = Color(0xFFFF6474);
const Color _blue = Color(0xFF55C7D9);

class ChatScreen extends StatefulWidget {
  final WsService ws;
  final List<Map<String, dynamic>> devices;
  final int selectedIndex;
  final ValueChanged<int> onDeviceChanged;

  const ChatScreen({
    super.key,
    required this.ws,
    required this.devices,
    required this.selectedIndex,
    required this.onDeviceChanged,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<Map<String, dynamic>> _messages = [];
  bool _connected = false;
  bool _sending = false;

  Map<String, dynamic>? get _selectedDevice =>
      widget.devices.isEmpty ? null : widget.devices[widget.selectedIndex];

  @override
  void initState() {
    super.initState();
    widget.ws.onMessage = _handleMessage;
    widget.ws.onConnectionChanged = _handleConnection;
    _connected = widget.ws.isConnected;
    final device = _selectedDevice;
    if (device != null) {
      widget.ws.connect('${device['deviceId']}');
    }
  }

  @override
  void dispose() {
    widget.ws.onMessage = null;
    widget.ws.onConnectionChanged = null;
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleConnection(bool connected) {
    if (!mounted) return;
    setState(() => _connected = connected);
  }

  void _handleMessage(Map<String, dynamic> message) {
    if (!mounted) return;
    final type = message['type'];
    if (type == 'chat.message') {
      final msg = message['message'];
      if (msg is Map) {
        setState(() {
          _messages.add(Map<String, dynamic>.from(msg));
          _sending = false;
        });
        _scrollToBottom();
      }
    } else if (type == 'chat.history') {
      final raw = message['messages'];
      if (raw is List) {
        setState(() {
          _messages = raw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        });
        _scrollToBottom();
      }
    } else if (type == 'chat.sent') {
      final msg = message['message'];
      if (msg is Map) {
        setState(() {
          _sending = false;
          final newMsg = Map<String, dynamic>.from(msg);
          if (!_messages.any((m) => m['id'] == newMsg['id'])) {
            _messages.add(newMsg);
          }
        });
        _scrollToBottom();
      }
    } else if (type == 'error') {
      setState(() => _sending = false);
      _showError(message['error']?.toString() ?? 'Unknown error');
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showError(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: _red,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _send() {
    final text = _inputController.text.trim();
    if (text.isEmpty || _sending || !_connected) return;
    setState(() => _sending = true);
    _inputController.clear();
    widget.ws.sendMessage(text);
  }

  void _reconnect() {
    final device = _selectedDevice;
    if (device == null) return;
    widget.ws.disconnect();
    widget.ws.connect('${device['deviceId']}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            if (widget.devices.isNotEmpty) _deviceSelector(),
            _connectionBar(),
            Expanded(
              child: _messages.isEmpty
                  ? _emptyState()
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      itemCount: _messages.length,
                      itemBuilder: (context, index) =>
                          _messageBubble(_messages[index]),
                    ),
            ),
            _inputBar(),
          ],
        ),
      ),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            gradient: const LinearGradient(colors: [_gold, Color(0xFF8C641E)]),
          ),
          child: const Icon(Icons.forum_rounded, color: Colors.black, size: 22),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'CHAT',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              Text(
                'REAL-TIME MESSAGES',
                style: TextStyle(
                  fontSize: 9,
                  color: _muted,
                  letterSpacing: 1.6,
                ),
              ),
            ],
          ),
        ),
        _connectionPill(),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Reconnect',
          onPressed: _reconnect,
          icon: const Icon(Icons.refresh_rounded, color: _gold),
        ),
      ],
    ),
  );

  Widget _connectionPill() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: (_connected ? _green : _muted).withValues(alpha: .12),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: (_connected ? _green : _muted).withValues(alpha: .25),
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 7, color: _connected ? _green : _muted),
        const SizedBox(width: 6),
        Text(
          _connected ? 'LIVE' : 'OFFLINE',
          style: TextStyle(
            fontSize: 8,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: _connected ? _green : _muted,
          ),
        ),
      ],
    ),
  );

  Widget _deviceSelector() {
    if (widget.devices.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: .06)),
        ),
        child: Row(
          children: [
            const Icon(Icons.computer_rounded, color: _gold, size: 18),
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
                        '${d['deviceName']}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) {
                      widget.onDeviceChanged(v);
                      _reconnect();
                    }
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _connectionBar() {
    if (_connected) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _red.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _red.withValues(alpha: .18)),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, color: _red, size: 16),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Not connected. Reconnecting...',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ),
          TextButton(
            onPressed: _reconnect,
            child: const Text(
              'RETRY',
              style: TextStyle(color: _gold, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.chat_bubble_outline_rounded, color: _gold, size: 46),
          const SizedBox(height: 16),
          const Text(
            'No messages yet',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Send the first message to this PC. The agent will display it in its console.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted, fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 18),
          _connected
              ? const SizedBox.shrink()
              : TextButton(
                  onPressed: _reconnect,
                  child: const Text(
                    'CONNECT NOW',
                    style: TextStyle(color: _gold),
                  ),
                ),
        ],
      ),
    ),
  );

  Widget _messageBubble(Map<String, dynamic> message) {
    final from = '${message['from'] ?? 'unknown'}';
    final isMobile = from == 'mobile';
    final text = '${message['text'] ?? ''}';
    final timestamp = DateTime.tryParse('${message['timestamp'] ?? ''}');
    final time = timestamp != null
        ? '${timestamp.toLocal().hour.toString().padLeft(2, '0')}:${timestamp.toLocal().minute.toString().padLeft(2, '0')}'
        : '—';

    return Align(
      alignment: isMobile ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        decoration: BoxDecoration(
          color: isMobile ? _gold.withValues(alpha: .16) : _panel,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(14),
            topRight: const Radius.circular(14),
            bottomLeft: Radius.circular(isMobile ? 14 : 3),
            bottomRight: Radius.circular(isMobile ? 3 : 14),
          ),
          border: Border.all(
            color: isMobile
                ? _gold.withValues(alpha: .25)
                : Colors.white.withValues(alpha: .05),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isMobile
                      ? Icons.phone_android_rounded
                      : Icons.computer_rounded,
                  size: 11,
                  color: isMobile ? _gold : _blue,
                ),
                const SizedBox(width: 5),
                Text(
                  isMobile ? 'YOU' : 'PC',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: isMobile ? _gold : _blue,
                  ),
                ),
                const SizedBox(width: 8),
                Text(time, style: const TextStyle(fontSize: 9, color: _muted)),
              ],
            ),
            const SizedBox(height: 5),
            Text(text, style: const TextStyle(fontSize: 13, height: 1.3)),
          ],
        ),
      ),
    );
  }

  Widget _inputBar() {
    final enabled = _connected && !_sending && _selectedDevice != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: _panel,
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: .05)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _inputController,
              enabled: enabled,
              maxLength: 1000,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: enabled
                    ? 'Type a message...'
                    : 'Connect to start chatting',
                counterText: '',
                filled: true,
                fillColor: _panelLight,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: enabled ? _gold : _panelLight,
            borderRadius: BorderRadius.circular(24),
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: enabled ? _send : null,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(
                  _sending ? Icons.hourglass_top_rounded : Icons.send_rounded,
                  color: enabled ? Colors.black : _muted,
                  size: 20,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
