import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/shared/widgets/delayed_loading_status.dart';

void main() {
  testWidgets('DelayedLoadingView hides child until delay elapses', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: DelayedLoadingView(
          beforeDelay: Text('Before'),
          child: Text('Loading'),
        ),
      ),
    );

    expect(find.text('Before'), findsOneWidget);
    expect(find.text('Loading'), findsNothing);

    await tester.pump(const Duration(milliseconds: 179));
    expect(find.text('Loading'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Loading'), findsOneWidget);
    expect(find.text('Before'), findsNothing);
  });

  testWidgets('DelayedLoadingStatus displays label after default delay', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: DelayedLoadingStatus(label: 'Fetching')),
    );

    expect(find.text('Fetching'), findsNothing);

    await tester.pump(DelayedLoadingStatus.defaultDelay);
    expect(find.text('Fetching'), findsOneWidget);
  });
}
