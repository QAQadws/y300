import 'dart:async';

import 'package:continuous_image_geometry/continuous_image_geometry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/domain/services/forum_image_precache_service.dart';
import 'package:y300/features/reader_shared/domain/continuous_image/continuous_image.dart';
import 'package:y300/features/reader_shared/presentation/continuous_image/continuous_image_reader_view.dart';
import 'package:y300/features/reader_shared/presentation/engine/engine.dart';
import 'package:y300/features/reader_shared/presentation/reader_preferences/reader_preferences_provider.dart';
import 'package:y300/features/reader_shared/presentation/services/reader_image_session_store.dart';

import '../../../../test_support/localized_test_app.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'reader_pref_mode': 'vertical',
      'reader_pref_page_spacing': 0.0,
    });
  });

  testWidgets('same-frame extent changes accumulate above the viewport', (
    tester,
  ) async {
    final active = ValueNotifier(_Capability());
    addTearDown(active.dispose);
    await tester.pumpWidget(_host(active));
    await tester.pumpAndSettle();
    final scroll = _scroll(tester)..jumpTo(2600);
    await tester.pumpAndSettle();
    final view = tester.widget<ContinuousImageReaderView>(
      find.byType(ContinuousImageReaderView),
    );
    view.onExtentResolved(_extent('first', 800));
    view.onExtentResolved(_extent('first', 800, index: 1));
    active.value = _Capability(knownHeights: const {0: 125, 1: 150});
    view.onExtentResolved(_extent('first', 1000));
    view.onExtentResolved(_extent('first', 1200, index: 1));
    await tester.pumpAndSettle();
    expect(scroll.offset, closeTo(3200, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'frame-delayed compensation preserves movement since measurement',
    (tester) async {
      final active = ValueNotifier(_Capability());
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active));
      await tester.pumpAndSettle();
      final scroll = _scroll(tester)..jumpTo(2000);
      await tester.pumpAndSettle();
      final view = tester.widget<ContinuousImageReaderView>(
        find.byType(ContinuousImageReaderView),
      );
      view.onExtentResolved(_extent('first', 800));
      active.value = _Capability(knownHeights: const {0: 125});
      view.onExtentResolved(_extent('first', 1000));
      scroll.jumpTo(2300);
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(2500, 0.5));
      expect(tester.takeException(), isNull);
    },
  );

  for (final imageCount in [1, 2, 20]) {
    for (final fromTail in [false, true]) {
      testWidgets(
        'owner switch from ${fromTail ? 'tail' : 'images'} starts $imageCount images at the top',
        (tester) async {
          final first = _Capability(tail: _Tail());
          final active = ValueNotifier(first);
          addTearDown(active.dispose);
          await tester.pumpWidget(_host(active));
          await tester.pumpAndSettle();
          final oldScroll = _scroll(tester);
          oldScroll.jumpTo(fromTail ? 5300 : 1600);
          await tester.pumpAndSettle();
          expect(oldScroll.offset, greaterThan(0));
          final staleView = tester.widget<ContinuousImageReaderView>(
            find.byType(ContinuousImageReaderView),
          );
          final staleDimensions = first.dimensions[0]!;

          final next = _Capability(owner: 'next', count: imageCount);
          active.value = next;
          await tester.pumpAndSettle();
          expect(identical(_scroll(tester), oldScroll), isFalse);
          expect(_scroll(tester).keepScrollOffset, isFalse);
          expect(_scroll(tester).offset, 0);
          expect(next.visible, [0]);
          expect(next.progress, isEmpty);
          expect(
            tester.getTopLeft(find.byKey(const Key('image-next-0'))).dy,
            0,
          );

          // Delayed layout/decode notifications from an unmounted owner must
          // not resize the new slots or enqueue compensation on its controller.
          staleDimensions(const Size(100, 500));
          staleView.onExtentResolved(_extent(first.owner, 5000));
          await tester.pumpAndSettle();
          expect(_scroll(tester).offset, 0);
          expect(
            tester.getSize(find.byKey(const Key('image-next-0'))).height,
            800,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'one layout combines page spacing and decoded height without double compensation',
    (tester) async {
      final active = ValueNotifier(_Capability());
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active));
      await tester.pumpAndSettle();
      final scroll = _scroll(tester)..jumpTo(1500);
      await tester.pumpAndSettle();
      final before = tester
          .getTopLeft(find.byKey(const Key('image-first-1')))
          .dy;
      final view = tester.widget<ContinuousImageReaderView>(
        find.byType(ContinuousImageReaderView),
      );
      view.onExtentResolved(_extent('first', 800));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ImageReaderEngine)),
      );
      active.value = _Capability(knownHeights: const {0: 125});
      await container
          .read(readerPreferencesControllerProvider.notifier)
          .setPageSpacing(24);
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(1724, 0.5));
      expect(
        tester.getTopLeft(find.byKey(const Key('image-first-1'))).dy,
        closeTo(before, 0.5),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final sameOwner in [false, true]) {
    testWidgets(
      'queued extent correction retires on ${sameOwner ? 'revision' : 'owner'} replacement',
      (tester) async {
        final active = ValueNotifier(_Capability());
        addTearDown(active.dispose);
        await tester.pumpWidget(_host(active));
        await tester.pumpAndSettle();
        _scroll(tester).jumpTo(1500);
        await tester.pumpAndSettle();
        final view = tester.widget<ContinuousImageReaderView>(
          find.byType(ContinuousImageReaderView),
        );
        view.onExtentResolved(_extent('first', 800));
        view.onExtentResolved(_extent('first', 1000));
        active.value = _Capability(
          owner: sameOwner ? 'first' : 'next',
          revision: 1,
        );
        await tester.pumpAndSettle();
        expect(_scroll(tester).offset, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'same-owner refresh restores its index using the new controller',
    (tester) async {
      final first = _Capability();
      final active = ValueNotifier(first);
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active));
      await tester.pumpAndSettle();
      final oldView = tester.widget<ContinuousImageReaderView>(
        find.byType(ContinuousImageReaderView),
      );
      final staleDimensions = first.dimensions[0]!;
      _scroll(tester).jumpTo(900);
      await tester.pumpAndSettle();
      final oldScroll = _scroll(tester);
      active.value = _Capability(revision: 1, initialIndex: 4);
      await tester.pumpAndSettle();
      final scroll = _scroll(tester);
      expect(identical(scroll, oldScroll), isFalse);
      expect(scroll.offset, closeTo(3200, 0.5));
      // The existing progress policy includes the image ending exactly at
      // the viewport start; the requested image itself is aligned at the top.
      expect(active.value.visible, [3]);
      expect(tester.getTopLeft(find.byKey(const Key('image-first-4'))).dy, 0);

      staleDimensions(const Size(100, 500));
      oldView.onExtentResolved(_extent(first.owner, 5000));
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(3200, 0.5));

      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      active.value = _Capability(revision: 1, initialIndex: 4);
      await tester.pumpAndSettle();
      expect(identical(_scroll(tester), scroll), isTrue);
      expect(
        scroll.offset,
        0,
        reason: 'A normal rebuild must not restore again.',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a saved offset belongs only to its opening session', (
    tester,
  ) async {
    final active = ValueNotifier(_Capability(offset: 1250, initialIndex: 1));
    addTearDown(active.dispose);
    await tester.pumpWidget(_host(active));
    await tester.pumpAndSettle();
    expect(_scroll(tester).offset, 1250);
    active.value = _Capability(owner: 'next', offset: 0);
    await tester.pumpAndSettle();
    expect(_scroll(tester).offset, 0);
    expect(active.value.visible, [0]);
  });

  testWidgets(
    'same-owner refresh ignores old decode and image retry callbacks',
    (tester) async {
      final service = _ControlledPrecache();
      final first = _Capability(count: 1);
      final active = ValueNotifier(first);
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active, precache: service));
      await tester.pumpAndSettle();
      final oldBinding = first.bindings[0]!;
      final oldRetry = first.retries[0]!;
      expect(service.pending, hasLength(1));

      final refreshed = _Capability(revision: 1, count: 1);
      active.value = refreshed;
      await tester.pumpAndSettle();
      final currentBinding = refreshed.bindings[0]!;
      expect(currentBinding.value.generation, oldBinding.value.generation + 1);
      expect(service.pending, hasLength(2));
      service.pending.first.complete(
        const ForumImagePrecacheResult(
          success: true,
          decoded: true,
          localPath: '/cache/retired.jpg',
        ),
      );
      oldRetry();
      expect(
        oldBinding.promoteLocalPath('/cache/retired-display.jpg'),
        isFalse,
      );
      await tester.pump();
      expect(currentBinding.value.status, ReaderImageSessionStatus.idle);
      expect(currentBinding.value.localPath, isNull);
      expect(refreshed.retryCalls, 0);
      expect(service.pending, hasLength(2));

      service.pending.last.complete(
        const ForumImagePrecacheResult(
          success: true,
          decoded: true,
          localPath: '/cache/current.jpg',
        ),
      );
      await tester.pump();
      expect(currentBinding.value.status, ReaderImageSessionStatus.decoded);
      expect(currentBinding.value.localPath, '/cache/current.jpg');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'exit retires dimensions, extent, decode and image retry callbacks',
    (tester) async {
      final service = _ControlledPrecache();
      final first = _Capability(count: 1);
      final active = ValueNotifier(first);
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active, precache: service));
      await tester.pumpAndSettle();
      final staleView = tester.widget<ContinuousImageReaderView>(
        find.byType(ContinuousImageReaderView),
      );
      final oldDimensions = first.dimensions[0]!;
      final oldBinding = first.bindings[0]!;
      final oldRetry = first.retries[0]!;
      expect(service.pending, hasLength(1));

      await tester.pumpWidget(const SizedBox.shrink());
      expect(first.exitCalls, 1);
      oldDimensions(const Size(100, 500));
      staleView.onExtentResolved(_extent(first.owner, 5000));
      oldRetry();
      expect(
        oldBinding.promoteLocalPath('/cache/retired-display.jpg'),
        isFalse,
      );
      service.pending.single.complete(
        const ForumImagePrecacheResult(
          success: true,
          decoded: true,
          localPath: '/cache/retired.jpg',
        ),
      );
      await tester.pump();
      expect(first.retryCalls, 0);
      expect(first.exitCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'replacing an owner during an initial seek cancels old corrections',
    (tester) async {
      final active = ValueNotifier(_Capability(count: 30, initialIndex: 25));
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active));
      await tester.pump();
      active.value = _Capability(owner: 'next');
      await tester.pumpAndSettle();
      expect(_scroll(tester).offset, 0);
      expect(active.value.visible, [0]);
      expect(active.value.progress, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final tailHeight in [80.0, 3000.0]) {
    for (final safeBottom in [0.0, 34.0]) {
      for (final hasNext in [false, true]) {
        testWidgets(
          'tail $tailHeight, safe inset $safeBottom, next $hasNext reserves actions only at the end',
          (tester) async {
            final tail = _Tail(
              height: tailHeight,
              barHeight: safeBottom == 0 ? 64 : 112,
            );
            final active = ValueNotifier(
              _Capability(tail: tail, hasNext: hasNext),
            );
            addTearDown(active.dispose);
            await tester.pumpWidget(_host(active, safeBottom: safeBottom));
            await tester.pumpAndSettle();
            final scroll = _scroll(tester);
            // Lazy extent estimates settle after the final rows are built.
            for (var i = 0; i < 3; i++) {
              scroll.jumpTo(scroll.position.maxScrollExtent);
              await tester.pumpAndSettle();
            }
            final tailRect = tester.getRect(
              find.byKey(const Key('tail-content')),
            );
            final end = hasNext
                ? tester.getRect(find.byKey(const Key('next-content')))
                : tailRect;
            if (hasNext) {
              expect(end.top - tailRect.bottom, closeTo(0, 0.5));
            }
            final bar = tester.getRect(find.byKey(const Key('action-bar')));
            expect(bar.height, tail.barHeight + safeBottom);
            expect(end.bottom, closeTo(bar.top, 0.5));
            expect(tail.visibility.last, isTrue);
            tail.visibility.clear();
            scroll.jumpTo(scroll.offset - 10);
            await tester.pumpAndSettle();
            scroll.jumpTo(scroll.position.maxScrollExtent);
            await tester.pumpAndSettle();
            expect(tail.visibility.where((visible) => !visible), isEmpty);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets(
    'manual retry sets retrying state immediately, blocks duplicate calls, and settles on failure/success',
    (tester) async {
      final service = _ControlledPrecache();
      final capability = _Capability(count: 1)
        ..beforeRetryGate = Completer<void>();
      final active = ValueNotifier(capability);
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active, precache: service));
      await tester.pumpAndSettle();

      final binding = capability.bindings[0]!;
      // Complete initial preload as failed.
      service.pending.first.complete(
        const ForumImagePrecacheResult(success: false, failureReason: 'net'),
      );
      await tester.pump();
      expect(binding.value.status, ReaderImageSessionStatus.failed);

      // Trigger manual retry twice while beforeImageRetry is in flight.
      capability.retries[0]!();
      capability.retries[0]!();
      await tester.pump();

      expect(capability.retryCalls, 1);
      expect(binding.value.status, ReaderImageSessionStatus.retrying);
      expect(binding.value.retryToken, 1);
      expect(service.pending, hasLength(1));

      // Unblock beforeImageRetry -> prepareOne starts.
      capability.beforeRetryGate!.complete();
      await tester.pump();
      expect(service.pending, hasLength(2));

      // Fail this retry -> returns cleanly to failed state.
      service.pending.last.complete(
        const ForumImagePrecacheResult(success: false, failureReason: 'net'),
      );
      await tester.pump();
      expect(binding.value.status, ReaderImageSessionStatus.failed);
      expect(binding.value.isDisplayFailed, isTrue);

      // Retry again -> succeeds and promotes local path.
      capability.beforeRetryGate = null;
      capability.retries[0]!();
      await tester.pump();
      expect(capability.retryCalls, 2);
      expect(binding.value.status, ReaderImageSessionStatus.retrying);
      expect(binding.value.retryToken, 2);

      service.pending.last.complete(
        const ForumImagePrecacheResult(
          success: true,
          decoded: true,
          cacheKey: 'first-0',
          localPath: '/cache/first-0.jpg',
        ),
      );
      await tester.pump();
      expect(binding.value.status, ReaderImageSessionStatus.decoded);
      expect(binding.value.localPath, '/cache/first-0.jpg');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'app background pauses preloads and foreground resume recovers failed nearby images',
    (tester) async {
      final service = _ControlledPrecache();
      final capability = _Capability(count: 6);
      final active = ValueNotifier(capability);
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active, precache: service));
      await tester.pumpAndSettle();

      // Fail initial window preloads.
      while (service.pending.any((c) => !c.isCompleted)) {
        for (final completer in List.of(service.pending)) {
          if (!completer.isCompleted) {
            completer.complete(
              const ForumImagePrecacheResult(
                success: false,
                failureReason: 'offline',
              ),
            );
          }
        }
        await tester.pump();
      }
      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.failed,
      );
      expect(
        capability.bindings[1]!.value.status,
        ReaderImageSessionStatus.failed,
      );
      final callsBeforeLifecycle = capability.retryCalls;

      // Transient inactive -> resumed without backgrounding does not recover.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(capability.pausedCalls, 0);
      expect(capability.retryCalls, callsBeforeLifecycle);

      // Real background pause -> notify capability, then resume recovers failed
      // images in the active window.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(capability.pausedCalls, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(capability.retryCalls, greaterThan(callsBeforeLifecycle));
      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.retrying,
      );
      expect(
        capability.bindings[1]!.value.status,
        ReaderImageSessionStatus.retrying,
      );

      // Resolve recovered images.
      for (var i = 0; i < service.pending.length; i++) {
        final completer = service.pending[i];
        if (!completer.isCompleted) {
          final spec = service.specs[i];
          completer.complete(
            ForumImagePrecacheResult(
              success: true,
              decoded: true,
              cacheKey: spec.cacheKey,
              localPath: '/cache/${spec.cacheKey}.jpg',
            ),
          );
        }
      }
      await tester.pump();
      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.decoded,
      );
      expect(
        capability.bindings[1]!.value.status,
        ReaderImageSessionStatus.decoded,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'successful manual retry cascades recovery to other failed images in the active window',
    (tester) async {
      final service = _ControlledPrecache();
      final capability = _Capability(count: 6);
      final active = ValueNotifier(capability);
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active, precache: service));
      await tester.pumpAndSettle();

      // Fail all initial preloads in window [0..3].
      while (service.pending.any((c) => !c.isCompleted)) {
        for (final completer in List.of(service.pending)) {
          if (!completer.isCompleted) {
            completer.complete(
              const ForumImagePrecacheResult(
                success: false,
                failureReason: 'waf',
              ),
            );
          }
        }
        await tester.pump();
      }
      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.failed,
      );
      expect(
        capability.bindings[1]!.value.status,
        ReaderImageSessionStatus.failed,
      );

      // User taps retry only on image 0.
      capability.retries[0]!();
      await tester.pump();
      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.retrying,
      );
      expect(
        capability.bindings[1]!.value.status,
        ReaderImageSessionStatus.failed,
      );

      // Complete image 0 retry as success -> nearby failed images automatically start retrying.
      final idx0 = service.pending.length - 1;
      service.pending[idx0].complete(
        const ForumImagePrecacheResult(
          success: true,
          decoded: true,
          cacheKey: 'first-0',
          localPath: '/cache/first-0.jpg',
        ),
      );
      await tester.pump();

      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.decoded,
      );
      expect(
        capability.bindings[1]!.value.status,
        ReaderImageSessionStatus.retrying,
      );

      // Complete cascaded retries -> image 1 also recovers without a second tap.
      while (service.pending.any((c) => !c.isCompleted)) {
        for (var i = 0; i < service.pending.length; i++) {
          final completer = service.pending[i];
          if (!completer.isCompleted) {
            final spec = service.specs[i];
            completer.complete(
              ForumImagePrecacheResult(
                success: true,
                decoded: true,
                cacheKey: spec.cacheKey,
                localPath: '/cache/${spec.cacheKey}.jpg',
              ),
            );
          }
        }
        await tester.pump();
      }
      expect(
        capability.bindings[1]!.value.status,
        ReaderImageSessionStatus.decoded,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'background resume defers recovery while reader route is covered and runs when returned',
    (tester) async {
      final service = _ControlledPrecache();
      final capability = _Capability(count: 3);
      final active = ValueNotifier(capability);
      addTearDown(active.dispose);
      await tester.pumpWidget(_host(active, precache: service));
      await tester.pumpAndSettle();

      while (service.pending.any((c) => !c.isCompleted)) {
        for (final completer in List.of(service.pending)) {
          if (!completer.isCompleted) {
            completer.complete(
              const ForumImagePrecacheResult(
                success: false,
                failureReason: 'offline',
              ),
            );
          }
        }
        await tester.pump();
      }
      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.failed,
      );

      // Push another route on top of the reader (e.g. opening source thread).
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('source-thread')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final callsBeforeBackground = capability.retryCalls;

      // App goes to background and resumes while reader is covered.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // Hidden reader route must not fire recovery work in the background.
      expect(capability.retryCalls, callsBeforeBackground);
      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.failed,
      );

      // Returning to the reader route executes the deferred recovery.
      navigator.pop();
      await tester.pumpAndSettle();
      expect(capability.retryCalls, greaterThan(callsBeforeBackground));
      expect(
        capability.bindings[0]!.value.status,
        ReaderImageSessionStatus.retrying,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

ScrollController _scroll(WidgetTester tester) =>
    tester.widget<ListView>(find.byKey(const Key('session-list'))).controller!;

ContinuousImageExtent _extent(String owner, double height, {int index = 0}) =>
    ContinuousImageExtent(
      ownerId: owner,
      itemId: '$owner-$index',
      index: index,
      mainAxisExtent: height,
      crossAxisExtent: 800,
      aspectRatio: 800 / height,
      dimensionSource: ContinuousImageDimensionSource.decodedImage,
      measuredAt: DateTime(2026),
    );

Widget _host(
  ValueNotifier<_Capability> active, {
  double safeBottom = 0,
  ForumImagePrecacheService? precache,
}) => ProviderScope(
  overrides: [
    forumImagePrecacheServiceProvider.overrideWithValue(
      precache ?? _Precache(),
    ),
  ],
  child: LocalizedTestApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(800, 600),
        padding: EdgeInsets.only(bottom: safeBottom),
      ),
      child: PageStorage(
        bucket: PageStorageBucket(),
        child: Consumer(
          builder: (context, ref, child) {
            if (ref.watch(readerPreferencesControllerProvider).value == null) {
              return const SizedBox.shrink();
            }
            return ValueListenableBuilder<_Capability>(
              valueListenable: active,
              builder: (context, capability, child) => ImageReaderEngine(
                capability: capability,
                listKey: const Key('session-list'),
              ),
            );
          },
        ),
      ),
    ),
  ),
);

