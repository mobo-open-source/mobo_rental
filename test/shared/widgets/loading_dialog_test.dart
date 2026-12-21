import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/shared/widgets/dialogs/loading_dialog.dart';

/// A form with a field and a button that opens the dialog, standing in for any
/// create/update screen: [edits] counts what reaches the field behind it.
class _Harness extends StatefulWidget {
  const _Harness({required this.onOpen});

  final void Function(BuildContext context) onOpen;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Form')),
      body: Column(
        children: [
          TextField(key: const Key('field'), controller: controller),
          Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => widget.onOpen(ctx),
              child: const Text('Save'),
            ),
          ),
        ],
      ),
    );
  }
}

/// pumpAndSettle cannot be used while the dialog is up (its loader animates
/// forever), and a route removed by a pop only leaves the tree on the frame
/// *after* its exit animation ends — so a single pump proves nothing about a
/// dismissal that did or did not happen.
Future<void> flush(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  late LoadingDialogHandle handle;

  Future<void> pumpForm(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Harness(
          onOpen: (context) =>
              handle = LoadingDialog.show(context, message: 'Saving...'),
        ),
      ),
    );
    await tester.tap(find.text('Save'));
    await flush(tester);
  }

  testWidgets('shows the message', (tester) async {
    await pumpForm(tester);
    expect(find.text('Saving...'), findsOneWidget);
    handle.close();
    await tester.pumpAndSettle();
  });

  testWidgets('taps outside the card do not reach the form behind it', (
    tester,
  ) async {
    await pumpForm(tester);

    // The field sits under the barrier: tapping it must not focus it.
    await tester.tap(find.byKey(const Key('field')), warnIfMissed: false);
    await tester.pump();
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    expect(editable.widget.focusNode.hasFocus, isFalse);

    // Nor does tapping the barrier dismiss the dialog.
    await tester.tapAt(const Offset(5, 5));
    await flush(tester);
    expect(find.text('Saving...'), findsOneWidget);

    handle.close();
    await tester.pumpAndSettle();
  });

  testWidgets('the system back button does not dismiss it', (tester) async {
    await pumpForm(tester);

    await tester.binding.handlePopRoute();
    await flush(tester);

    expect(find.text('Saving...'), findsOneWidget);
    expect(find.text('Form'), findsOneWidget);

    handle.close();
    await tester.pumpAndSettle();
  });

  testWidgets('close() removes the dialog and leaves the screen in place', (
    tester,
  ) async {
    await pumpForm(tester);

    handle.close();
    await tester.pumpAndSettle();

    expect(find.text('Saving...'), findsNothing);
    expect(find.text('Form'), findsOneWidget);
  });

  testWidgets('close() twice does not pop the screen underneath', (
    tester,
  ) async {
    await pumpForm(tester);

    handle.close();
    handle.close();
    await tester.pumpAndSettle();

    expect(find.text('Form'), findsOneWidget);
  });

  testWidgets('close() still removes it when something is pushed on top', (
    tester,
  ) async {
    await pumpForm(tester);

    // e.g. an error dialog raised from inside the save.
    final navigator = Navigator.of(
      tester.element(find.text('Saving...')),
      rootNavigator: true,
    );
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const Text('On top')),
    );
    await tester.pumpAndSettle();

    handle.close();
    await tester.pumpAndSettle();

    // The route on top is untouched; only the loading dialog went.
    expect(find.text('On top'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Saving...'), findsNothing);
    expect(find.text('Form'), findsOneWidget);
  });
  testWidgets(
    'close() then pop leaves the screen below, not a half-closed dialog',
    (tester) async {
      // The shape of every save: the form is a pushed page, the dialog closes
      // when the write returns, and the success path pops the page right away.
      late BuildContext pageContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (home) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(home).push(
                  MaterialPageRoute<void>(
                    builder: (page) {
                      pageContext = page;
                      return const Scaffold(body: Text('Page'));
                    },
                  ),
                ),
                child: const Text('Home'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();

      final loading = LoadingDialog.show(pageContext, message: 'Saving...');
      await flush(tester);
      expect(find.text('Saving...'), findsOneWidget);

      loading.close();
      Navigator.of(pageContext).pop();
      await tester.pumpAndSettle();

      expect(find.text('Saving...'), findsNothing);
      expect(find.text('Page'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
    },
  );
}
