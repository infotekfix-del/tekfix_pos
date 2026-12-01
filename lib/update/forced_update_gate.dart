// ============================================================================
// TEKFIX ERP - FORCED UPDATE GATE (staff phones)
// The staff app opens only on the latest version. On start, when the app
// comes back to the foreground, and every 30 minutes it checks for a newer
// release; when one exists, the whole app is replaced by an "update now"
// page that cannot be closed. If the check cannot run (offline), the app
// opens so staff can keep working.
// ============================================================================

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../theme/tek_tokens.dart';
import 'app_update_service.dart';

const _updatesChannel = MethodChannel('com.example.tekfix_pos/updates');

/// Asks Android for notification permission (13+) and makes sure the
/// background "new update" check is scheduled. Safe to call often.
Future<void> enableUpdateNotifications() async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    await _updatesChannel.invokeMethod('enableUpdateNotifications');
  } catch (_) {}
}

class ForcedUpdateGate extends StatefulWidget {
  final Widget child;

  /// Override for tests. Default: AppUpdateService.checkRequiredUpdate on
  /// Android, nothing elsewhere.
  final Future<AppUpdateInfo?> Function()? check;
  final String? currentVersion; // tests
  final Duration firstCheckTimeout;

  const ForcedUpdateGate({
    super.key,
    required this.child,
    this.check,
    this.currentVersion,
    this.firstCheckTimeout = const Duration(seconds: 7),
  });

  @override
  State<ForcedUpdateGate> createState() => _ForcedUpdateGateState();
}

class _ForcedUpdateGateState extends State<ForcedUpdateGate>
    with WidgetsBindingObserver {
  bool _checked = false;
  AppUpdateInfo? _required;
  String _current = '';
  Timer? _timer;
  bool _busy = false;

  bool get _enabled =>
      widget.check != null || (!kIsWeb && Platform.isAndroid);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_enabled) {
      _checked = true;
      return;
    }
    enableUpdateNotifications();
    _run(first: true);
    _timer = Timer.periodic(const Duration(minutes: 30), (_) => _run());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _enabled) _run();
  }

  Future<void> _run({bool first = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      if (_current.isEmpty) {
        _current = widget.currentVersion ??
            await PackageInfo.fromPlatform()
                .then((p) => '${p.version}+${p.buildNumber}')
                .catchError((_) => '');
      }
      final check = widget.check ?? AppUpdateService.instance.checkRequiredUpdate;
      // then<AppUpdateInfo?> so the timeout may complete with null whatever
      // future type the check returns.
      final Future<AppUpdateInfo?> pending =
          check().then<AppUpdateInfo?>((v) => v);
      final info = await (first
          ? pending.timeout(widget.firstCheckTimeout, onTimeout: () => null)
          : pending);
      if (!mounted) return;
      setState(() {
        _checked = true;
        if (info != null) _required = info; // never un-gate until updated
      });
    } catch (e) {
      debugPrint('ForcedUpdateGate: check failed: $e');
      if (mounted) setState(() => _checked = true);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _required;
    if (info != null) {
      return PopScope(
        canPop: false,
        child: Scaffold(
          key: const ValueKey('forced-update-page'),
          backgroundColor: TekColors.bgMain,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        'പുതിയ അപ്ഡേറ്റ് വന്നിട്ടുണ്ട്. അപ്ഡേറ്റ് ചെയ്താൽ മാത്രമേ ആപ്പ് തുറക്കൂ.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: TekColors.warning,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                    AppUpdateDialog(
                      updateInfo: info,
                      currentVersion: _current,
                      forced: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (!_checked) {
      return const Scaffold(
        key: ValueKey('forced-update-checking'),
        backgroundColor: TekColors.bgMain,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 14),
            Text('പുതിയ അപ്ഡേറ്റ് ഉണ്ടോ എന്ന് നോക്കുന്നു...',
                style: TextStyle(color: TekColors.textSecondary)),
          ]),
        ),
      );
    }
    return widget.child;
  }
}
