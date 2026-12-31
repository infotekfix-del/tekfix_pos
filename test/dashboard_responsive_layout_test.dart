import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'package:tekfix_erp_pos/ui/dashboard/dashboard_tokens.dart';
import 'package:tekfix_erp_pos/ui/dashboard/hero_banner.dart';
import 'package:tekfix_erp_pos/ui/dashboard/quick_actions.dart';
import 'package:tekfix_erp_pos/ui/dashboard/recent_activity.dart';
import 'package:tekfix_erp_pos/ui/dashboard/sales_chart.dart';
import 'package:tekfix_erp_pos/ui/dashboard/service_summary.dart';
import 'package:tekfix_erp_pos/ui/dashboard/stat_card.dart';
import 'package:tekfix_erp_pos/ui/dashboard/top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = Directory.systemTemp.createTempSync('dashboard_test_hive_');
    Hive.init(tempDir.path);
    for (final box in allBoxes) {
      if (!Hive.isBoxOpen(box)) {
        await Hive.openBox(box);
      }
    }
  });

  tearDownAll(() async {
    await Hive.close();
  });

  Widget createTestHost(Widget child, Size size) {
    return MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: child,
          ),
        ),
      ),
    );
  }

  group('Mobile Dashboard Responsiveness Tests (360x800 & 390x844)', () {
    const resolutions = [
      Size(360, 800), // Standard Android Mobile
      Size(390, 844), // Standard Modern Mobile DPI
    ];

    for (final resolution in resolutions) {
      testWidgets(
          'TekSalesOverviewChart renders without overflow on ${resolution.width}x${resolution.height}',
          (tester) async {
        tester.view.physicalSize = Size(resolution.width, resolution.height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          createTestHost(
            const SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: TekSalesOverviewChart(),
            ),
            resolution,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('വിൽപ്പന'), findsOneWidget);
        expect(find.text('This Week'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'Stat Cards Grid renders without overflow on ${resolution.width}x${resolution.height}',
          (tester) async {
        tester.view.physicalSize = Size(resolution.width, resolution.height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          createTestHost(
            const SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: TekStatStrip([
                TekStat('കയ്യിലുള്ള പണം', '₹45,280', 'ബാങ്കിൽ ₹1,24,500'),
                TekStat('ഇന്നത്തെ വിൽപ്പന', '₹1,12,24,500', '12 ബിൽ, ഇന്നലെ ₹98,400'),
                TekStat('കിട്ടാനുള്ളത്', '₹18,400', ''),
                TekStat('റിമൈൻഡറുകൾ', '3', ''),
              ]),
            ),
            resolution,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('കയ്യിലുള്ള പണം'), findsOneWidget);
        expect(find.text('ബാങ്കിൽ ₹1,24,500'), findsOneWidget);
        expect(find.text('കിട്ടാനുള്ളത്'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'TekQuickActionsGrid renders without overflow on ${resolution.width}x${resolution.height}',
          (tester) async {
        tester.view.physicalSize = Size(resolution.width, resolution.height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          createTestHost(
            SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: TekQuickActionsGrid(
                onAddItem: () {},
                onServiceRequest: () {},
                onAddCustomer: () {},
                onViewReports: () {},
                onOpenSettings: () {},
              ),
            ),
            resolution,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('സർവീസ് എടുക്കുക'), findsOneWidget);
        expect(find.text('ഐറ്റം ചേർക്കുക'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'TekHeroBanner renders without overflow on ${resolution.width}x${resolution.height}',
          (tester) async {
        tester.view.physicalSize = Size(resolution.width, resolution.height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          createTestHost(
            const SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: TekHeroBanner(summary: '2 റിപ്പയർ നടക്കുന്നു, 3 റിമൈൻഡർ'),
            ),
            resolution,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('2 റിപ്പയർ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'TekTopBar renders without overflow on ${resolution.width}x${resolution.height}',
          (tester) async {
        tester.view.physicalSize = Size(resolution.width, resolution.height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          createTestHost(
            TekTopBar(
              userName: 'Nabeel',
              shopName: 'TekFix Digital',
              showMenuButton: true,
              unreadNotificationsCount: 3,
            ),
            resolution,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('തിരയുക: ഐറ്റം, കസ്റ്റമർ, ബിൽ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Malayalam Typography Tests', () {
    test('TekTypography.malayalam returns style with line-height >= 1.3', () {
      final style = TekTypography.malayalam(fontSize: 12);
      expect(style.height, greaterThanOrEqualTo(1.3));
    });

    test('DashboardTypography.malayalam returns style with line-height >= 1.3',
        () {
      final style = DashboardTypography.malayalam(fontSize: 11);
      expect(style.height, greaterThanOrEqualTo(1.3));
    });
  });
}
