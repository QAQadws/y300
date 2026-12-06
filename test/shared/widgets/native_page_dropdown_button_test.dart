import 'package:flutter/material.dart';

import '../../test_support/localized_test_app.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:y300/shared/widgets/native_page_dropdown_button.dart';

void main() {
  testWidgets('opens near the current page and lazily builds page rows', (
    tester,
  ) async {
    int? selectedPage;
    await tester.pumpWidget(
      LocalizedTestApp(
        home: Scaffold(
          body: Center(
            child: NativePageDropdownButton(
              buttonKey: const Key('test-page-button'),
              menuKeyPrefix: 'test',
              currentPage: 75,
              lastPage: 100,
              hasMore: true,
              enabled: true,
              label: '第 75 页',
              style: TextButton.styleFrom(),
              onSelected: (page) => selectedPage = page,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('test-page-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('test-page-list')), findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down), findsOneWidget);
    expect(find.text(' / 100'), findsOneWidget);
    expect(
      tester.getCenter(find.byKey(const Key('test-page-menu'))).dx,
      closeTo(
        tester.getCenter(find.byKey(const Key('test-page-button'))).dx,
        1,
      ),
    );
    expect(find.byKey(const Key('test-page-option-75')), findsOneWidget);
    expect(find.byKey(const Key('test-page-option-1')), findsNothing);

    await tester.tap(find.byKey(const Key('test-page-option-78')));
    await tester.pumpAndSettle();

    expect(selectedPage, 78);
    expect(find.byKey(const Key('test-page-list')), findsNothing);
  });

  testWidgets(
    'single-page picker disables button and hides dropdown affordance',
    (tester) async {
      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Center(
              child: NativePageDropdownButton(
                buttonKey: const Key('single-page-button'),
                menuKeyPrefix: 'single',
                currentPage: 1,
                lastPage: 1,
                hasMore: false,
                enabled: true,
                label: '第1页',
                style: TextButton.styleFrom(),
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );

      final button = tester.widget<TextButton>(
        find.descendant(
          of: find.byKey(const Key('single-page-button')),
          matching: find.byType(TextButton),
        ),
      );
      expect(button.onPressed, isNull);
      expect(find.byIcon(Icons.arrow_drop_down), findsNothing);
      expect(find.text(' / 1'), findsNothing);
    },
  );

  testWidgets('long page lists expose jump-to-page dialog with validation', (
    tester,
  ) async {
    int? selectedPage;
    await tester.pumpWidget(
      LocalizedTestApp(
        home: Scaffold(
          body: Center(
            child: NativePageDropdownButton(
              buttonKey: const Key('jump-page-button'),
              menuKeyPrefix: 'jump',
              currentPage: 1,
              lastPage: 100,
              hasMore: true,
              enabled: true,
              label: '第1页',
              style: TextButton.styleFrom(),
              onSelected: (page) => selectedPage = page,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('jump-page-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('jump-jump-page-action')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('jump-jump-page-dialog')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('jump-jump-page-input')),
      '101',
    );
    await tester.tap(find.byKey(const Key('jump-jump-page-confirm')));
    await tester.pumpAndSettle();
    expect(selectedPage, isNull);
    expect(find.byKey(const Key('jump-jump-page-dialog')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('jump-jump-page-input')), '42');
    await tester.tap(find.byKey(const Key('jump-jump-page-confirm')));
    await tester.pumpAndSettle();
    expect(selectedPage, 42);
    expect(find.byKey(const Key('jump-jump-page-dialog')), findsNothing);
  });

  testWidgets('opens upward when anchored near the bottom of the screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      LocalizedTestApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: NativePageDropdownButton(
                buttonKey: const Key('bottom-page-button'),
                menuKeyPrefix: 'bottom',
                currentPage: 2,
                lastPage: 6,
                hasMore: true,
                enabled: true,
                label: '第2页',
                style: TextButton.styleFrom(),
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    final buttonRect = tester.getRect(
      find.byKey(const Key('bottom-page-button')),
    );
    await tester.tap(find.byKey(const Key('bottom-page-button')));
    await tester.pumpAndSettle();

    final menuRect = tester.getRect(find.byKey(const Key('bottom-page-menu')));
    expect(menuRect.bottom, lessThanOrEqualTo(buttonRect.top));
  });

  testWidgets('unknown total only exposes the next known reachable page', (
    tester,
  ) async {
    await tester.pumpWidget(
      LocalizedTestApp(
        home: Scaffold(
          body: Center(
            child: NativePageDropdownButton(
              buttonKey: const Key('unknown-total-page-button'),
              menuKeyPrefix: 'unknown-total',
              currentPage: 4,
              lastPage: null,
              hasMore: true,
              enabled: true,
              label: '第 4 页',
              style: TextButton.styleFrom(),
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('unknown-total-page-button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('unknown-total-page-option-5')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('unknown-total-page-option-6')), findsNothing);
  });

  testWidgets(
    'clamps menu height on short landscape screens without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(600, 320);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        LocalizedTestApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: NativePageDropdownButton(
                  buttonKey: const Key('short-screen-page-button'),
                  menuKeyPrefix: 'short-screen',
                  currentPage: 50,
                  lastPage: 100,
                  hasMore: true,
                  enabled: true,
                  label: '第50页',
                  style: TextButton.styleFrom(),
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('short-screen-page-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('short-screen-page-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ignores menu selection when disabled while menu is open', (
    tester,
  ) async {
    int? selectedPage;
    final enabled = ValueNotifier<bool>(true);
    addTearDown(enabled.dispose);

    await tester.pumpWidget(
      LocalizedTestApp(
        home: Scaffold(
          body: Center(
            child: ValueListenableBuilder<bool>(
              valueListenable: enabled,
              builder: (context, isEnabled, _) => NativePageDropdownButton(
                buttonKey: const Key('guarded-page-button'),
                menuKeyPrefix: 'guarded',
                currentPage: 1,
                lastPage: 5,
                hasMore: true,
                enabled: isEnabled,
                label: '第1页',
                style: TextButton.styleFrom(),
                onSelected: (page) => selectedPage = page,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('guarded-page-button')));
    await tester.pumpAndSettle();
    enabled.value = false;
    await tester.pump();
    await tester.tap(find.byKey(const Key('guarded-page-option-3')));
    await tester.pumpAndSettle();

    expect(selectedPage, isNull);
  });
}
