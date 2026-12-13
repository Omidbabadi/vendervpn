import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vendervpn/core/extensions/context_ext.dart';
import 'package:vendervpn/core/res/styles/app_theme.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/res/styles/pallet.dart';

class _ConstThemedCard extends StatelessWidget {
  const _ConstThemedCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('themed_card'),
      color: Colours.cardSurface(context),
      child: Text(
        context.isDarkMode ? 'dark' : 'light',
        key: const Key('themed_text'),
        style: TextStyle(color: Colours.classicAdabtiveTextColor(context)),
      ),
    );
  }
}

void main() {
  testWidgets(
    'const widgets using Colours and context.isDarkMode rebuild immediately on ThemeMode change',
    (tester) async {
      final mode = ValueNotifier<ThemeMode>(ThemeMode.dark);
      addTearDown(mode.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: mode,
          builder: (_, themeMode, child) {
            return MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: themeMode,
              home: Scaffold(body: child),
            );
          },
          child: const _ConstThemedCard(),
        ),
      );

      Container card() => tester.widget<Container>(find.byKey(const Key('themed_card')));
      Text label() => tester.widget<Text>(find.byKey(const Key('themed_text')));

      expect(card().color, Pallet.dark.cardSurface);
      expect(label().data, 'dark');
      expect(label().style?.color, Pallet.dark.textPrimary);

      mode.value = ThemeMode.light;
      await tester.pumpAndSettle();

      expect(card().color, Pallet.light.cardSurface);
      expect(label().data, 'light');
      expect(label().style?.color, Pallet.light.textPrimary);

      mode.value = ThemeMode.dark;
      await tester.pumpAndSettle();

      expect(card().color, Pallet.dark.cardSurface);
      expect(label().data, 'dark');
      expect(label().style?.color, Pallet.dark.textPrimary);
    },
  );
}
