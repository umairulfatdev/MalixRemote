import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final int statusCode;
  final String message;
  ApiException(this.statusCode, this.message);
  @override
  String toString() => 'ApiException($statusCode): $message';
}

class ApiService {
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);

  String _baseUrl = '';
  String _adminToken = '';

  void configure({required String baseUrl, required String adminToken}) {
    _baseUrl = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    _adminToken = adminToken.trim();
  }

  bool get isConfigured => _baseUrl.isNotEmpty && _adminToken.isNotEmpty;

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (!isConfigured) {
      throw ApiException(0, 'API not configured');
    }
    final uri = Uri.parse('$_baseUrl$path');
    final request = await _http.openUrl(method, uri).timeout(timeout);
    request.headers.set('x-admin-token', _adminToken);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close().timeout(timeout);
    final text = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, text);
    }
    if (text.isEmpty) return {};
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw ApiException(0, 'Unexpected server response');
    }
    return decoded;
  }

  // ===== MONITORING =====
  Future<Map<String, dynamic>> getMonitoring() =>
      _request('GET', '/api/monitoring');

  Future<Map<String, dynamic>> getHistory(
    String deviceId, {
    int limit = 60,
  }) => _request(
    'GET',
    '/api/devices/${Uri.encodeComponent(deviceId)}/monitoring/history?limit=$limit',
  );

  // ===== DEVICES =====
  Future<Map<String, dynamic>> getDevices() => _request('GET', '/api/devices');

  Future<Map<String, dynamic>> renameDevice(String deviceId, String name) =>
      _request(
        'PATCH',
        '/api/devices/${Uri.encodeComponent(deviceId)}',
        body: {'deviceName': name},
      );

  Future<Map<String, dynamic>> revokeDevice(String deviceId) =>
      _request('POST', '/api/devices/${Uri.encodeComponent(deviceId)}/revoke');

  // ===== COMMANDS =====
  Future<Map<String, dynamic>> sendCommand(
    String deviceId,
    String type, {
    Map<String, dynamic>? payload,
  }) => _request(
    'POST',
    '/api/devices/${Uri.encodeComponent(deviceId)}/commands',
    body: {'type': type, 'payload': payload},
  );

  Future<Map<String, dynamic>> getCommandHistory(String deviceId) => _request(
    'GET',
    '/api/devices/${Uri.encodeComponent(deviceId)}/commands/history',
  );

  // ===== FILE TRANSFER =====
  Future<Map<String, dynamic>> uploadFile(
    String deviceId,
    Uint8List fileBytes,
    String fileName,
  ) async {
    if (!isConfigured) throw ApiException(0, 'API not configured');
    final uri = Uri.parse(
      '$_baseUrl/api/devices/${Uri.encodeComponent(deviceId)}/upload',
    );

    final request = http.MultipartRequest('POST', uri);
    request.headers['x-admin-token'] = _adminToken;
    request.files.add(
      http.MultipartFile.fromBytes('file', fileBytes, filename: fileName),
    );

    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    return jsonDecode(response.body);
  }

  // ===== SCREENSHOT =====
  Future<Map<String, dynamic>> getScreenshot(String deviceId) => _request(
    'GET',
    '/api/devices/${Uri.encodeComponent(deviceId)}/screenshot',
  );

  // ===== AUDIT =====
  Future<Map<String, dynamic>> getAudit() =>
      _request('GET', '/api/admin/audit');

  // ===== HEALTH =====
  Future<Map<String, dynamic>> health() async {
    final uri = Uri.parse('$_baseUrl/health');
    final request = await _http.getUrl(uri).timeout(const Duration(seconds: 5));
    final response = await request.close().timeout(const Duration(seconds: 6));
    final text = await utf8.decoder.bind(response).join();
    if (response.statusCode != 200) {
      throw ApiException(response.statusCode, text);
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  void dispose() {
    _http.close(force: true);
  }
}
