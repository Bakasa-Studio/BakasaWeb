// The LIVE card-game store and its checkout must behave exactly as before the
// legal release candidate. This pins what the candidate may not change and
// exercises checkout with the order endpoint mocked: no request leaves the
// test, and no order email can be sent.
import 'dart:convert';
import 'dart:io';

import 'package:bakasa_web/config.dart';
import 'package:bakasa_web/main.dart';
import 'package:bakasa_web/services/locale_controller.dart';
import 'package:bakasa_web/services/order_submission_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// firebase.json of LIVE main (e97fc7b): everything outside the legal rules.
const String kLiveConfig = r'''{"headers":[{"source":"/index.html","headers":[{"key":"Cache-Control","value":"no-cache, no-store, must-revalidate"}]},{"source":"/flutter_bootstrap.js","headers":[{"key":"Cache-Control","value":"no-cache, no-store, must-revalidate"}]},{"source":"/main.dart.js","headers":[{"key":"Cache-Control","value":"no-cache, no-store, must-revalidate"}]},{"source":"/version.json","headers":[{"key":"Cache-Control","value":"no-cache, no-store, must-revalidate"}]},{"source":"/flutter_service_worker.js","headers":[{"key":"Cache-Control","value":"no-cache, no-store, must-revalidate"}]},{"source":"/favicon.png","headers":[{"key":"Cache-Control","value":"public, max-age=0, must-revalidate"}]},{"source":"/favicon.ico","headers":[{"key":"Cache-Control","value":"public, max-age=0, must-revalidate"}]},{"source":"/manifest.json","headers":[{"key":"Cache-Control","value":"no-cache, no-store, must-revalidate"}]},{"source":"/icons/**","headers":[{"key":"Cache-Control","value":"public, max-age=0, must-revalidate"}]},{"source":"**/*.@(js|mjs|wasm|json)","headers":[{"key":"Cache-Control","value":"max-age=0,s-maxage=604800"}]},{"source":"**/*.@(png|jpg|jpeg|gif|webp|svg|css|eot|otf|ttf|ttc|woff|woff2|ico)","headers":[{"key":"Cache-Control","value":"public, max-age=3600,s-maxage=604800"}]}],"public":"build/web","ignore":["firebase.json","**/.*","**/node_modules/**"],"firestore":{"rules":"firestore.rules","indexes":"firestore.indexes.json"},"functions":[{"source":"functions","codebase":"default","ignore":["node_modules",".git","firebase-debug.log","firebase-debug.*.log","*.local"]}],"flutter":{"platforms":{"dart":{"lib/firebase_options.dart":{"projectId":"bakasa-e50a3","configurations":{"web":"1:56859219481:web:c73a6a6177efbb73463c88"}}}}}}''';

Map<String, dynamic> _config() =>
    jsonDecode(File('firebase.json').readAsStringSync()) as Map<String, dynamic>;

/// A mocked order endpoint. It answers with a failure on purpose: the
/// service sends its order email only after a 2xx success, so nothing can be
/// mailed from a test.
class _OrderEndpoint {
  final List<http.Request> requests = <http.Request>[];

  MockClient client({int status = 500, Map<String, Object?>? body}) =>
      MockClient((http.Request request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(body ?? <String, Object?>{'success': false, 'message': 'mocked'}),
          status,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Hosting config outside the legal rules is unchanged', () {
    final Map<String, dynamic> live = jsonDecode(kLiveConfig) as Map<String, dynamic>;

    test('Firestore, Cloud Functions and FlutterFire config are untouched', () {
      final Map<String, dynamic> now = _config();
      expect(now['firestore'], live['firestore']);
      expect(now['functions'], live['functions']);
      expect(now['flutter'], live['flutter']);
      expect(now.keys.toSet(), <String>{'firestore', 'hosting', 'functions', 'flutter'});
    });

    test('public dir, ignore list and every LIVE header rule are kept, in order', () {
      final Map<String, dynamic> hosting = _config()['hosting'] as Map<String, dynamic>;
      expect(hosting['public'], live['public']);
      expect(hosting['ignore'], live['ignore']);
      final List<dynamic> headers = hosting['headers'] as List<dynamic>;
      final List<dynamic> liveHeaders = live['headers'] as List<dynamic>;
      expect(headers.sublist(0, liveHeaders.length), liveHeaders);
      for (final dynamic extra in headers.sublist(liveHeaders.length)) {
        expect((extra as Map<String, dynamic>)['regex'] as String, contains('bakasa/(privacy|terms|delete-account)'),
            reason: 'only legal header rules are added');
      }
      expect(hosting.containsKey('redirects'), isFalse);
      expect(hosting.containsKey('cleanUrls'), isFalse);
      expect(hosting.containsKey('trailingSlash'), isFalse);
    });

    test('the store entry point is still served without caching', () {
      final List<dynamic> headers = (_config()['hosting'] as Map<String, dynamic>)['headers'] as List<dynamic>;
      final Map<String, dynamic> index = headers.cast<Map<String, dynamic>>()
          .firstWhere((Map<String, dynamic> h) => h['source'] == '/index.html');
      expect(jsonEncode(index['headers']), contains('no-cache, no-store, must-revalidate'));
    });
  });

