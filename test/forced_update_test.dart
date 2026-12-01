// Staff phones: newest release from GitHub, and the app opens only after
// updating.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tekfix_erp_pos/update/app_update_service.dart';
import 'package:tekfix_erp_pos/update/forced_update_gate.dart';

Map<String, dynamic> release(String tag, {List<Map>? assets}) => {
      'tag_name': tag,
      'draft': false,
      'prerelease': false,
      'body': '## TekFix ERP $tag',
      'assets': assets ??
          [
            {
              'name': 'tekfix_pos-android-$tag.apk',
              'browser_download_url':
                  'https://github.com/infotekfix-del/tekfix_pos/releases/download/$tag/tekfix_pos-android-$tag.apk',
            },
            {
              'name': 'tekfix_pos-windows-$tag.zip',
              'browser_download_url':
                  'https://github.com/infotekfix-del/tekfix_pos/releases/download/$tag/tekfix_pos-windows-$tag.zip',
            },
          ],
    };

AppUpdateInfo info(String v) => AppUpdateService.infoFromGithubRelease(release('v$v'))!;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('GitHub release: APK link, version, always mandatory', () {
    final i = info('1.0.35');
    expect(i.latestVersion, '1.0.35');
    expect(i.apkUrl, endsWith('tekfix_pos-android-v1.0.35.apk'));
    expect(i.windowsUrl, endsWith('.zip'));
    expect(i.isMandatory, isTrue);
    // No APK yet -> nothing to offer.
    expect(
        AppUpdateService.infoFromGithubRelease(release('v1.0.36', assets: [])),
        isNull);
    // A link outside the official repo is never used.
    expect(
        AppUpdateService.infoFromGithubRelease(release('v1.0.36', assets: [
          {'name': 'x.apk', 'browser_download_url': 'https://evil.example/x.apk'}
        ])),
        isNull);
    expect(AppUpdateService.isVersionGreater('1.0.35', '1.0.34'), isTrue);
    expect(AppUpdateService.isVersionGreater('1.0.34', '1.0.34'), isFalse);
  });

  Widget app(Future<AppUpdateInfo?> Function() check) => MaterialApp(
        home: ForcedUpdateGate(
          check: check,
          currentVersion: '1.0.34+34',
          child: const Scaffold(body: Text('STAFF HOME')),
        ),
      );

  testWidgets('up to date: the app opens', (t) async {
    await t.pumpWidget(app(() async => null));
    await t.pump();
    await t.pump();
    expect(find.text('STAFF HOME'), findsOneWidget);
  });

  testWidgets('new version: blocked by the update page, no way past it',
      (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(() async => info('1.0.35')));
    await t.pump();
    await t.pump();
    expect(find.byKey(const ValueKey('forced-update-page')), findsOneWidget);
    expect(find.text('STAFF HOME'), findsNothing);
    expect(find.text('പിന്നീട് (Later)'), findsNothing); // cannot skip
    expect(find.textContaining('v1.0.35'), findsWidgets);
    // Back button does not leave the page.
    final popped = await t.binding.handlePopRoute();
    await t.pump();
    expect(find.byKey(const ValueKey('forced-update-page')), findsOneWidget);
    expect(popped, isTrue); // handled (blocked) by the gate
    expect(t.takeException(), isNull);
  });

  testWidgets('cannot check (offline): the app still opens', (t) async {
    await t.pumpWidget(app(() async => throw Exception('offline')));
    await t.pump();
    await t.pump();
    expect(find.text('STAFF HOME'), findsOneWidget);
  });
}
