import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'router.dart';
import 'theme/theme.dart';
import '../features/universities/tenant.dart';

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark); // dark-first per design

class OmniCampusApp extends ConsumerWidget {
  const OmniCampusApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(activeTenantProvider).valueOrNull?.accent;
    return MaterialApp.router(
      title: 'OmniCampus',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(brightness: Brightness.light, accent: accent),
      darkTheme: buildTheme(brightness: Brightness.dark, accent: accent),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
    );
  }
}

/// Shown instead of crashing when the build was not given Supabase configuration.
class ConfigMissingApp extends StatelessWidget {
  const ConfigMissingApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: buildTheme(brightness: Brightness.dark),
        home: const Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'OmniCampus is not configured.\n\nRun with:\nflutter run --dart-define-from-file=dart_defines.json\n(see README → Configuration)',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
