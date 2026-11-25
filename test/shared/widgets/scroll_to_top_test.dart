import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/shared/widgets/scroll_to_top.dart';

void main() {
  testWidgets('scrolls visible vertical scrollable to top smoothly', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final scopeKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KeyedSubtree(
            key: scopeKey,
            child: ListView.builder(
              controller: controller,
              itemCount: 50,
              itemBuilder: (_, index) =>
                  SizedBox(height: 60, child: Text('Item $index')),
            ),
          ),
        ),
      ),
    );

    controller.jumpTo(400);
    await tester.pump();
    expect(controller.offset, 400);

    expect(scrollVisibleVerticalToTop(scopeKey.currentContext!), isTrue);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
  });

  testWidgets('ignores offscreen tabs and horizontal scrollables', (
    tester,
  ) async {
    final horizontalController = ScrollController();
    final tab1Controller = ScrollController();
    final tab2Controller = ScrollController();
    addTearDown(horizontalController.dispose);
    addTearDown(tab1Controller.dispose);
    addTearDown(tab2Controller.dispose);
    final scopeKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        home: DefaultTabController(
          length: 2,
          child: Scaffold(
            body: KeyedSubtree(
              key: scopeKey,
              child: Column(
                children: [
                  SizedBox(
                    height: 48,
                    child: ListView.builder(
                      controller: horizontalController,
                      scrollDirection: Axis.horizontal,
                      itemCount: 20,
                      itemBuilder: (_, i) =>
                          SizedBox(width: 80, child: Text('$i')),
                    ),
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        ListView.builder(
                          controller: tab1Controller,
                          itemCount: 40,
                          itemBuilder: (_, i) =>
                              SizedBox(height: 60, child: Text('A$i')),
                        ),
                        ListView.builder(
                          controller: tab2Controller,
                          itemCount: 40,
                          itemBuilder: (_, i) =>
                              SizedBox(height: 60, child: Text('B$i')),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    horizontalController.jumpTo(120);
    tab1Controller.jumpTo(300);
    await tester.pump();

    expect(scrollVisibleVerticalToTop(scopeKey.currentContext!), isTrue);
    await tester.pumpAndSettle();

    expect(tab1Controller.offset, 0);
    expect(horizontalController.offset, 120);
  });

  testWidgets('jumps immediately when disableAnimations is enabled', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final scopeKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: KeyedSubtree(
              key: scopeKey,
              child: ListView.builder(
                controller: controller,
                itemCount: 50,
                itemBuilder: (_, index) =>
                    SizedBox(height: 60, child: Text('Item $index')),
              ),
            ),
          ),
        ),
      ),
    );

    controller.jumpTo(300);
    await tester.pump();

    expect(scrollVisibleVerticalToTop(scopeKey.currentContext!), isTrue);
    expect(controller.offset, 0);
  });

  testWidgets('AppBarScrollToTopTitle scrolls enclosing Scaffold list to top', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            title: const AppBarScrollToTopTitle(child: Text('Board Title')),
          ),
          body: ListView.builder(
            controller: controller,
            itemCount: 50,
            itemBuilder: (_, index) =>
                SizedBox(height: 60, child: Text('Row $index')),
          ),
        ),
      ),
    );

    controller.jumpTo(500);
    await tester.pump();
    expect(controller.offset, 500);

    await tester.tap(find.text('Board Title'));
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
  });
}
