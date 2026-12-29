// Checks for the static Bakasa legal pages in web/pages/ and their explicit
// Firebase Hosting routes. They are plain HTML (no Flutter, no JavaScript), so
// these tests read the files and firebase.json directly.
//
// Release gate: `LEGAL_RELEASE=1 flutter test test/legal_pages_test.dart`
// fails until every preview marker, the preview bar and `noindex` are gone.
// Run it before any LIVE deploy. A marker wraps the proposed final wording: once
// its item in kOpenItems is true, remove the marker and keep the text.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Public route → (source file under the project root, language).
const Map<String, (String, String)> kPages = <String, (String, String)>{
  '/bakasa/privacy': ('web/pages/bakasa/privacy.html', 'ar'),
  '/bakasa/privacy/en': ('web/pages/bakasa/privacy-en.html', 'en'),
  '/bakasa/terms': ('web/pages/bakasa/terms.html', 'ar'),
  '/bakasa/terms/en': ('web/pages/bakasa/terms-en.html', 'en'),
  '/bakasa/delete-account': ('web/pages/bakasa/delete-account.html', 'ar'),
  '/bakasa/delete-account/en': (
    'web/pages/bakasa/delete-account-en.html',
    'en',
  ),
};

/// Arabic route (the reference language) → its English counterpart.
const Map<String, String> kTranslations = <String, String>{
  '/bakasa/privacy': '/bakasa/privacy/en',
  '/bakasa/terms': '/bakasa/terms/en',
  '/bakasa/delete-account': '/bakasa/delete-account/en',
};

const List<String> kPrivacySections = <String>[
  'who-we-are', 'summary', 'accounts', 'coins-streaks', 'collect', 'services',
  'use', 'online', 'permissions', 'sharing-retention', 'deletion', 'rights',
  'children', 'changes', 'contact',
];

const List<String> kTermsSections = <String>[
  'acceptance', 'eligibility', 'license', 'rules', 'content', 'safety',
  'coins-ads', 'service', 'deletion', 'liability', 'changes', 'contact',
];

const List<String> kDeletionSections = <String>[
  'how-to', 'request', 'what-we-delete', 'what-we-keep', 'local-data',
  'sign-in-again', 'other-options', 'questions',
];

/// The LIVE site is the card-game store: one Flutter page for every path.
/// The legal pages may link to its root only.
const Set<String> kFlutterRoutes = <String>{'/'};

const Set<String> kAllowedExternalLinks = <String>{
  'https://policies.google.com/technologies/partner-sites',
  'https://posthog.com/privacy',
};

const String kContactEmail = 'bakasagame@gmail.com';

/// What must be true before each marker (`data-decision`) may be removed.
const Map<String, String> kOpenItems = <String, String>{
  'D4': 'effective date: the day the pages are published',
  'D13': 'Sign in with Apple revocation is verified with a real account',
};

/// Paths that must keep reaching the Flutter store (index.html).
const List<String> kStorePaths = <String>[
  '/', '/index.html', '/bakasa', '/bakasa/', '/bakasa/privacyx',
  '/bakasa/privacy/en/extra', '/bakasa/delete-account/ar', '/bakasa/termsx',
  '/bakasa/terms/ar', '/terms', '/legal',
  '/legal/en', '/products', '/card-game', '/order', '/ashok/privacy',
  '/anything/else',
];

Map<String, dynamic> _hosting() {
  final Object? json = jsonDecode(File('firebase.json').readAsStringSync());
  return (json! as Map<String, dynamic>)['hosting'] as Map<String, dynamic>;
}

/// The first rewrite that Firebase Hosting would apply to [path] when no
/// static file has that exact path.
Map<String, dynamic>? _rewriteFor(String path) {
  for (final dynamic raw in _hosting()['rewrites'] as List<dynamic>) {
    final Map<String, dynamic> rule = raw as Map<String, dynamic>;
    final String? regex = rule['regex'] as String?;
    final String? source = rule['source'] as String?;
    if (regex != null && RegExp(regex).hasMatch(path)) return rule;
    if (source == '**' || source == path) return rule;
  }
  return null;
}

