// Stile arcade, lo stesso della webapp (frontend/style.css): palette delle
// animazioni pixel art (sfondo blu notte, maglia rossa, fascia gialla,
// pantaloncini blu), font pixel, riquadri squadrati con ombra piena.

import 'package:material_ui/material_ui.dart';

class Arcade {
  static const bg = Color(0xFF120F1F);
  static const bg2 = Color(0xFF18142A); // = sfondo degli sprite
  static const card = Color(0xFF1E1936);
  static const card2 = Color(0xFF282148);
  static const testo = Color(0xFFF1EEFF);
  static const muted = Color(0xFFA49CC8);
  static const bordo = Color(0xFF3D3468);
  static const ombra = Color(0xFF07050D);
  static const giallo = Color(0xFFFFCE40);
  static const inchiostro = Color(0xFF1A1300);
  static const morbido = Color(0xFF3A3150);
  static const rosso = Color(0xFFE8483A);
  static const blu = Color(0xFF3E62C4);
  static const ciano = Color(0xFF4FD8E8);
  static const verde = Color(0xFF4FD17A);

  static const pixel = 'PressStart2P';
  static const corpo = 'PixelifySans';

  static TextStyle titolo(double size, {Color color = giallo}) =>
      TextStyle(fontFamily: pixel, fontSize: size, height: 1.5, color: color, letterSpacing: 0.3);

  static ThemeData tema() {
    const schema = ColorScheme(
      brightness: Brightness.dark,
      primary: giallo,
      onPrimary: inchiostro,
      secondary: rosso,
      onSecondary: testo,
      tertiary: ciano,
      onTertiary: inchiostro,
      error: rosso,
      onError: testo,
      surface: card,
      onSurface: testo,
      onSurfaceVariant: muted,
      surfaceContainerHighest: card2,
      surfaceContainerHigh: card2,
      surfaceContainer: card,
      surfaceContainerLow: bg2,
      outline: bordo,
      outlineVariant: bordo,
      secondaryContainer: morbido,
      onSecondaryContainer: testo,
      primaryContainer: morbido,
      onPrimaryContainer: giallo,
    );
    const squadrato = RoundedRectangleBorder(borderRadius: BorderRadius.zero);
    final base = ThemeData(colorScheme: schema, useMaterial3: true, fontFamily: corpo);
    final t = base.textTheme;
    final bottone = WidgetStatePropertyAll(titolo(10, color: inchiostro).copyWith(height: 1.2));
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      textTheme: t.copyWith(
        headlineMedium: titolo(20),
        headlineSmall: titolo(15),
        titleLarge: titolo(14),
        titleMedium: t.titleMedium?.copyWith(fontFamily: corpo, fontSize: 19, fontWeight: FontWeight.w600, color: testo),
        titleSmall: titolo(10, color: ciano),
        labelLarge: t.labelLarge?.copyWith(fontFamily: corpo, fontSize: 15, fontWeight: FontWeight.w600),
        bodyLarge: t.bodyLarge?.copyWith(fontSize: 17),
        bodyMedium: t.bodyMedium?.copyWith(fontSize: 16),
        bodySmall: t.bodySmall?.copyWith(fontSize: 14, color: muted),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: bg2,
        foregroundColor: testo,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(bottom: BorderSide(color: ombra, width: 4)),
        titleTextStyle: titolo(13),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: bg2,
        indicatorColor: giallo,
        indicatorShape: squadrato,
        labelTextStyle: WidgetStatePropertyAll(titolo(8, color: muted)),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? inchiostro : muted)),
      ),
      cardTheme: const CardThemeData(color: card, shape: squadrato, elevation: 0, margin: EdgeInsets.zero),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(squadrato),
          backgroundColor: const WidgetStatePropertyAll(giallo),
          foregroundColor: const WidgetStatePropertyAll(inchiostro),
          textStyle: bottone,
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 16)),
          side: const WidgetStatePropertyAll(BorderSide(color: ombra, width: 2)),
          elevation: const WidgetStatePropertyAll(0),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(squadrato),
          foregroundColor: const WidgetStatePropertyAll(testo),
          side: const WidgetStatePropertyAll(BorderSide(color: bordo, width: 2)),
          textStyle: WidgetStatePropertyAll(titolo(10, color: testo).copyWith(height: 1.2)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 16)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(squadrato),
          foregroundColor: const WidgetStatePropertyAll(ciano),
          textStyle: WidgetStatePropertyAll(titolo(9, color: ciano).copyWith(height: 1.2)),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: bg2,
        border: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: bordo, width: 2)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: bordo, width: 2)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: giallo, width: 2)),
        hintStyle: TextStyle(color: muted),
        suffixStyle: TextStyle(color: muted),
      ),
      chipTheme: const ChipThemeData(
        shape: squadrato,
        side: BorderSide(color: bordo, width: 2),
        backgroundColor: bg2,
        selectedColor: giallo,
        secondarySelectedColor: giallo,
        checkmarkColor: inchiostro,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero, side: BorderSide(color: bordo, width: 2)),
        titleTextStyle: titolo(12),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: card,
        shape: Border(top: BorderSide(color: giallo, width: 4)),
        dragHandleColor: bordo,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: giallo,
        contentTextStyle: const TextStyle(fontFamily: corpo, fontSize: 16, color: inchiostro, fontWeight: FontWeight.w600),
        shape: const RoundedRectangleBorder(side: BorderSide(color: ombra, width: 2)),
        behavior: SnackBarBehavior.floating,
      ),
      popupMenuTheme: const PopupMenuThemeData(color: card, shape: RoundedRectangleBorder(side: BorderSide(color: bordo, width: 2))),
      dividerTheme: const DividerThemeData(color: bordo, thickness: 2),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: giallo),
      listTileTheme: const ListTileThemeData(iconColor: muted),
    );
  }
}

/// Riquadro squadrato con bordo e ombra piena spostata (come .card nella webapp).
class Riquadro extends StatelessWidget {
  const Riquadro({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.margin = const EdgeInsets.symmetric(vertical: 8), this.accento});
  final Widget child;
  final EdgeInsetsGeometry padding, margin;
  final Color? accento;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: Arcade.card,
        border: Border.all(color: accento ?? Arcade.bordo, width: 2),
        boxShadow: const [BoxShadow(color: Arcade.ombra, offset: Offset(4, 4))],
      ),
      child: child,
    );
  }
}

/// Barra a blocchi (come le barre della webapp): [valore] da 0 a 1.
class BarraABlocchi extends StatelessWidget {
  const BarraABlocchi({super.key, required this.valore, this.blocchi = 10, this.colore = Arcade.giallo, this.altezza = 12});
  final double valore;
  final int blocchi;
  final Color colore;
  final double altezza;

  @override
  Widget build(BuildContext context) {
    final pieni = (valore.clamp(0, 1) * blocchi).round();
    return Row(children: [
      for (var i = 0; i < blocchi; i++)
        Expanded(
          child: Container(
            height: altezza,
            margin: EdgeInsets.only(right: i == blocchi - 1 ? 0 : 2),
            color: i < pieni ? colore : Arcade.card2,
          ),
        ),
    ]);
  }
}
