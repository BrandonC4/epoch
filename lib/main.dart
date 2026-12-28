import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/router.dart';
import 'core/config.dart';
import 'core/session_storage.dart';
import 'core/theme/tokens.dart';
import 'core/widgets/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(
      ['Manrope'], 'Manrope is licensed under the SIL Open Font License, Version 1.1. https://openfontlicense.org')));
  if (!Config.isValid) {
    runApp(const _Unconfigured());
    return;
  }
  await Supabase.initialize(
    url: Config.supabaseUrl,
    publishableKey: Config.supabaseKey,
    authOptions: const FlutterAuthClientOptions(localStorage: SecureSessionStorage()),
    debug: false,
  );
  runApp(ProviderScope(retry: (_, _) => null, child: const EpochApp()));
}

class EpochApp extends ConsumerWidget {
  const EpochApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Tone.ground),
        child: MaterialApp.router(
          title: 'epoch',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          routerConfig: ref.watch(routerProvider),
        ),
      );
}

class _Unconfigured extends StatelessWidget {
  const _Unconfigured();
  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(
          body: MessageView(
            title: 'Missing configuration',
            body: 'Run the app with --dart-define-from-file=env/local.json. See README.md.',
          ),
        ),
      );
}
