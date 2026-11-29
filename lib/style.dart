import 'package:flutter/material.dart';
import 'language.dart';
import 'motion.dart';

// Base palette: a deep green-black canvas with soft layered surfaces.
const canvas = Color(0xFF0A0F0D);
const panel = Color(0xFF141A18);
const raised = Color(0xFF1E2522);
const border = Color(0xFF26302C);
const ink = Color(0xFFEDF2EF);
const muted = Color(0xFF8D9993);
const accent = Color(0xFF1ED38A);
const amber = Color(0xFFF5C542);
const violet = Color(0xFFA47CF3);
const rose = Color(0xFFF2667F);
const sky = Color(0xFF6FB6FF);
const onAccent = Color(0xFF03150C);

/// Colours used for macronutrients everywhere in the app.
const proteinColor = accent;
const carbsColor = amber;
const fatColor = violet;

const compactPhoneWidth = 400.0;
const appFontFamily = 'Source Han Sans SC';

/// Tabular numbers keep animated counters from jittering.
const numFeatures = [FontFeature.tabularFigures()];

TextStyle numStyle(double size, {Color color = ink, FontWeight weight = FontWeight.w700}) => TextStyle(
  fontSize: size, color: color, fontWeight: weight, fontFeatures: numFeatures,
  letterSpacing: -0.3, height: 1.1,
);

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
    primary: accent, onPrimary: onAccent, secondary: amber, surface: panel,
    onSurface: ink, outline: border, onSurfaceVariant: muted,
    surfaceContainerHighest: raised, surfaceContainerHigh: raised, surfaceContainer: panel,
    surfaceContainerLow: panel, surfaceContainerLowest: canvas,
  );
  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(999));
  final inputBorder = OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none);
  final base = ThemeData(
    fontFamily: appFontFamily,
    colorScheme: colors,
    scaffoldBackgroundColor: canvas,
    useMaterial3: true,
    dividerColor: border,
    splashFactory: InkRipple.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: SmoothPageTransitionsBuilder(),
      TargetPlatform.iOS: SmoothPageTransitionsBuilder(),
      TargetPlatform.windows: SmoothPageTransitionsBuilder(),
      TargetPlatform.macOS: SmoothPageTransitionsBuilder(),
      TargetPlatform.linux: SmoothPageTransitionsBuilder(),
      TargetPlatform.fuchsia: SmoothPageTransitionsBuilder(),
    }),
    appBarTheme: const AppBarTheme(backgroundColor: canvas, surfaceTintColor: Colors.transparent, elevation: 0,
      scrolledUnderElevation: 0, centerTitle: false),
    dialogTheme: DialogThemeData(backgroundColor: panel, surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: panel, surfaceTintColor: Colors.transparent,
      showDragHandle: true, dragHandleColor: border,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
    popupMenuTheme: PopupMenuThemeData(color: raised, surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: raised,
      contentTextStyle: const TextStyle(color: ink),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: accent, foregroundColor: onAccent, disabledBackgroundColor: raised,
      minimumSize: const Size(64, 48), shape: pill,
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontFamily: appFontFamily),
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: ink, backgroundColor: raised, side: BorderSide.none,
      minimumSize: const Size(64, 44), shape: pill,
    )),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: accent, shape: pill)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: ink)),
    chipTheme: ChipThemeData(backgroundColor: raised, selectedColor: accent.withValues(alpha: 0.18),
      side: BorderSide.none, shape: pill, labelStyle: const TextStyle(color: ink), showCheckmark: false),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: raised,
      thumbColor: accent,
      overlayColor: accent.withValues(alpha: 0.14),
      trackHeight: 7,
      trackShape: const RoundedRectSliderTrackShape(),
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 10,
        elevation: 0,
        pressedElevation: 0,
      ),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
      showValueIndicator: ShowValueIndicator.never,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent, linearTrackColor: raised,
      borderRadius: BorderRadius.all(Radius.circular(99))),
    expansionTileTheme: const ExpansionTileThemeData(shape: Border(), collapsedShape: Border(),
      iconColor: accent, collapsedIconColor: muted),
    listTileTheme: ListTileThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    inputDecorationTheme: InputDecorationTheme(
      labelStyle: const TextStyle(height: 1.5, leadingDistribution: TextLeadingDistribution.even),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) => TextStyle(
        height: 1.5,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamily: appFontFamily,
        color: states.contains(WidgetState.error) ? colors.error
            : states.contains(WidgetState.focused) ? accent : muted,
      )),
      floatingLabelAlignment: FloatingLabelAlignment.start,
      filled: true, fillColor: raised,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: accent, width: 1.4)),
    ),
  );
  final text = base.textTheme.apply(bodyColor: ink, displayColor: ink);
  return base.copyWith(textTheme: text.copyWith(
    bodyLarge: text.bodyLarge?.copyWith(fontSize: compact ? 14 : 16, height: compact ? 1.35 : 1.45, letterSpacing: 0.1, fontWeight: FontWeight.w400),
    bodyMedium: text.bodyMedium?.copyWith(fontSize: compact ? 14 : 15, height: compact ? 1.35 : 1.45, letterSpacing: 0.1, fontWeight: FontWeight.w400),
    bodySmall: text.bodySmall?.copyWith(fontSize: compact ? 12 : 13, height: 1.35, letterSpacing: 0, color: muted),
    titleMedium: text.titleMedium?.copyWith(fontSize: compact ? 15 : 16, height: 1.3, letterSpacing: 0, fontWeight: FontWeight.w700),
    titleLarge: text.titleLarge?.copyWith(fontSize: compact ? 19 : 21, fontWeight: FontWeight.w800),
    headlineSmall: text.headlineSmall?.copyWith(fontSize: compact ? 21 : null, fontWeight: FontWeight.w800),
    headlineMedium: text.headlineMedium?.copyWith(fontSize: compact ? 24 : null, fontWeight: FontWeight.w800),
    labelLarge: text.labelLarge?.copyWith(fontSize: compact ? 13 : 14, height: 1.25, letterSpacing: 0),
  ));
}

