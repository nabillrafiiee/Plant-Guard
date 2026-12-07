import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plant_guard/ui/widgets.dart';

/// Like a tab in the app: the page lives in its own nested Navigator,
/// while the dialog opens on the root Navigator.
Widget _tabWithButton(void Function(bool) onResult) => MaterialApp(
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => onResult(await confirmDialog(
                  context,
                  title: 'Log out?',
                  message: 'Sure?',
                  confirmLabel: 'Log out',
                )),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  for (final (button, expected) in [('Log out', true), ('Cancel', false)]) {
    testWidgets('tapping $button closes only the dialog and returns $expected', (tester) async {
      bool? result;
      await tester.pumpWidget(_tabWithButton((r) => result = r));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, button));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(result, expected);
      expect(find.text('Open'), findsOneWidget, reason: 'the page behind the dialog must stay');
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
}
