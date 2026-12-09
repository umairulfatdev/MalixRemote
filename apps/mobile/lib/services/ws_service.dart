import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as ws_status;

typedef ChatMessageHandler = void Function(Map<String, dynamic> message);
typedef ConnectionStatusHandler = void Function(bool connected);

class WsService {
  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  Timer? _reconnectTimer;

  String _baseUrl = '';
  String _adminToken = '';
  String? _currentDeviceId;

  bool _shouldReconnect = false;
  bool _connected = false;

  ChatMessageHandler? onMessage;
  ConnectionStatusHandler? onConnectionChanged;

  bool get isConnected => _connected;

  void configure({required String baseUrl, required String adminToken}) {
    _baseUrl = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    _adminToken = adminToken.trim();
    final wsBase = _baseUrl
        .replaceFirst('http://', 'ws://')
        .replaceFirst('https://', 'wss://');
    _wsUrl = '$wsBase/ws/chat';
  }

  String _wsUrl = '';

  void connect(String deviceId) {
    _currentDeviceId = deviceId;
    _shouldReconnect = true;
    _open();
  }

  void _open() {
    _cleanupSocket();
    try {
      final channel = WebSocketChannel.connect(Uri.parse(_wsUrl));
      _channel = channel;

      _subscription = channel.stream.listen(
        (data) => _handleIncoming(data),
        onDone: () => _handleDisconnect(),
        onError: (_) => _handleDisconnect(),
        cancelOnError: false,
      );

      _send({'type': 'auth.admin', 'token': _adminToken});

      if (_currentDeviceId != null) {
        _send({
          'type': 'chat.history',
          'deviceId': _currentDeviceId,
          'limit': 50,
        });
      }
    } catch (_) {
      _handleDisconnect();
    }
  }

  void _handleIncoming(dynamic data) {
    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(data.toString());
      if (decoded is! Map<String, dynamic>) return;
      message = decoded;
    } catch (_) {
      return;
    }

    if (message['type'] == 'auth.ok') {
      _setConnected(true);
      if (_currentDeviceId != null) {
        _send({
          'type': 'chat.history',
          'deviceId': _currentDeviceId,
          'limit': 50,
        });
      }
      return;
    }

    if (message['type'] == 'chat.message' ||
        message['type'] == 'chat.history') {
      onMessage?.call(message);
      return;
    }

    if (message['type'] == 'error') {
      onMessage?.call(message);
      return;
    }
  }

  void _handleDisconnect() {
    _setConnected(false);
    _cleanupSocket();
    if (_shouldReconnect) {
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(const Duration(seconds: 3), () {
        if (_shouldReconnect) _open();
      });
    }
  }

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    onConnectionChanged?.call(_connected);
  }

  void sendMessage(String text) {
    if (_currentDeviceId == null) return;
    _send({'type': 'chat.send', 'deviceId': _currentDeviceId, 'text': text});
  }

  void requestHistory() {
    if (_currentDeviceId == null) return;
    _send({'type': 'chat.history', 'deviceId': _currentDeviceId, 'limit': 50});
  }

  void _send(Map<String, dynamic> payload) {
    try {
      _channel?.sink.add(jsonEncode(payload));
    } catch (_) {
      _handleDisconnect();
    }
  }

  void _cleanupSocket() {
    _subscription?.cancel();
    _subscription = null;
    try {
      _channel?.sink.close(ws_status.normalClosure);
    } catch (_) {}
    _channel = null;
  }

  void disconnect() {
    _shouldReconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _cleanupSocket();
    _setConnected(false);
  }

  void dispose() {
    disconnect();
  }
}
