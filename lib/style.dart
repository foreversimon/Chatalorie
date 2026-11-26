import 'package:flutter/material.dart';
import 'language.dart';

const canvas = Color(0xFF141519);
const panel = Color(0xFF1D2025);
const raised = Color(0xFF272B31);
const border = Color(0xFF333840);
const ink = Color(0xFFEAECEF);
const muted = Color(0xFFA7AFB8);
const accent = Color(0xFFB8E998);
const amber = Color(0xFFF1C68A);
const compactPhoneWidth = 400.0;
const _fontFallback = [
  'Noto Sans CJK SC', 'Noto Sans SC', 'PingFang SC', 'Microsoft YaHei',
];

class FloatingField extends StatelessWidget {
  const FloatingField({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    // OutlineInputBorder paints its floating label above the input box.
    // Keep that paint area inside animated and scrolling form sections.
    padding: EdgeInsets.only(top: MediaQuery.textScalerOf(context).scale(16) * 0.65),
    child: child,
  );
}

ThemeData appTheme({bool compact = false}) {
  final colors = ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark).copyWith(
    primary: accent, onPrimary: const Color(0xFF192411), surface: panel,
    onSurface: ink, outline: border, onSurfaceVariant: muted,
  );
  final base = ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: canvas,
    useMaterial3: true,
    dividerColor: border,
    appBarTheme: const AppBarTheme(backgroundColor: canvas, surfaceTintColor: Colors.transparent),
    dialogTheme: const DialogThemeData(backgroundColor: panel, surfaceTintColor: Colors.transparent),
    inputDecorationTheme: InputDecorationTheme(
      labelStyle: const TextStyle(height: 1.5, leadingDistribution: TextLeadingDistribution.even),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) => TextStyle(
        height: 1.5,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: _fontFallback,
        color: states.contains(WidgetState.error) ? colors.error
            : states.contains(WidgetState.focused) ? accent : muted,
      )),
      floatingLabelAlignment: FloatingLabelAlignment.start,
      filled: true, fillColor: canvas,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: border)),
    ),
  );
  final text = base.textTheme.apply(fontFamilyFallback: _fontFallback);
  return base.copyWith(textTheme: text.copyWith(
    bodyLarge: text.bodyLarge?.copyWith(fontSize: compact ? 14 : 16, height: compact ? 1.35 : 1.45, letterSpacing: 0.1, fontWeight: FontWeight.w400),
    bodyMedium: text.bodyMedium?.copyWith(fontSize: compact ? 14 : 15, height: compact ? 1.35 : 1.45, letterSpacing: 0.1, fontWeight: FontWeight.w400),
    bodySmall: text.bodySmall?.copyWith(fontSize: compact ? 12 : 13, height: 1.35, letterSpacing: 0),
    titleMedium: text.titleMedium?.copyWith(fontSize: compact ? 15 : null, height: 1.3, letterSpacing: 0),
    titleLarge: compact ? text.titleLarge?.copyWith(fontSize: 20) : null,
    headlineSmall: compact ? text.headlineSmall?.copyWith(fontSize: 22) : null,
    headlineMedium: compact ? text.headlineMedium?.copyWith(fontSize: 24) : null,
    labelLarge: text.labelLarge?.copyWith(fontSize: compact ? 13 : 14, height: 1.25, letterSpacing: 0),
  ));
}

class Surface extends StatelessWidget {
  const Surface({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding ?? EdgeInsets.all(MediaQuery.sizeOf(context).width < compactPhoneWidth ? 14 : 18),
    decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

void notify(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: AppText(message)));
}

class ContentColumn extends StatelessWidget {
  const ContentColumn({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.fromLTRB(
      MediaQuery.sizeOf(context).width < compactPhoneWidth ? 12 : 18,
      20,
      MediaQuery.sizeOf(context).width < compactPhoneWidth ? 12 : 18,
      32 + MediaQuery.paddingOf(context).bottom,
    ),
    children: [
      Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children))),
    ],
  );
}
