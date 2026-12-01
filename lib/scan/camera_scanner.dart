// ============================================================================
// TEKFIX ERP - CAMERA BARCODE SCANNER (phones)
// Full-screen camera page that returns the first barcode it reads. Used by
// Sales (adds the item), Price check (shows details) and Service (opens the
// job from its job-card sticker). The PC keeps using the USB scanner.
// ============================================================================

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../pos/pos_models.dart';
import '../repairs/repair_models.dart';

/// Camera scanning exists on phones only.
bool get cameraScanAvailable =>
    !kIsWeb && (Platform.isAndroid || Platform.isIOS);

String _norm(String s) => s.trim().toUpperCase();

/// Item whose barcode, SKU or id equals [code] (case and spaces ignored).
PosItem? findItemByCode(Iterable<PosItem> items, String code) {
  final c = _norm(code);
  if (c.isEmpty) return null;
  for (final it in items) {
    if (_norm(it.barcode) == c || _norm(it.sku) == c || _norm(it.id) == c) {
      return it;
    }
  }
  return null;
}

/// Job whose job number equals [code] (the job-card sticker's barcode).
RepairJob? findJobByCode(Iterable<RepairJob> jobs, String code) {
  final c = _norm(code);
  if (c.isEmpty) return null;
  for (final j in jobs) {
    if (_norm(j.id) == c) return j;
  }
  return null;
}

/// Opens the camera; returns the scanned text, or null when closed.
Future<String?> scanBarcode(BuildContext context,
    {String title = 'ബാർകോഡ് സ്കാൻ ചെയ്യുക'}) {
  return Navigator.of(context).push<String>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => _ScannerPage(title: title),
  ));
}

/// Camera icon button; hidden where there is no camera scanning.
class ScanButton extends StatelessWidget {
  final ValueChanged<String> onScanned;
  final String title;
  final Color? color;
  const ScanButton(
      {super.key,
      required this.onScanned,
      this.title = 'ബാർകോഡ് സ്കാൻ ചെയ്യുക',
      this.color});

  @override
  Widget build(BuildContext context) {
    if (!cameraScanAvailable) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'ക്യാമറ സ്കാൻ (Scan barcode)',
      icon: Icon(Icons.qr_code_scanner_rounded, color: color),
      onPressed: () async {
        final code = await scanBarcode(context, title: title);
        if (code != null && code.trim().isNotEmpty) onScanned(code.trim());
      },
    );
  }
}

class _ScannerPage extends StatefulWidget {
  final String title;
  const _ScannerPage({required this.title});

  @override
  State<_ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<_ScannerPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    returnImage: false,
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final v = b.rawValue?.trim() ?? '';
      if (v.isEmpty) continue;
      _done = true;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(v);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'ലൈറ്റ് (Torch)',
            icon: const Icon(Icons.flashlight_on_rounded),
            onPressed: () => _controller.toggleTorch(),
          ),
          IconButton(
            tooltip: 'ക്യാമറ മാറ്റുക',
            icon: const Icon(Icons.cameraswitch_rounded),
            onPressed: () => _controller.switchCamera(),
          ),
        ],
      ),
      body: Stack(children: [
        MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'ക്യാമറ തുറക്കാനായില്ല. Settings-ൽ TekFix-ന് Camera അനുമതി നൽകുക.\n(${error.errorCode.name})',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ),
        // Aim frame
        Center(
          child: Container(
            width: 260,
            height: 160,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.greenAccent, width: 3),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 40,
          child: Text(
            'ബാർകോഡ് ഫ്രെയിമിനുള്ളിൽ വെക്കുക',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 16),
          ),
        ),
      ]),
    );
  }
}
