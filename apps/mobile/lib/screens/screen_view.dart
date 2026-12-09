import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/api_service.dart';

class ScreenView extends StatefulWidget {
  final ApiService api;
  final String deviceId;
  final String deviceName;

  const ScreenView({
    super.key,
    required this.api,
    required this.deviceId,
    required this.deviceName,
  });

  @override
  State<ScreenView> createState() => _ScreenViewState();
}

class _ScreenViewState extends State<ScreenView> {
  Uint8List? _imageBytes;
  bool _loading = true;
  String? _error;
  Timer? _poller;

  @override
  void initState() {
    super.initState();
    _fetchScreen();
    _poller = Timer.periodic(const Duration(seconds: 3), (_) => _fetchScreen());
  }

  @override
  void dispose() {
    _poller?.cancel();
    super.dispose();
  }

  Future<void> _fetchScreen() async {
    try {
      final data = await widget.api.getScreenshot(widget.deviceId);
      if (data['success'] == true && data['image'] != null) {
        if (!mounted) return;
        setState(() {
          _imageBytes = base64Decode(data['image']);
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.deviceName),
        backgroundColor: const Color(0xFF12151B),
        iconTheme: const IconThemeData(color: Color(0xFFE5B84B)),
        actions: [
          IconButton(
            onPressed: _fetchScreen,
            icon: const Icon(Icons.refresh, color: Color(0xFFE5B84B)),
          ),
        ],
      ),
      body: Center(
        child: _loading
            ? const CircularProgressIndicator(color: Color(0xFFE5B84B))
            : _error != null
            ? Text(_error!, style: const TextStyle(color: Colors.red))
            : _imageBytes != null
            ? InteractiveViewer(
                child: Image.memory(_imageBytes!, fit: BoxFit.contain),
              )
            : const Text(
                "No image received",
                style: TextStyle(color: Colors.white),
              ),
      ),
    );
  }
}
