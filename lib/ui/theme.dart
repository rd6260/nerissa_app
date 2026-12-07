import 'package:material_ui/material_ui.dart';

/// Nerissa's look: ink navy and brass on warm paper, the colours of a
/// well-kept chamber, with a serif for headings.
class N {
  static const ink = Color(0xFF16213A);
  static const brass = Color(0xFFA9812F);
  static const paper = Color(0xFFF6F3EC);
  static const card = Color(0xFFFFFDF8);
  static const line = Color(0xFFE4DDCD);
  static const muted = Color(0xFF6B6A63);
  static const danger = Color(0xFFB3261E);
  static const ok = Color(0xFF2E7D4F);
  static const serif = 'serif';

  static const kindColors = {
    'hearing': Color(0xFF16213A),
    'deadline': Color(0xFFB3261E),
    'reminder': Color(0xFFA9812F),
    'task': Color(0xFF4A6B8A),
  };

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(seedColor: ink, primary: ink, secondary: brass, surface: paper, brightness: Brightness.light);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: paper,
      dividerColor: line,
      appBarTheme: const AppBarTheme(backgroundColor: paper, foregroundColor: ink, elevation: 0, scrolledUnderElevation: 0),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: line)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line)),
        isDense: true,
      ),
      chipTheme: const ChipThemeData(side: BorderSide(color: line), backgroundColor: card),
      navigationRailTheme: const NavigationRailThemeData(backgroundColor: ink, indicatorColor: brass),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(fontFamily: serif, color: ink, fontWeight: FontWeight.w600),
        headlineSmall: TextStyle(fontFamily: serif, color: ink, fontWeight: FontWeight.w600),
        titleLarge: TextStyle(fontFamily: serif, color: ink, fontWeight: FontWeight.w600),
      ),
    );
  }
}