  group('Storefront', () {
    testWidgets('the product page offers the order button (English)', (WidgetTester tester) async {
      final LocaleController controller = LocaleController.synchronous();
      await controller.setLocale(LocaleController.englishLocale);
      await tester.pumpWidget(BakasaApp(localeController: controller));
      await tester.pump();
      expect(find.textContaining('ORDER NOW'), findsOneWidget);
    });

    testWidgets('an empty order is stopped by validation; nothing is sent', (WidgetTester tester) async {
      final _OrderEndpoint endpoint = _OrderEndpoint();
      await http.runWithClient(() async {
        final LocaleController controller = LocaleController.synchronous();
        await controller.setLocale(LocaleController.englishLocale);
        tester.view.physicalSize = const Size(1200, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(BakasaApp(localeController: controller));
        await tester.pump();
        await tester.tap(find.textContaining('ORDER NOW'));
        await tester.pumpAndSettle();
        final Finder submit = find.text('SUBMIT ORDER');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pump();
        expect(find.text('Please enter your name'), findsOneWidget);
        expect(find.text('Please enter your phone number'), findsOneWidget);
      }, endpoint.client);
      expect(endpoint.requests, isEmpty);
    });
  });

  group('Checkout submission (mocked endpoint)', () {
    Future<OrderSubmissionResult> submitTo(_OrderEndpoint endpoint, {int status = 500, Map<String, Object?>? body}) {
      final String url = BakasaConfig.orderSubmitUrlResolved;
      // Without an endpoint the service would mail the order itself: never
      // run that path from a test.
      expect(url, startsWith('https://'));
      return http.runWithClient(
        () => OrderSubmissionService.submit(
          name: 'Test Buyer',
          phone: '01000000000',
          governorate: 'Cairo',
          city: 'Nasr City',
          street: 'Test street',
          buildingNumber: '1',
          floorNumber: '2',
          apartmentNumber: '3',
          notesOrLandmark: 'TEST ORDER - DO NOT SHIP',
          promoCode: ' SAVE10 ',
          listPriceEgp: 500,
          itemPriceAfterDiscountEgp: 450,
          deliveryCostEgp: 60,
          totalPriceEgp: 510,
          discountPercentApplied: 10,
        ),
        () => endpoint.client(status: status, body: body),
      );
    }

    test('posts the same order payload to the order endpoint', () async {
      final _OrderEndpoint endpoint = _OrderEndpoint();
      final OrderSubmissionResult result = await submitTo(endpoint);

      expect(result.success, isFalse, reason: 'the mock refuses every order');
      final http.Request request = endpoint.requests.single;
      expect(request.method, 'POST');
      expect(request.url.toString(), BakasaConfig.orderSubmitUrlResolved);
      expect(request.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(request.body), <String, Object?>{
        'name': 'Test Buyer',
        'phone': '01000000000',
        'governorate': 'Cairo',
        'city': 'Nasr City',
        'street': 'Test street',
        'buildingNumber': '1',
        'floorNumber': '2',
        'apartmentNumber': '3',
        'notesOrLandmark': 'TEST ORDER - DO NOT SHIP',
        'originalPriceEgp': 500,
        'itemPriceAfterDiscountEgp': 450,
        'deliveryCostEgp': 60,
        'finalPriceEgp': 510,
        'discountPercent': 10,
        'promoCode': 'SAVE10',
      });
    });

    test('a refused order (success: false) reports the server message', () async {
      final _OrderEndpoint endpoint = _OrderEndpoint();
      final OrderSubmissionResult result = await submitTo(endpoint,
          status: 200, body: <String, Object?>{'success': false, 'message': 'Out of stock'});
      expect(result.success, isFalse);
      expect(result.message, 'Out of stock');
      expect(endpoint.requests, hasLength(1));
    });
  });
}