class _Capability extends ReaderCapability {
  _Capability({
    this.owner = 'first',
    this.revision = 0,
    this.count = 6,
    this.initialIndex = 0,
    this.offset,
    this.tail,
    this.hasNext = false,
    this.knownHeights = const {},
  });
  final String owner;
  final int revision;
  final int count;
  final int initialIndex;
  final double? offset;
  final _Tail? tail;
  final bool hasNext;
  final Map<int, int> knownHeights;
  final visible = <int>[];
  final progress = <int>[];
  final dimensions = <int, ValueChanged<Size>>{};
  final bindings = <int, ReaderImageSessionBinding>{};
  final retries = <int, VoidCallback>{};
  int retryCalls = 0;
  int exitCalls = 0;
  int pausedCalls = 0;
  Completer<void>? beforeRetryGate;

  @override
  ReaderContent get content => ReaderContent(
    ownerId: owner,
    sessionRevision: revision,
    initialIndex: initialIndex,
    items: List.generate(
      count,
      (index) => ContinuousImageItem(
        ownerId: owner,
        id: '$owner-$index',
        url: 'https://img.test/$owner/$index.jpg',
        cacheKey: '$owner-$index',
        index: index,
        sourceKind: ContinuousImageSourceKind.threadImageReader,
        knownWidth: 100,
        knownHeight: knownHeights[index] ?? 100,
      ),
    ),
  );
  @override
  String? get imageReferer => null;
  @override
  double? get initialVerticalScrollOffset => offset;
  @override
  ReaderTitleSpec titleFor(ReaderEngineContext context) =>
      const ReaderTitleSpec(title: 'test');
  @override
  ReaderTailSurface? get tailSurface => tail;
  @override
  WidgetBuilder? verticalTrailingBuilder(ReaderEngineContext context) => hasNext
      ? (_) => const SizedBox(key: Key('next-content'), height: 100)
      : null;
  @override
  Widget buildImageContent(BuildContext context, ReaderImageBuildSpec spec) {
    dimensions[spec.index] = spec.onDimensionsResolved;
    bindings[spec.index] = spec.sessionBinding;
    retries[spec.index] = spec.onRetry;
    return ColoredBox(
      key: Key('image-$owner-${spec.index}'),
      color: Colors.black,
    );
  }

