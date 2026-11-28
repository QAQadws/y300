import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:y300/shared/widgets/network_content_reveal.dart';

void main() {
  double currentOpacity(WidgetTester tester) {
    final transition = tester.widget<FadeTransition>(
      find.descendant(
        of: find.byType(NetworkContentReveal),
        matching: find.byType(FadeTransition),
      ),
    );
    return transition.opacity.value;
  }

  testWidgets('reveals immediately when content is already available', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          isLoading: false,
          hasContent: true,
          child: Text('Ready'),
        ),
      ),
    );

    expect(find.text('Ready'), findsOneWidget);
    expect(currentOpacity(tester), 1.0);
  });

  testWidgets('fades in fast network loads by default even under threshold', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          isLoading: true,
          hasContent: false,
          child: Text('Loading'),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 60));

    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          isLoading: false,
          hasContent: true,
          child: Text('Loaded'),
        ),
      ),
    );

    expect(currentOpacity(tester), 0.0);

    await tester.pump(const Duration(milliseconds: 75));
    expect(currentOpacity(tester), greaterThan(0.0));
    expect(currentOpacity(tester), lessThan(1.0));

    await tester.pumpAndSettle();
    expect(currentOpacity(tester), 1.0);
  });

  testWidgets(
    'skips fade for fast cached loads when preferFadeIn is false and fades past 180ms',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: NetworkContentReveal(
            identity: 'fast-cache',
            isLoading: true,
            hasContent: false,
            preferFadeIn: false,
            child: Text('Loading'),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 120));

      await tester.pumpWidget(
        const MaterialApp(
          home: NetworkContentReveal(
            identity: 'fast-cache',
            isLoading: false,
            hasContent: true,
            preferFadeIn: false,
            child: Text('Loaded'),
          ),
        ),
      );

      expect(currentOpacity(tester), 1.0);

      // Slow cached read reaching DelayedLoadingView.defaultDelay (180ms) fades in.
      await tester.pumpWidget(
        const MaterialApp(
          home: NetworkContentReveal(
            identity: 'slow-cache',
            isLoading: true,
            hasContent: false,
            preferFadeIn: false,
            child: Text('Loading Slow'),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 180));

      await tester.pumpWidget(
        const MaterialApp(
          home: NetworkContentReveal(
            identity: 'slow-cache',
            isLoading: false,
            hasContent: true,
            preferFadeIn: false,
            child: Text('Loaded Slow'),
          ),
        ),
      );

      expect(currentOpacity(tester), 0.0);
      await tester.pumpAndSettle();
      expect(currentOpacity(tester), 1.0);
    },
  );

  testWidgets('fades in once when load exceeds fast-read threshold', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          isLoading: true,
          hasContent: false,
          child: Text('Loading'),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 350));

    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          isLoading: false,
          hasContent: true,
          child: Text('Loaded'),
        ),
      ),
    );

    expect(currentOpacity(tester), 0.0);

    await tester.pump(const Duration(milliseconds: 75));
    expect(currentOpacity(tester), greaterThan(0.0));
    expect(currentOpacity(tester), lessThan(1.0));

    await tester.pumpAndSettle();
    expect(currentOpacity(tester), 1.0);

    // Same-identity refresh must not replay the fade.
    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          isLoading: true,
          hasContent: true,
          child: Text('Loaded'),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          isLoading: false,
          hasContent: true,
          child: Text('Refreshed'),
        ),
      ),
    );
    expect(currentOpacity(tester), 1.0);
  });

  testWidgets('respects disableAnimations', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: NetworkContentReveal(
            isLoading: true,
            hasContent: false,
            child: Text('Loading'),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 400));

    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: NetworkContentReveal(
            isLoading: false,
            hasContent: true,
            child: Text('Loaded'),
          ),
        ),
      ),
    );

    expect(currentOpacity(tester), 1.0);
  });

  testWidgets('resets when identity changes to a new loading target', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          identity: 'a',
          isLoading: false,
          hasContent: true,
          child: Text('A'),
        ),
      ),
    );
    expect(currentOpacity(tester), 1.0);

    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          identity: 'b',
          isLoading: true,
          hasContent: false,
          child: Text('Loading B'),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    await tester.pumpWidget(
      const MaterialApp(
        home: NetworkContentReveal(
          identity: 'b',
          isLoading: false,
          hasContent: true,
          child: Text('B'),
        ),
      ),
    );
    expect(currentOpacity(tester), 0.0);

    await tester.pumpAndSettle();
    expect(currentOpacity(tester), 1.0);
  });
}