/// Response headers from regex rules that match [path].
Map<String, String> _regexHeadersFor(String path) {
  final Map<String, String> out = <String, String>{};
  for (final dynamic raw in _hosting()['headers'] as List<dynamic>) {
    final Map<String, dynamic> rule = raw as Map<String, dynamic>;
    final String? regex = rule['regex'] as String?;
    if (regex == null || !RegExp(regex).hasMatch(path)) continue;
    for (final dynamic h in rule['headers'] as List<dynamic>) {
      final Map<String, dynamic> header = h as Map<String, dynamic>;
      out[header['key'] as String] = header['value'] as String;
    }
  }
  return out;
}

String _read(String path) => File(path).readAsStringSync();

Iterable<String> _attr(String html, String pattern) =>
    RegExp(pattern).allMatches(html).map((Match m) => m.group(1)!);

List<String> _h2Ids(String html) =>
    _attr(html, r'<h2[^>]*\sid="([^"]+)"').where((String id) => id != 'toc-title').toList();

List<String> _decisionIds(String html) =>
    _attr(html, r'data-decision="([^"]+)"').toList()..sort();

Iterable<String> _hrefs(String html) => _attr(html, r'href="([^"]*)"');

String _text(String html) => html
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ');

bool _isPreview(String html) =>
    html.contains('data-decision=') ||
    html.contains('class="pending"') ||
    html.contains('data-draft-banner') ||
    html.contains('noindex');