  @override
  void onImageVisible(int index) => visible.add(index);
  @override
  void onScrollProgress({required int index, required double offset}) =>
      progress.add(index);
  @override
  Future<void> beforeImageRetry({
    required ContinuousImageItem item,
    required int index,
  }) async {
    retryCalls += 1;
    final gate = beforeRetryGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
  }

  @override
  Future<void> onExit() async {
    exitCalls += 1;
  }

  @override
  void onAppPaused() {
    pausedCalls += 1;
  }

  @override
  ImageCacheRequest cacheRequestFor(ContinuousImageItem item) =>
      ImageCacheRequest(
        cacheKey: item.cacheKey,
        sourceUrl: item.url,
        ownerType: ImageCacheOwnerType.thread,
        ownerId: item.ownerId,
        role: ImageCacheRole.threadInline,
      );
}

class _Tail implements ReaderTailSurface, ReaderTailActionSurface {
  _Tail({this.height = 3000, this.barHeight = 64});
  final double height;
  final double barHeight;
  final visibility = <bool>[];
  @override
  String get id => 'tail';
  @override
  bool get hasAdvance => false;
  @override
  bool get isAdjacentPreloadReady => false;
  @override
  int get verticalItemCount => 1;
  @override
  String indicatorLabel(BuildContext context) => 'tail';
  @override
  Widget buildVertical(BuildContext context, ReaderTailActions actions) =>
      SizedBox(key: const Key('tail-content'), height: height);
  @override
  Widget buildVerticalItem(
    BuildContext context,
    ReaderTailActions actions,
    int index,
  ) => buildVertical(context, actions);
  @override
  Widget buildPaged(BuildContext context, ReaderTailActions actions) =>
      buildVertical(context, actions);
  @override
  Widget buildAdvance(BuildContext context, ReaderTailActions actions) =>
      const SizedBox.shrink();
  @override
  Widget buildActionBar(BuildContext context) => Material(
    key: const Key('action-bar'),
    child: SafeArea(
      top: false,
      child: SizedBox(height: barHeight, width: double.infinity),
    ),
  );
  @override
  void onVisibilityChanged(bool visible) => visibility.add(visible);
  @override
  void onVisible() {}
  @override
  void onVerticalVisible() {}
  @override
  void onRetry() {}
  @override
  void onAdvance() {}
  @override
  void dispose() {}
}

class _Precache implements ForumImagePrecacheService {
  @override
  Future<ForumImagePrecacheResult> ensureDiskCached(
    ForumImageLoadSpec spec,
  ) async => const ForumImagePrecacheResult(success: true);
  @override
  Future<ForumImagePrecacheResult> precacheDecoded({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    Size? expectedDisplaySize,
  }) async => const ForumImagePrecacheResult(success: true, decoded: true);
}

class _ControlledPrecache implements ForumImagePrecacheService {
  final pending = <Completer<ForumImagePrecacheResult>>[];
  final specs = <ForumImageLoadSpec>[];

  @override
  Future<ForumImagePrecacheResult> ensureDiskCached(ForumImageLoadSpec spec) {
    final completer = Completer<ForumImagePrecacheResult>();
    pending.add(completer);
    specs.add(spec);
    return completer.future;
  }

  @override
  Future<ForumImagePrecacheResult> precacheDecoded({
    required BuildContext context,
    required ForumImageLoadSpec spec,
    Size? expectedDisplaySize,
  }) {
    final completer = Completer<ForumImagePrecacheResult>();
    pending.add(completer);
    specs.add(spec);
    return completer.future;
  }
}
