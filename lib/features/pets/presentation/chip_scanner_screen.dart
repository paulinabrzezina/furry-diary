import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';

class ChipScannerScreen extends StatefulWidget {
  const ChipScannerScreen({super.key});

  @override
  State<ChipScannerScreen> createState() => _ChipScannerScreenState();
}

class _ChipScannerScreenState extends State<ChipScannerScreen> {
  MobileScannerController? _controller;
  bool _scanned = false;
  // null = sprawdzamy, true = przyznane, false = odmowa
  bool? _permissionGranted;

  @override
  void initState() {
    super.initState();
    _requestPermission();
  }

  Future<void> _requestPermission() async {
    final status = await Permission.camera.request();
    if (!mounted) return;
    if (status.isGranted) {
      setState(() {
        _permissionGranted = true;
        _controller = MobileScannerController();
      });
    } else {
      setState(() => _permissionGranted = false);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_scanned) return;
    final barcode = capture.barcodes.firstOrNull;
    if (barcode?.rawValue == null) return;
    _scanned = true;
    context.pop(barcode!.rawValue!);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isPl = l10n.localeName == 'pl';

    return Scaffold(
      appBar: GradientAppBar(title: Text(l10n.chipScannerTitle)),
      body: switch (_permissionGranted) {
        null => const Center(child: CircularProgressIndicator()),
        false => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.camera_alt_outlined,
                      size: 64, color: Colors.grey),
                  const SizedBox(height: 16),
                  Text(
                    isPl
                        ? 'Brak dostępu do kamery.\nZezwól na dostęp do kamery w ustawieniach systemowych.'
                        : 'Camera permission denied.\nAllow camera access in system settings.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  GradientButton(
                    onPressed: openAppSettings,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.settings_outlined),
                        const SizedBox(width: 8),
                        Text(isPl ? 'Otwórz ustawienia' : 'Open settings'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        true => Stack(
            children: [
              MobileScanner(
                controller: _controller!,
                onDetect: _onDetect,
              ),
              Center(
                child: Container(
                  width: 250,
                  height: 250,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 3,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              Positioned(
                bottom: 48,
                left: 24,
                right: 24,
                child: Text(
                  l10n.chipScannerHint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
            ],
          ),
      },
    );
  }
}
