import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config.dart';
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
  await Supabase.initialize(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey);
  runApp(HumDardApp(session: AppSession()));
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
  Widget build(BuildContext context) => SessionScope(
        session: widget.session,
        child: MaterialApp.router(
          title: 'Hum-Dard · ہم درد',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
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
