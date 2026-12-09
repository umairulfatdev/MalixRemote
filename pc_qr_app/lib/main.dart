import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() => runApp(const PcApp());

class PcApp extends StatelessWidget {
  const PcApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MALIX REMOTE - PC Connect',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF08090C),
        useMaterial3: true,
      ),
      home: const QrPage(),
    );
  }
}

class QrPage extends StatefulWidget {
  const QrPage({super.key});

  @override
  State<QrPage> createState() => _QrPageState();
}

class _QrPageState extends State<QrPage> {
  String? _qrImage;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchQr();
  }

  Future<void> _fetchQr() async {
    setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse('http://localhost:8787/api/qr-token'),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        setState(() {
          _qrImage = data['qrImage'];
          _loading = false;
          _error = null;
        });
      } else {
        setState(() {
          _error = "Server returned error: ${res.statusCode}";
          _loading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = "Server is not running. Please start MALIX Server first.";
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: _loading
            ? const CircularProgressIndicator(color: Color(0xFFE5B84B))
            : _error != null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 50),
                  const SizedBox(height: 20),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: _fetchQr,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFE5B84B),
                      foregroundColor: Colors.black,
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              )
            : _qrImage != null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'SCAN THIS QR CODE',
                    style: TextStyle(
                      fontSize: 24,
                      color: Color(0xFFE5B84B),
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Open MALIX REMOTE app on your phone and scan',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 30),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Image.memory(
                      base64Decode(_qrImage!.split(',').last),
                      width: 300,
                      height: 300,
                    ),
                  ),
                  const SizedBox(height: 30),
                  ElevatedButton.icon(
                    onPressed: _fetchQr,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh QR Code'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFE5B84B),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 30,
                        vertical: 15,
                      ),
                    ),
                  ),
                ],
              )
            : const Text(
                'No QR Code available',
                style: TextStyle(color: Colors.white),
              ),
      ),
    );
  }
}