class Surface extends StatelessWidget {
  const Surface({super.key, required this.child, this.padding, this.color, this.gradient});
  final Widget child;
  final EdgeInsets? padding;
  final Color? color;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding ?? EdgeInsets.all(MediaQuery.sizeOf(context).width < compactPhoneWidth ? 16 : 18),
    decoration: BoxDecoration(
      color: gradient == null ? color ?? panel : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

/// A slightly lighter rounded tile used inside a [Surface].
class Tile extends StatelessWidget {
  const Tile({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color = raised});
  final Widget child;
  final EdgeInsets padding;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white.withValues(alpha: 0.04)),
    ),
    child: child,
  );
}

class InlineActionError extends StatelessWidget {
  const InlineActionError(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: AppText(message, style: const TextStyle(color: amber)),
    ),
  );
}

const floatingHeaderHeight = 58.0;

class ContentColumn extends StatelessWidget {
  const ContentColumn({super.key, required this.children, this.animate = false});
  final List<Widget> children;

  /// Staggers the children in with a fade and a short upward slide.
  final bool animate;

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.fromLTRB(
      MediaQuery.sizeOf(context).width < compactPhoneWidth ? 12 : 16,
      12 + MediaQuery.paddingOf(context).top,
      MediaQuery.sizeOf(context).width < compactPhoneWidth ? 12 : 16,
      32 + MediaQuery.paddingOf(context).bottom,
    ),
    children: [
      Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var index = 0; index < children.length; index++)
            animate ? Reveal(delay: Duration(milliseconds: 40 * index.clamp(0, 10)), child: children[index]) : children[index],
        ]))),
    ],
  );
}

/// Round, softly filled icon button used in page headers.
class CircleButton extends StatelessWidget {
  const CircleButton({super.key, required this.icon, required this.onPressed, this.tooltip, this.color = panel,
    this.foreground = ink, this.size = 44}) : glyph = null;
  const CircleButton.custom({super.key, required Widget this.glyph, required this.onPressed,
    this.tooltip, this.color = panel, this.foreground = ink, this.size = 44}) : icon = null;
  final IconData? icon;
  final Widget? glyph;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color color;
  final Color foreground;
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip == null ? '' : context.tr(tooltip!),
    child: Pressable(
      onTap: onPressed,
      semanticLabel: tooltip == null ? null : context.tr(tooltip!),
      child: Container(
        width: size, height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.06))),
        child: glyph == null
            ? Icon(icon, size: size * 0.45, color: onPressed == null ? muted : foreground)
            : Center(child: glyph),
      ),
    ),
  );
}

