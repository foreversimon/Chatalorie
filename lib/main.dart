import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'home.dart';
import 'language.dart';
import 'onboarding.dart';
import 'state.dart';
import 'style.dart';

final _regularTheme = appTheme();
final _compactTheme = appTheme(compact: true);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      const ['chatalorie'],
      await rootBundle.loadString('NOTICE'),
    );
    yield LicenseEntryWithLineBreaks(
      const ['Source Han Sans SC'],
      await rootBundle.loadString('assets/fonts/LICENSE.txt'),
    );
  });
  runApp(const ProviderScope(child: ChatalorieApp()));
}

class ChatalorieApp extends ConsumerWidget {
  const ChatalorieApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = ref.watch(languageProvider).valueOrNull ?? AppLanguage.simplified;
    return AppLanguageScope(language: language, child: MaterialApp(
    title: 'Chatalorie',
    debugShowCheckedModeBanner: false,
    theme: _regularTheme,
    locale: language.locale,
    supportedLocales: AppLanguage.values.map((language) => language.locale),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) {
      final width = MediaQuery.sizeOf(context).width;
      // Keep the Theme widget unconditionally in the tree so transitioning from
      // an initial 0x0 Android surface to the real viewport never remounts the
      // Navigator or HomePage.
      final compact = width > 0 && width < compactPhoneWidth;
      return Theme(data: compact ? _compactTheme : _regularTheme, child: child!);
    },
    home: const _Shell(),
    ));
  }
}

class _Shell extends ConsumerStatefulWidget {
  const _Shell();

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  bool _onboardingChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _onboardingChecked) return;
      _onboardingChecked = true;
      try {
        if (!await ref.read(onboardingProvider.future) && mounted) {
          await openOnboarding(context);
        }
      } catch (_) {
        // The journal screens can still report and retry storage errors.
      }
    });
  }

  @override
  Widget build(BuildContext context) => const HomePage();
}
