import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/firebase_options.dart';

void main() {
  group('TEKFIX ERP — PHASE 15.2.4: SERVER-AUTHORITATIVE UAT ISOLATION & SAFETY GATES', () {
    test('Gate 1: Environment parser resolves staging_uat and synonyms', () {
      expect(
        DefaultFirebaseOptions.parseEnvironment('staging_uat'),
        equals(TekFixEnvironment.stagingUat),
      );
      expect(
        DefaultFirebaseOptions.parseEnvironment('STAGING_UAT'),
        equals(TekFixEnvironment.stagingUat),
      );
      expect(
        DefaultFirebaseOptions.parseEnvironment('staging-uat'),
        equals(TekFixEnvironment.stagingUat),
      );
      expect(
        DefaultFirebaseOptions.parseEnvironment('uat'),
        equals(TekFixEnvironment.stagingUat),
      );
    });

    test('Gate 2: Authoritative region for stagingUat pins to asia-south1 Mumbai', () {
      final region = DefaultFirebaseOptions.resolveFunctionsRegion(TekFixEnvironment.stagingUat);
      expect(region, equals('asia-south1'));
    });

    test('Gate 3: Production Firebase project ID rejection gate fails closed on tekfix-45b38', () {
      expect(
        DefaultFirebaseOptions.isBlockedProductionFirebaseTarget('tekfix-45b38'),
        isTrue,
      );
      expect(
        DefaultFirebaseOptions.isBlockedProductionFirebaseTarget(
          'tekfix-45b38.firebaseio.com',
        ),
        isTrue,
      );
      expect(
        DefaultFirebaseOptions.isBlockedProductionFirebaseTarget(
          'tekfix-staging-uat',
        ),
        isFalse,
      );

      // Always exercise the real gate. `force` cannot turn the gate off.
      expect(
        () => DefaultFirebaseOptions.enforceProductionIsolation(
          projectId: 'tekfix-45b38',
          force: true,
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('tekfix-45b38'),
        )),
      );

      if (DefaultFirebaseOptions.isUatMode) {
        // Live UAT path must reject the literal production id even when
        // productionFirebaseProjectId has been replaced at compile time.
        expect(
          DefaultFirebaseOptions.productionFirebaseProjectId,
          isNot('tekfix-45b38'),
        );
        expect(
          () => DefaultFirebaseOptions.enforceProductionIsolation(
            projectId: 'tekfix-45b38',
          ),
          throwsA(isA<StateError>()),
        );
        expect(
          DefaultFirebaseOptions.android.projectId,
          isNot('tekfix-45b38'),
        );
      } else {
        expect(
          DefaultFirebaseOptions.productionFirebaseProjectId,
          'tekfix-45b38',
        );
        expect(
          () => DefaultFirebaseOptions.enforceProductionIsolation(
            projectId: 'tekfix-45b38',
          ),
          returnsNormally,
        );
      }
    });
  });
}
