import 'package:docket/features/dashboard/application/nav_labels_provider.dart';
import 'package:docket/features/dashboard/presentation/settings/settings_rows.dart';
import 'package:docket/features/dashboard/presentation/settings_screen.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('flipping one switch rebuilds only its own row', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const storage = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      storage,
      (_) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        storage,
        null,
      ),
    );
    tester.view.physicalSize = const Size(1200, 4800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SettingsScreen())),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final row = find.widgetWithText(SettingsToggleRow, 'Labels');
    final rebuilt = <Widget>[];
    debugOnRebuildDirtyWidget = (element, _) => rebuilt.add(element.widget);
    try {
      await tester.tap(
        find.descendant(of: row, matching: find.byType(CupertinoSwitch)),
      );
      await tester.pump();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }

    final container = ProviderScope.containerOf(tester.element(row));
    expect(container.read(showNavLabelsProvider), isFalse);
    expect(rebuilt.whereType<SettingsScreen>(), isEmpty);
    expect(rebuilt.whereType<SettingsSection>(), isEmpty);
    expect(rebuilt.whereType<SettingsToggleRow>().map((r) => r.title), [
      'Labels',
    ]);
  });
}