void main() {
  final bool releaseGate = Platform.environment['LEGAL_RELEASE'] == '1';

  group('Firebase Hosting routes', () {
    for (final MapEntry<String, (String, String)> page in kPages.entries) {
      final String route = page.key;
      final String destination = '/${page.value.$1.substring('web/'.length)}';
      test('$route and $route/ rewrite to $destination', () {
        expect(_rewriteFor(route)?['destination'], destination);
        expect(_rewriteFor('$route/')?['destination'], destination);
        expect(File(page.value.$1).existsSync(), isTrue);
      });
    }

    test('the store keeps its catch-all, as the last rewrite', () {
      final List<dynamic> rewrites = _hosting()['rewrites'] as List<dynamic>;
      expect(rewrites.last, <String, String>{
        'source': '**',
        'destination': '/index.html',
      });
      expect(rewrites, hasLength(kPages.length + 1),
          reason: 'only the six legal rewrites are added');
    });

    for (final String path in kStorePaths) {
      test('$path still reaches the Flutter store', () {
        expect(_rewriteFor(path)?['destination'], '/index.html');
      });
    }

    test('legal pages and their assets get security headers', () {
      for (final String path in <String>[
        ...kPages.keys,
        ...kPages.keys.map((String r) => '$r/'),
        '/pages/assets/legal.css',
        '/pages/bakasa/privacy.html',
      ]) {
        final Map<String, String> h = _regexHeadersFor(path);
        expect(h['X-Content-Type-Options'], 'nosniff', reason: path);
        expect(h['Referrer-Policy'], 'no-referrer', reason: path);
        expect(h['Content-Security-Policy'], contains("frame-ancestors 'none'"),
            reason: path);
        expect(h['Content-Security-Policy'], contains("default-src 'none'"),
            reason: path);
      }
      for (final String route in kPages.keys) {
        expect(_regexHeadersFor(route)['Cache-Control'], 'public, max-age=300');
      }
    });

    test('the strict legal CSP never reaches a store route', () {
      for (final String path in <String>[
        ...kStorePaths,
        '/main.dart.js',
        '/flutter_bootstrap.js',
        '/assets/fonts/x.ttf',
      ]) {
        expect(_regexHeadersFor(path), isEmpty, reason: path);
      }
    });

    test('shared assets referenced by the pages exist', () {
      for (final String asset in <String>[
        'web/pages/assets/legal.css',
        'web/pages/assets/cairo.woff',
        'web/pages/assets/bakasa-icon.png',
      ]) {
        expect(File(asset).existsSync(), isTrue, reason: asset);
      }
      expect(_read('web/pages/assets/legal.css'), contains('cairo.woff'));
    });
  });

  group('Legal pages', () {
    for (final MapEntry<String, (String, String)> page in kPages.entries) {
      final String route = page.key;
      final String file = page.value.$1;
      final String lang = page.value.$2;
      final bool isPrivacy = route.contains('privacy');

      group(route, () {
        late String html;
        setUp(() => html = _read(file));

        test('declares language, direction and a mobile viewport', () {
          expect(html, contains('<html lang="$lang" dir="${lang == 'ar' ? 'rtl' : 'ltr'}">'));
          expect(html, contains('<meta charset="utf-8">'));
          expect(html, contains('name="viewport" content="width=device-width, initial-scale=1"'));
        });

        test('runs no scripts and loads nothing from other sites', () {
          expect(html, isNot(contains('<script')));
          expect(RegExp(r'src="(https?:)?//').hasMatch(html), isFalse);
          final Iterable<String> external = _attr(html, r'href="((?:https?:)?//[^"]*)"');
          expect(external.toSet().difference(kAllowedExternalLinks), isEmpty);
        });

        test('links only to known routes, files, the contact and allowed sites', () {
          for (final String href in _hrefs(html)) {
            if (href.startsWith('#')) continue;
            if (href.startsWith('mailto:')) {
              expect(href, startsWith('mailto:$kContactEmail'), reason: href);
              continue;
            }
            if (href.startsWith('http')) {
              expect(kAllowedExternalLinks, contains(href), reason: href);
              continue;
            }
            final String path = href.split('#').first;
            final bool known = kFlutterRoutes.contains(path) ||
                kPages.containsKey(path) ||
                path == '/favicon.png' ||
                (path.startsWith('/pages/') && File('web$path').existsSync());
            expect(known, isTrue, reason: href);
          }
        });

        test('links to the other language and the companion page', () {
          final String other = kTranslations[route] ??
              kTranslations.entries.firstWhere((MapEntry<String, String> e) => e.value == route).key;
          expect(_hrefs(html), contains(other));
          expect(html, contains('rel="canonical" href="$route"'));
        });

        test('the tabs and the footer lead to all three policies', () {
          final Iterable<String> policies = kPages.entries
              .where((MapEntry<String, (String, String)> e) => e.value.$2 == lang)
              .map((MapEntry<String, (String, String)> e) => e.key);
          expect(policies, hasLength(3));
          for (final String area in <String>['<nav class="doc-tabs"', '<footer']) {
            final String nav = html.substring(html.indexOf(area)).split('</nav>').first;
            expect(_hrefs(nav), containsAll(policies), reason: area);
          }
          expect(html, contains('<a href="$route" aria-current="page">'));
          expect('aria-current="page"'.allMatches(html), hasLength(1));
        });

        test('every link into a page section reaches it', () {
          for (final String href in _hrefs(html).where((String h) => h.contains('#'))) {
            final List<String> parts = href.split('#');
            final String target = parts.first.isEmpty ? html : _read(kPages[parts.first]!.$1);
            expect(target, contains('id="${parts.last}"'), reason: href);
          }
        });

        test('has the required sections', () {
          expect(
              _h2Ids(html),
              isPrivacy
                  ? kPrivacySections
                  : route.contains('terms')
                      ? kTermsSections
                      : kDeletionSections);
        });

        test('names the publisher, Egypt and the contact email; no address',
            () {
          final String text = _text(html);
          expect(text, contains(kContactEmail));
          expect(_hrefs(html).where((String h) => h.startsWith('mailto:')), isNotEmpty);
          expect(text, contains('Bakasa Studio'));
          if (!route.contains('delete-account')) {
            expect(text, contains(lang == 'ar' ? 'مصر' : 'Egypt'));
          }
        });

        test('stays a non-indexed preview while any decision is open', () {
          if (_decisionIds(html).isNotEmpty || html.contains('class="pending"')) {
            expect(html, contains('<meta name="robots" content="noindex, nofollow">'));
            expect(html, contains('data-draft-banner'));
          }
        });

        test('every marker is a known open item', () {
          expect(kOpenItems.keys, containsAll(_decisionIds(html).toSet()));
        });

        test('release gate: no markers, no preview bar, no noindex',
            () {
          expect(_isPreview(html), isFalse,
              reason: 'open decisions: ${_decisionIds(html).toSet()}');
          for (final String placeholder in <String>[
            '<dd>effective date', '<dd>تاريخ السريان',
          ]) {
            expect(html, isNot(contains(placeholder)), reason: 'not filled in');
          }
        }, skip: releaseGate ? false : 'LEGAL_RELEASE=1 runs the release gate');
      });
    }

    for (final MapEntry<String, String> pair in kTranslations.entries) {
      test('${pair.key} (Arabic, reference) and ${pair.value} mirror each other', () {
        final String ar = _read(kPages[pair.key]!.$1);
        final String en = _read(kPages[pair.value]!.$1);
        expect(_h2Ids(ar), _h2Ids(en));
        expect(_decisionIds(ar), _decisionIds(en),
            reason: 'the same open decisions in both languages');
        expect('<li'.allMatches(ar).length, '<li'.allMatches(en).length);
        expect('<tr'.allMatches(ar).length, '<tr'.allMatches(en).length);
        expect(_hrefs(ar).where((String h) => h.startsWith('mailto:')).length,
            _hrefs(en).where((String h) => h.startsWith('mailto:')).length);
      });
    }
  });

  group('Owner decisions and release facts', () {
    final String privacyAr = _read('web/pages/bakasa/privacy.html');
    final String privacyEn = _read('web/pages/bakasa/privacy-en.html');
    final String deleteAr = _read('web/pages/bakasa/delete-account.html');
    final String deleteEn = _read('web/pages/bakasa/delete-account-en.html');

    final String termsAr = _read('web/pages/bakasa/terms.html');
    final String termsEn = _read('web/pages/bakasa/terms-en.html');

    test('iOS: the pages say that the app can ask for tracking permission', () {
      expect(_text(privacyEn), contains('iOS asks whether you allow Bakasa to track your activity'));
      expect(_text(privacyEn), contains('If you refuse, the app cannot read that identifier and the game works as usual'));
      expect(_text(privacyEn), isNot(contains('does not ask for permission to track you')));
      expect(_text(privacyAr), contains('يسألك نظام iOS إن كنت تسمح لبكاسة بتتبّع نشاطك'));
      expect(_text(privacyAr), isNot(contains('لا تطلب بكاسة إذنًا بتتبّعك')));
    });

    test('the publisher is a registered company; no unproven transfer safeguards', () {
      for (final String html in <String>[privacyEn, termsEn]) {
        expect(_text(html), contains('company registered in Egypt'));
        expect(_text(html), isNot(contains('appropriate safeguards')));
      }
      for (final String html in <String>[privacyAr, termsAr]) {
        expect(_text(html), contains('شركة مسجّلة في مصر'));
        expect(_text(html), isNot(contains('ضمانات مناسبة')));
      }
    });

    test('the terms: age, banned content, reports, blocking, no purchases', () {
      for (final String phrase in <String>[
        'aged 16 or over', 'We do not tolerate objectionable content',
        'harassment', 'hate speech', 'sexual or violent content',
        'exploitation of children', 'you can block your opponent',
        'you can report your opponent in the app in random matches',
        'no in-app purchases', 'the app shows the rules for play and chat and asks you to agree',
        'the Arabic version prevails',
      ]) {
        expect(_text(termsEn), contains(phrase));
      }
      for (final String phrase in <String>[
        '١٦ عامًا أو أكثر', 'لا نتسامح مع المحتوى المسيء', 'التحرش',
        'خطاب الكراهية', 'المحتوى الجنسي أو العنيف', 'استغلال للأطفال',
        'يمكنك حظر منافسك', 'يمكنك الإبلاغ عن منافسك من داخل التطبيق في المباريات العشوائية',
        'لا يحتوي هذا الإصدار على مشتريات', 'ويطلب موافقتك عليها', 'تُعتمد النسخة العربية',
      ]) {
        expect(_text(termsAr), contains(phrase));
      }
    });

    test('no internal notes or unfilled placeholders on the public pages', () {
      for (final (String file, String _) in kPages.values) {
        final String html = _read(file);
        for (final String bad in <String>['ملاحظات داخلية', 'مسودة إصدار', 'PR 10', 'PR 1', '[']) {
          expect(_text(html), isNot(contains(bad)), reason: '$file: $bad');
        }
      }
    });

    test('Arabic is the reference version', () {
      expect(_text(privacyEn), contains('the Arabic version prevails'));
      expect(_text(privacyAr), contains('تُعتمد النسخة العربية'));
    });

    test('minimum age is 16', () {
      expect(_text(privacyEn), contains('not directed at children under 16'));
      expect(_text(privacyAr), contains('دون سن ١٦ عامًا'));
    });

    test('a visible email action starts a deletion request without the app', () {
      for (final (String html, String subject) in <(String, String)>[
        (deleteEn, 'Delete my Bakasa account'),
        (deleteAr, 'حذف حسابي في بكاسة'),
      ]) {
        final Match? action = RegExp(r'<p class="email-action"><a href="([^"]+)">').firstMatch(html);
        expect(action, isNotNull);
        expect(Uri.decodeFull(action!.group(1)!), 'mailto:$kContactEmail?subject=$subject');
      }
    });

    test('email requests: 7-day reply, 30 days after verification, never credentials', () {
      final String en = _text(deleteEn);
      expect(en, contains('reply within 7 days'));
      expect(en, contains('within 30 days after we have confirmed that the account is yours'));
      expect(en, contains('We will never ask for your password, a verification code or any sign-in token'));
      final String ar = _text(deleteAr);
      expect(ar, contains('خلال ٧ أيام'));
      expect(ar, contains('خلال ٣٠ يومًا من تأكدنا من أن الحساب يخصك'));
      expect(ar, contains('لن نطلب منك أبدًا كلمة المرور أو رمز تحقق أو أي رمز لتسجيل الدخول'));
    });

    test('approved retention periods are stated', () {
      for (final String html in <String>[deleteEn, deleteAr]) {
        final String text = _text(html);
        for (final String n in html == deleteEn
            ? <String>['365 days after deletion or after the report is resolved', '180 days after deletion', '365 days after deletion', '35 days after deletion', 'Up to 14 days']
            : <String>['٣٦٥ يومًا بعد الحذف أو بعد حسم البلاغ', '١٨٠ يومًا بعد الحذف', '٣٦٥ يومًا بعد الحذف', '٣٥ يومًا بعد الحذف', 'حتى ١٤ يومًا']) {
          expect(text, contains(n));
        }
        // No automatic removal of old backups is active, so none may be promised.
        final RegExp backupRow = RegExp(r'<tr><td>(Server backups|النسخ الاحتياطية للخادم)[^\n]*</tr>');
        final String row = backupRow.firstMatch(html)!.group(0)!;
        expect(row, contains(html == deleteEn ? 'No automatic deletion date at present' : 'لا يوجد حاليًا موعد حذف تلقائي'));
      }
    });

    test('local coins and streak reset after a confirmed deletion only', () {
      expect(_text(deleteEn), contains('When our servers confirm that your deletion is complete, the app resets them on that phone'));
      expect(_text(deleteEn), contains('Nothing is reset while the deletion is still in progress, or if it fails or you cancel it'));
      expect(_text(deleteAr), contains('يعيد التطبيق ضبطها على هذا الموبايل'));
      expect(_text(privacyEn), contains('the app resets them on that phone'));
      for (final String html in <String>[privacyEn, deleteEn]) {
        expect(_text(html), isNot(contains('deleting your account does not remove them')));
      }
    });

    test('immediate re-registration creates a new, empty account', () {
      expect(_text(deleteEn), contains('You can do this straight away.'));
      expect(_text(deleteAr), contains('ويمكنك فعل ذلك فورًا'));
    });

    test('no claim that backups or logs are edited, or that Firebase is erased', () {
      expect(_text(deleteEn), contains('they are not edited when you delete your account'));
      expect(_text(deleteEn), contains('it removes the registration and makes a new one.'));
      expect(_text(deleteEn), isNot(contains('not connected to the old one')));
      expect(_text(deleteAr), contains('وينشئ تسجيلًا جديدًا.'));
      expect(_text(deleteAr), isNot(contains('لا صلة له بالقديم')));
      for (final String html in <String>[privacyEn, deleteEn]) {
        expect(_text(html).toLowerCase(), isNot(contains('backups are deleted immediately')));
      }
    });

    test('Firebase Authentication is not listed as a service in use', () {
      expect(_text(privacyEn), contains('Bakasa does not use Firebase Authentication'));
    });

    test('the ad partners, the host and the backup storage are named', () {
      for (final String html in <String>[privacyEn, privacyAr]) {
        for (final String name in <String>[
          'Google AdMob', 'Meta Audience Network', 'Unity Ads', 'Hostinger', 'Cloudflare',
        ]) {
          expect(_text(html), contains(name));
        }
      }
      expect(_text(privacyEn), contains('Hostinger (servers in Germany)'));
      expect(_text(privacyAr), contains('Hostinger (خوادم في ألمانيا)'));
    });

    test('the security text covers our backend only, not Firebase', () {
      expect(_text(privacyEn), contains('they do not cover notification registrations, which are stored in Firebase'));
      expect(_text(privacyAr), contains('ولا تشمل تسجيلات الإشعارات المحفوظة في Firebase'));
    });

    test('only the date and the Apple revocation wait; the preview stays marked', () {
      expect(kOpenItems.keys, <String>['D4', 'D13']);
      for (final String html in <String>[privacyEn, termsEn, deleteEn]) {
        if (_isPreview(html)) expect(html, contains('data-decision="D4"'));
      }
      if (_isPreview(deleteEn)) expect(deleteEn, contains('data-decision="D13"'));
    });

    test('the deletion pages quote the app’s real button labels', () {
      for (final String label in <String>[
        'Delete account', 'Delete guest profile', 'Continue',
        'Delete your account permanently?', 'Delete your guest profile permanently?',
        'Delete permanently', 'Your account has been deleted',
        'Your guest profile has been deleted', 'Your account is being deleted',
      ]) {
        expect(deleteEn, contains('<span class="ui">$label</span>'), reason: label);
      }
      for (final String label in <String>[
        'حذف الحساب', 'حذف بروفايل الزائر', 'متابعة', 'تمسح حسابك نهائيًا؟',
        'تمسح بروفايل الزائر نهائيًا؟', 'امسح نهائيًا', 'حسابك اتمسح',
        'بروفايل الزائر اتمسح', 'حسابك بيتمسح',
      ]) {
        expect(deleteAr, contains('<span class="ui">$label</span>'), reason: label);
      }
    });
  });
}
