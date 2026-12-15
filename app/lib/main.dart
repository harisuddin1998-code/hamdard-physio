import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config.dart';
import 'core/i18n.dart';
import 'core/theme.dart';
import 'data/session.dart';
import 'router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // ?a11y=1 → build the accessibility tree up front (screen readers, automated E2E tests).
  if (Uri.base.queryParameters.containsKey('a11y')) SemanticsBinding.instance.ensureSemantics();
  if (!AppConfig.isConfigured) {
    runApp(const _MissingConfig());
    return;
  }
  await Future.wait([AppLang.load(), initializeDateFormatting('ur'), initializeDateFormatting('en')]);
  await Supabase.initialize(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey);
  final session = AppSession();
  session.wantsDoctor = AppConfig.appVariant == 'professional';
  runApp(HumDardApp(session: session));
}

class HumDardApp extends StatefulWidget {
  const HumDardApp({super.key, required this.session});
  final AppSession session;

  @override
  State<HumDardApp> createState() => _HumDardAppState();
}

class _HumDardAppState extends State<HumDardApp> {
  late final router = buildRouter(widget.session);

  @override
  void initState() {
    super.initState();
    AppLang.notifier.addListener(_onLang);
  }

  @override
  void dispose() {
    AppLang.notifier.removeListener(_onLang);
    super.dispose();
  }

  /// Language changed: new locale (→ right-to-left for Urdu) and rebuild every screen, including
  /// const widgets and pages further down the stack, so all labels switch at once.
  void _onLang() {
    setState(() {});
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) => SessionScope(
        session: widget.session,
        child: MaterialApp.router(
          title: 'Hum-Dard · ہم درد',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          locale: AppLang.locale,
          supportedLocales: const [Locale('en'), Locale('ur')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        ),
      );
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();
  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Missing configuration.\nRun with --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
