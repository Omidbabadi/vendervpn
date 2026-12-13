import 'package:flutter/material.dart';
import 'package:vendervpn/core/res/styles/pallet.dart';

extension ContextExt on BuildContext {
  ThemeData get theme => Theme.of(this);

  /// The app's colour tokens. Falls back to the light/dark seed when the
  /// theme has no [Pallet] (e.g. a bare widget test).
  Pallet get pallet {
    final themeData = Theme.of(this);
    return themeData.extension<Pallet>() ??
        (themeData.brightness == Brightness.dark ? Pallet.dark : Pallet.light);
  }

  TextTheme get textTheme => Theme.of(this).textTheme;

  MediaQueryData get mediaQuery => MediaQuery.of(this);

  Size get size => MediaQuery.of(this).size;

  double get height => MediaQuery.of(this).size.height;

  double get width => MediaQuery.of(this).size.width;

  Brightness get brightness => MediaQuery.of(this).platformBrightness;

  /// Subscribes to [Theme.of] so any widget reading [isDarkMode] (or
  /// [Colours] helpers backed by it) automatically rebuilds on theme changes,
  /// including `const` subtrees that do not watch `currentThemeProvider`.
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
}