// Drives the whole first session against the local backend: registration, planet, founding, first
// facilities, research laboratory, Signal, profile, ledger, and account deletion.
//
//   ./tool/e2e.sh <simulator id>
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:epoch/core/session_storage.dart';
import 'package:epoch/core/widgets/widgets.dart';
import 'package:epoch/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Set by `tool/e2e.sh --pictures`; holding each screen still for a picture triples the run time.
const _pictures = bool.fromEnvironment('PICTURES');
const _from = String.fromEnvironment('PICTURES_FROM');
const _mail = String.fromEnvironment('MAILPIT_URL', defaultValue: 'http://127.0.0.1:54624');

Future<String> _code(String email) async {
  final client = HttpClient();
  Future<Map<String, dynamic>> get(String path) async {
    final r = await (await client.getUrl(Uri.parse('$_mail$path'))).close();
    return jsonDecode(await r.transform(utf8.decoder).join()) as Map<String, dynamic>;
  }

  for (var i = 0; i < 40; i++) {
    final found = (await get('/api/v1/search?query=${Uri.encodeQueryComponent('to:$email')}'))['messages'] as List;
    if (found.isNotEmpty) {
      final body = await get('/api/v1/message/${(found.first as Map)['ID']}');
      return RegExp(r'\b(\d{6})\b').firstMatch(body['Text'] as String)![1]!;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw StateError('No code arrived for $email');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a new player founds, builds, publishes and leaves', (t) async {
    Future<void> settle([int ms = 600]) async {
      for (var i = 0; i < ms ~/ 50; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> until(Finder f, {int seconds = 25}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (f.evaluate().isEmpty) {
        if (DateTime.now().isAfter(end)) {
          final seen = t.widgetList<Text>(find.byType(Text)).map((w) => w.data).whereType<String>().take(40).join(' | ');
          fail('Timed out waiting for $f. On screen: $seen');
        }
        await t.pump(const Duration(milliseconds: 100));
      }
      await settle(250);
    }

    Future<void> shot(String name) async {
      if (!_pictures || name.compareTo(_from) < 0) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(400);
      debugPrint('SHOT:$name');
      await settle(700);
    }

    Future<void> tap(Finder f) async {
      await t.ensureVisible(f.first);
      await settle(100);
      await t.tap(f.first);
      await settle(200);
    }

    Finder button(String label) => find.widgetWithText(EpochButton, label);
    Finder field(String label) => find.byWidgetPredicate((w) => w is Field && w.label == label);
    Finder nav(String label) => find.descendant(of: find.byType(Scaffold), matching: find.text(label)).last;
    Future<void> type(String label, String text) async {
      await t.enterText(find.descendant(of: field(label), matching: find.byType(TextField)), text);
      await settle(200);
    }

    final id = Random().nextInt(900000) + 100000;
    final email = 'e2e$id@example.test', username = 'e2e_$id';

    // Start signed out, whoever used this simulator last.
    await const SecureSessionStorage().removePersistedSession();
    await app.main();
    await until(find.text('Register'));
    await shot('01-welcome');

    await tap(button('Register'));
    await until(field('Email'));
    await type('Email', email);
    await type('Password', 'short');
    await tap(button('Continue'));
    expect(find.text('Use at least 10 characters, with letters and numbers.'), findsOneWidget);
    await type('Password', 'orbit${id}station');
    await shot('02-register');
    await tap(button('Continue'));
    await until(find.text('Check your email'));
    await type('Six-digit code', await _code(email));

    await until(find.text('Who are you?'));
    await type('Username', 'admin');
    await until(find.text('@admin is not available'));
    await type('Username', username);
    await type('Display name', 'Imani Vale');
    await until(find.text('@$username is available'));
    await shot('03-identity');
    await tap(button('Continue'));

    await until(find.text('Your planet'));
    await shot('04-survey');
    await tap(button('Begin survey'));
    await until(button('Claim this planet'));
    await settle(1600);
    await shot('05-planet');
    await tap(button('Claim this planet'));

    await until(find.text('Name your civilization'));
    await type('Name', 'Meridian $id');
    await type('Founding declaration (optional)', 'We keep the record, and we keep it open.');
    await shot('06-name');
    await tap(button('Continue'));
    await until(find.text('Choose an emblem'));
    await shot('07-emblem');
    await tap(button('Found Meridian $id'));

    await until(find.text('Start with power'));
    await shot('08-power');
    await tap(button('Build solar array'));
    await until(find.textContaining('Under construction'));
    await until(find.text('Now something to use it'));
    await tap(button('Build mineral extraction'));
    await until(find.textContaining('is producing'), seconds: 40);
    await shot('09-announce');
    await tap(button('Publish on Signal'));

    await until(find.text('Treasury'));
    await shot('10-home');
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -620));
    await shot('11-home-lower');
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, 1500));
    await settle();

    await tap(button('Build'));
    await until(find.text('Infrastructure'));
    await shot('12-infrastructure');
    await tap(find.text('Habitation district'));
    await until(button('Build'));
    await shot('13-facility');
    await tap(button('Build').last);
    await until(find.textContaining('Habitation district, level 1'));
    await settle(800);
    await t.pageBack();
    await settle();

    await tap(button('Research'));
    await until(find.text('Dependency map'));
    await shot('14-research');
    await tap(find.text('Dependency map'));
    await shot('15-research-map');
    await t.pageBack();
    await settle();

    await tap(nav('Universe'));
    await until(find.textContaining('charted'));
    await shot('16-universe');

    await tap(nav('Signal'));
    await until(find.textContaining('has been founded on'));
    await shot('17-signal');
    await t.tap(find.byIcon(Icons.favorite_border_rounded).first);
    await until(find.byIcon(Icons.favorite_rounded));
    await t.tap(find.textContaining('has been founded on').first);
    await until(find.text('No replies yet.'));
    await t.enterText(find.byType(TextField).last, 'Day one of the #record.');
    await settle();
    await tap(find.widgetWithText(PillButton, 'Reply'));
    await settle(1000);
    await until(find.textContaining('Day one of the'));
    await shot('18-thread');
    await t.pageBack();
    await settle();

    // Repost it, then quote it.
    await t.tap(find.byIcon(Icons.repeat_rounded).first);
    await until(find.text('Repost'));
    await tap(find.text('Repost'));
    await settle(900);
    await t.tap(find.byIcon(Icons.repeat_rounded).first);
    await until(find.text('Undo repost'));
    await tap(find.text('Quote'));
    await until(find.text('Add a comment'));
    await t.enterText(find.byType(TextField).last, 'Where it began.');
    await shot('18b-quote');
    await tap(find.widgetWithText(PillButton, 'Post'));
    await settle(1000);
    await until(find.text('Where it began.'));
    await shot('18c-feed');
    await tap(find.byIcon(Icons.search_rounded));
    await until(find.text('#record'));
    await shot('18d-explore');
    await t.pageBack();
    await settle();

    await tap(nav('Exchange'));
    await until(find.text('Registration grant'));
    await tap(button('Contribute to the treasury'));
    await until(field('Credits'));
    await type('Credits', '50');
    await tap(button('Review'));
    await until(find.text('Review contribution'));
    await tap(button('Contribute 50 credits'));
    await until(find.text('Contribution to the treasury'));
    await shot('19-exchange');

    await tap(nav('Identity'));
    await until(find.text('@$username'));
    await shot('20-identity');
    await tap(find.text('History'));
    await until(find.text('Founded a civilization'));
    await tap(find.text('Meridian $id'));
    await until(find.textContaining('simulated residents'));
    await shot('21-civilization');
    await t.pageBack();
    await settle();

    await tap(nav('Home'));
    await tap(find.byIcon(Icons.notifications_none_rounded));
    await until(find.textContaining('Solar array level 1'));
    await shot('22-notifications');
    await t.pageBack();
    await settle();

    await tap(nav('Identity'));
    await tap(find.byIcon(Icons.tune_rounded).last);
    await until(find.text('Privacy'));
    await shot('23-settings');
    await t.scrollUntilVisible(find.text('Delete account'), 200, scrollable: find.byType(Scrollable).last);
    await tap(find.text('Delete account'));
    await until(find.text('Delete permanently'));
    await type('Type $username to confirm', username);
    await tap(button('Delete permanently'));
    await until(find.text('Sign in'));
  });
}