/// Full-screen page with a transparent floating header; title fades out on scroll.
class AppPage extends StatefulWidget {
  const AppPage({super.key, required this.title, required this.child, this.actions = const []});
  final String title;
  final Widget child;
  final List<Widget> actions;

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  double _titleOpacity = 1.0;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final next = (1.0 - (notification.metrics.pixels / 28.0)).clamp(0.0, 1.0);
    if ((next - _titleOpacity).abs() > 0.01) {
      setState(() => _titleOpacity = next);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: MediaQuery(
                data: media.copyWith(
                  padding: media.padding.copyWith(
                    top: media.padding.top + floatingHeaderHeight,
                  ),
                ),
                child: widget.child,
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: FloatingHeaderBackdrop(
              child: SafeArea(
                bottom: false,
                child: PageHeader(
                  title: widget.title,
                  actions: widget.actions,
                  titleOpacity: _titleOpacity,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Soft translucent fade behind floating page headers without a hard edge.
class FloatingHeaderBackdrop extends StatelessWidget {
  const FloatingHeaderBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.55, 1.0],
                colors: [
                  canvas.withValues(alpha: 0.72),
                  canvas.withValues(alpha: 0.25),
                  canvas.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.titleOpacity = 1.0,
  });
  final String title;
  final List<Widget> actions;
  final double titleOpacity;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
    child: Row(children: [
      if (Navigator.of(context).canPop()) ...[
        CircleButton(
          icon: Icons.arrow_back_rounded,
          tooltip: '返回',
          size: 40,
          color: panel.withValues(alpha: 0.8),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: 12),
      ] else const SizedBox(width: 4),
      Expanded(
        child: IgnorePointer(
          ignoring: titleOpacity < 0.05,
          child: Opacity(
            opacity: titleOpacity,
            child: Transform.translate(
              offset: Offset(0, -6 * (1 - titleOpacity)),
              child: AppText(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 19,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ),
        ),
      ),
      ...actions,
    ]),
  );
}

/// A section heading with an optional trailing widget.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing, this.icon, this.color});
  final String title;
  final Widget? trailing;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(children: [
      if (icon != null) ...[
        Icon(icon, size: 16, color: color ?? muted.withValues(alpha: 0.85)),
        const SizedBox(width: 7),
      ],
      Expanded(child: AppText(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 15))),
      ?trailing,
    ]),
  );
}

/// Rounded animated progress bar.
class MacroBar extends StatelessWidget {
  const MacroBar({super.key, required this.value, required this.color, this.height = 5});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(99),
    child: Container(
      height: height, color: Colors.white.withValues(alpha: 0.06),
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, factor, _) => FractionallySizedBox(
          widthFactor: factor,
          heightFactor: 1,
          child: DecoratedBox(decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: color,
          )),
        ),
      ),
    ),
  );
}

/// Segmented control with a sliding highlight.
class PillTabs extends StatelessWidget {
  const PillTabs({super.key, required this.labels, required this.selected, required this.onChanged,
    this.expand = false, this.height = 42, this.background = panel, this.indicator = raised});
  final List<String> labels;
  final int selected;
  final ValueChanged<int>? onChanged;
  final bool expand;
  final double height;
  final Color background;
  final Color indicator;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge;
    Widget tab(int index) => Pressable(
      scale: 0.97,
      onTap: onChanged == null ? null : () => onChanged!(index),
      child: Container(
        height: height - 8,
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(horizontal: expand ? 8 : 18),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 220),
          style: (style ?? const TextStyle()).copyWith(
            color: index == selected ? ink : muted,
            fontWeight: index == selected ? FontWeight.w700 : FontWeight.w500,
          ),
          child: AppText(labels[index], maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final row = Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [
          for (var i = 0; i < labels.length; i++) expand ? Expanded(child: tab(i)) : tab(i),
        ]);
        if (!expand) {
          // Equal-width tabs so the indicator can slide by fractions.
          return IntrinsicWidth(child: Stack(children: [
            _indicator(),
            Row(children: [for (var i = 0; i < labels.length; i++) Expanded(child: tab(i))]),
          ]));
        }
        return Stack(children: [_indicator(), row]);
      }),
    );
  }

  Widget _indicator() => Positioned.fill(child: AnimatedAlign(
    duration: const Duration(milliseconds: 240),
    curve: Curves.easeOutCubic,
    alignment: Alignment(labels.length == 1 ? 0 : -1 + 2 * selected / (labels.length - 1), 0),
    child: FractionallySizedBox(
      widthFactor: 1 / labels.length,
      child: Container(decoration: BoxDecoration(
        color: indicator,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      )),
    ),
  ));
}
