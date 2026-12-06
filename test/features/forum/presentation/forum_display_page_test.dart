import 'dart:async';

import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' as riverpod_misc;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/app/localization/app_server_content_conversion_provider.dart';
import 'package:y300/app/theme/app_theme.dart';
import 'package:y300/core/data_source/api_result_data_read_adapter.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/forum_image_dimensions.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:y300/features/cache/domain/services/forum_image_dimension_index.dart';
import 'package:y300/features/cache/domain/services/image_cache_service.dart';
import 'package:y300/features/cache/presentation/widgets/cached_library_image.dart';
import 'package:y300/features/favorites/data/providers/favorite_directory_providers.dart';
import 'package:y300/features/forum/data/providers/forum_display_repository_providers.dart';
import 'package:y300/features/forum/presentation/forum_display_page.dart';
import 'package:y300/features/forum/presentation/widgets/forum_display_theme.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/plain_text_batch_conversion_service.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_conversion_mode.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter_factory.dart';
import 'package:y300/features/search/presentation/forum_search_page.dart';
import 'package:y300/features/tags/data/providers/tag_providers.dart';
import 'package:y300/features/tags/domain/forum_tag_lookup.dart';
import 'package:y300/features/tags/domain/forum_tag_models.dart';
import 'package:y300/features/thread/data/providers/thread_repository_providers.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/shared/widgets/forum_cached_avatar.dart';
import 'package:y300/shared/widgets/forum_default_avatar.dart';
import 'package:y300/shared/widgets/forum_native_surface.dart';

import '../../../support/favorite_command_test_support.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ForumDisplayPage', () {
    testWidgets('fast entry shows cards without a spinner or a second fade', (
      tester,
    ) async {
      final response = Completer<ApiResult<ForumDisplayData>>();
      final repository = _FakeForumDisplayRepository(
        (_, _, _) => response.future,
      );
      await tester.pumpWidget(
        _buildTestApp(
          repository,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const ForumDisplayPage(fid: '2', title: '公告区'),
                  ),
                ),
                child: const Text('Open fixture forum'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open fixture forum'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(repository.cachePolicies, [CacheLoadPolicy.cacheFirst]);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      response.complete(
        ApiSuccess(
          _displayData(
            page: 1,
            total: 1,
            threads: _manyThreads(suffix: 'entry', count: 1),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      _expectCardFullyVisible(tester, 'entry-0');
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('slow initial loading still shows progress after the delay', (
      tester,
    ) async {
      final response = Completer<ApiResult<ForumDisplayData>>();
      final repository = _FakeForumDisplayRepository(
        (_, _, _) => response.future,
      );
      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump(const Duration(milliseconds: 149));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      response.complete(
        ApiSuccess(_displayData(page: 1, total: 0, threads: const [])),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const Key('forum-display-list')), findsOneWidget);
    });

    testWidgets('leaving initial loading cancels the pending indicator', (
      tester,
    ) async {
      final response = Completer<ApiResult<ForumDisplayData>>();
      await tester.pumpWidget(
        _buildTestApp(
          _FakeForumDisplayRepository((_, _, _) => response.future),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });

    testWidgets('statistics keep their height and fade in as a single row', (
      tester,
    ) async {
      final response = Completer<ApiResult<ForumDisplayData>>();
      await tester.pumpWidget(
        _buildTestApp(
          _FakeForumDisplayRepository((_, _, _) => response.future),
        ),
      );
      await tester.pump();
      final stats = find.byKey(const Key('forum-display-appbar-stats'));
      final title = find.descendant(
        of: find.byType(AppBar),
        matching: find.text('公告区'),
      );
      final initialHeight = tester.getSize(stats).height;
      final initialTitle = tester.getRect(title);
      expect(initialHeight, greaterThan(0));
      expect(_statisticsOpacity(tester), 0);

      response.complete(
        ApiSuccess(
          _displayData(
            page: 1,
            total: 55511,
            todayPosts: 68,
            rank: 2,
            threads: const [],
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.getSize(stats).height, initialHeight);
      expect(tester.getRect(title), initialTitle);
      expect(_statisticsOpacity(tester), 0);
      await tester.pump(const Duration(milliseconds: 75));
      expect(_statisticsOpacity(tester), greaterThan(0));
      expect(_statisticsOpacity(tester), lessThan(1));
      await tester.pump(const Duration(milliseconds: 75));
      expect(_statisticsOpacity(tester), 1);
      expect(tester.getRect(title), initialTitle);
      expect(tester.takeException(), isNull);
    });

    for (final succeeds in [false, true]) {
      testWidgets(
        'statistics ${succeeds ? 'display genuine zeros' : 'stay hidden after an initial failure'}',
        (tester) async {
          final semantics = tester.ensureSemantics();
          try {
            await tester.pumpWidget(
              _buildTestApp(
                _FakeForumDisplayRepository((_, _, _) async {
                  return succeeds
                      ? ApiSuccess(
                          _displayData(
                            page: 1,
                            total: 0,
                            todayPosts: 0,
                            rank: 0,
                            threads: const [],
                          ),
                        )
                      : const ApiFailure(
                          ApiError(
                            type: ApiErrorType.network,
                            message: 'fixture',
                          ),
                        );
                }),
              ),
            );
            await tester.pumpAndSettle();
            final l10n = AppLocalizations.of(
              tester.element(find.byType(ForumDisplayPage)),
            );
            expect(_statisticsOpacity(tester), succeeds ? 1 : 0);
            for (final label in [
              l10n.forumDisplayToday,
              l10n.forumDisplayThreads,
              l10n.forumDisplayRank,
            ]) {
              expect(
                find.bySemanticsLabel(RegExp(RegExp.escape('$label 0'))),
                succeeds ? findsWidgets : findsNothing,
              );
            }
            expect(tester.takeException(), isNull);
          } finally {
            semantics.dispose();
          }
        },
      );
    }

    testWidgets(
      'refresh updates a visible statistics row without another fade',
      (tester) async {
        final refresh = Completer<ApiResult<ForumDisplayData>>();
        var reads = 0;
        await tester.pumpWidget(
          _buildTestApp(
            _FakeForumDisplayRepository((_, _, _) async {
              if (++reads > 1) return refresh.future;
              return ApiSuccess(
                _displayData(page: 1, total: 10, threads: const []),
              );
            }),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ForumDisplayPage)),
        );
        expect(_statisticsOpacity(tester), 1);
        await tester.tap(find.byKey(const Key('forum-display-more-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('forum-display-refresh-action')));
        await tester.pump();
        expect(_statisticsOpacity(tester), 1);
        expect(find.text('${l10n.forumDisplayThreads} 10'), findsOneWidget);

        refresh.complete(
          ApiSuccess(_displayData(page: 1, total: 11, threads: const [])),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('${l10n.forumDisplayThreads} 11'), findsOneWidget);
        expect(_statisticsOpacity(tester), 1);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('server tag names do not wait for the local tag catalog', (
      tester,
    ) async {
      final lookup = Completer<ForumTagLookup>();
      var lookupReads = 0;
      final repository = _FakeForumDisplayRepository((_, _, _) async {
        return ApiSuccess(
          _displayData(
            page: 1,
            total: 1,
            threads: [
              _manyThreads(suffix: 'tag', count: 1).single.copyWith(
                typeid: '69',
                sourceTagName: 'Fixture server tag',
              ),
            ],
          ),
        );
      });
      await tester.pumpWidget(
        _buildTestApp(
          repository,
          extraOverrides: [
            forumTagLookupProvider.overrideWith((ref) {
              lookupReads++;
              return lookup.future;
            }),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(lookupReads, 0);
      expect(find.text('Fixture server tag'), findsOneWidget);
    });

    testWidgets('missing server tag names still use the local catalog', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((_, _, _) async {
        return ApiSuccess(
          _displayData(
            page: 1,
            total: 1,
            threads: [
              _manyThreads(
                suffix: 'tag',
                count: 1,
              ).single.copyWith(typeid: '69', sourceTagName: ' '),
            ],
          ),
        );
      });
      await tester.pumpWidget(
        _buildTestApp(
          repository,
          extraOverrides: [
            forumTagLookupProvider.overrideWith(
              (ref) async => ForumTagLookup([
                const ForumBoardTagSet(
                  fid: '2',
                  name: 'Fixture forum',
                  tags: [
                    ForumTagDefinition(
                      fid: '2',
                      typeid: '69',
                      name: 'Fixture local tag',
                    ),
                  ],
                ),
              ]),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fixture local tag'), findsOneWidget);
    });

    testWidgets('moves create-thread entry into the more menu', (tester) async {
      final repository = _FakeForumDisplayRepository((fid, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('forum-display-compose-button')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('forum-display-more-button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('forum-display-compose-action')),
        findsOneWidget,
      );
      expect(find.text('发帖'), findsOneWidget);
      expect(
        tester
            .getCenter(
              find.byKey(
                const Key('forum-display-favorite-unavailable-action'),
              ),
            )
            .dy,
        lessThan(
          tester
              .getCenter(find.byKey(const Key('forum-display-compose-action')))
              .dy,
        ),
      );
    });

    testWidgets('more menu always exposes a force-network refresh', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((fid, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forum-display-more-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forum-display-refresh-action')));
      await tester.pumpAndSettle();

      expect(repository.cachePolicies, <CacheLoadPolicy>[
        CacheLoadPolicy.cacheFirst,
        CacheLoadPolicy.networkFirst,
      ]);
    });

    testWidgets('more menu reflects a server-declared favorite action', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((fid, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            favoriteAction: ForumDisplayFavoriteAction.favorite,
            threads: const <ForumThreadSummary>[],
          ),
        );
      });
      final favoriteRepository = _FakeForumFavoriteRepository();

      await tester.pumpWidget(
        _buildTestApp(repository, favoriteRepository: favoriteRepository),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('forum-display-more-button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('forum-display-favorite-action')),
        findsOneWidget,
      );
      expect(find.text('收藏本版'), findsOneWidget);
      await tester.tap(find.byKey(const Key('forum-display-favorite-action')));
      await tester.pumpAndSettle();

      expect(favoriteRepository.favoriteFids, <String>['2']);
      expect(find.text('已收藏本版'), findsOneWidget);
      expect(repository.cachePolicies, <CacheLoadPolicy>[
        CacheLoadPolicy.cacheFirst,
        CacheLoadPolicy.networkFirst,
      ]);
    });

    testWidgets('unfavorite action delegates the target state command', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((fid, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            favoriteAction: ForumDisplayFavoriteAction.unfavorite,
            threads: const <ForumThreadSummary>[],
          ),
        );
      });
      final favoriteRepository = _FakeForumFavoriteRepository(
        favoriteForums: <FavoriteForumEntry>[
          _favoriteForum(fid: '2', favid: 'fav-2', title: '公告区'),
        ],
      );

      await tester.pumpWidget(
        _buildTestApp(repository, favoriteRepository: favoriteRepository),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('forum-display-more-button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('forum-display-unfavorite-action')),
      );
      await tester.pumpAndSettle();

      expect(favoriteRepository.commandRequests, hasLength(1));
      expect(
        favoriteRepository.commandRequests.single.targetState,
        FavoriteTargetState.unfavorited,
      );
      expect(favoriteRepository.unfavoriteFavids, <String>['fav-2']);
      expect(find.text('已取消收藏本版'), findsOneWidget);
      expect(repository.cachePolicies, <CacheLoadPolicy>[
        CacheLoadPolicy.cacheFirst,
        CacheLoadPolicy.networkFirst,
      ]);
    });

    testWidgets('unknown favorite state does not guess a destructive action', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((fid, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            favoriteAction: ForumDisplayFavoriteAction.unknown,
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forum-display-more-button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('forum-display-refresh-action')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('forum-display-favorite-unavailable-action')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('forum-display-unfavorite-action')),
        findsNothing,
      );
    });

    test('dark palette remains derived from ColorScheme', () {
      final theme = AppTheme.dark();
      final palette = ForumDisplayThemePalette.resolve(theme);

      expect(palette.background, theme.scaffoldBackgroundColor);
      expect(palette.panel, theme.colorScheme.surfaceContainer);
      expect(palette.card, theme.colorScheme.surfaceContainerLowest);
      expect(palette.accent, theme.colorScheme.primary);
      expect(palette.surfaceContainer, theme.colorScheme.surfaceContainer);
      expect(
        palette.surfaceContainerLow,
        theme.colorScheme.surfaceContainerLowest,
      );
      expect(
        palette.surfaceContainerHigh,
        theme.colorScheme.surfaceContainerHighest,
      );
      expect(palette.selectedContainer, theme.colorScheme.secondaryContainer);
    });

    testWidgets('stays buildable first then renders list', (tester) async {
      final completer = Completer<ApiResult<ForumDisplayData>>();
      final repository = _FakeForumDisplayRepository(
        (fid, page, query) => completer.future,
      );

      await tester.pumpWidget(
        _buildTestApp(repository, threadRepository: _FakeThreadRepository()),
      );

      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.byKey(const Key('forum-display-list')), findsNothing);

      completer.complete(
        ApiSuccess(
          _displayData(
            page: 1,
            total: 2,
            threads: [
              ForumThreadSummary(
                tid: '100',
                subject: '帖子A',
                author: 'alice',
                replies: 1,
                views: 5,
                dateline: 'today',
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('forum-display-list')), findsOneWidget);
      expect(
        find.byKey(const Key('forum-display-filter-header')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('forum-thread-list-group')), findsOneWidget);
      final selectedFilterIndicatorSize = tester.getSize(
        find
            .descendant(
              of: find.byKey(
                const Key(
                  'forum-display-filter-'
                  'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&'
                  'mobile=2',
                ),
              ),
              matching: find.byType(AnimatedContainer),
            )
            .last,
      );
      expect(selectedFilterIndicatorSize.width, 18);
      expect(selectedFilterIndicatorSize.height, 3);
      final selectedFilterIndicatorBottom = tester
          .getBottomLeft(
            find
                .descendant(
                  of: find.byKey(
                    const Key(
                      'forum-display-filter-'
                      'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&'
                      'mobile=2',
                    ),
                  ),
                  matching: find.byType(AnimatedContainer),
                )
                .last,
          )
          .dy;
      final filterHeaderBottom = tester
          .getBottomLeft(find.byKey(const Key('forum-display-filter-header')))
          .dy;
      expect(
        (filterHeaderBottom - selectedFilterIndicatorBottom).abs(),
        lessThanOrEqualTo(1),
      );
      final filterHeaderCenterY = tester
          .getCenter(find.byKey(const Key('forum-display-filter-header')))
          .dy;
      final selectedFilterTextCenterY = tester.getCenter(find.text('全部')).dy;
      expect(
        (filterHeaderCenterY - selectedFilterTextCenterY).abs(),
        lessThanOrEqualTo(2),
      );
      expect(find.text('帖子A'), findsOneWidget);
      final palette = ForumDisplayThemePalette.resolve(
        Theme.of(tester.element(find.byType(ForumDisplayPage))),
      );
      expect(
        _threadCardShadowDecoration(tester, '100').boxShadow,
        ForumNativeSurfaceShadows.card(palette.stateLayer),
      );
      final metricChipContainer = tester.widget<Container>(
        find
            .ancestor(of: find.text('5'), matching: find.byType(Container))
            .first,
      );
      final metricChipDecoration =
          metricChipContainer.decoration as BoxDecoration;
      expect(metricChipDecoration.border, isNull);
      expect(find.text('公告区'), findsWidgets);
      expect(find.text('第1页'), findsOneWidget);

      await tester.tap(find.byKey(const Key('forum-thread-100')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar).last,
          matching: find.text('公告区'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar).last,
          matching: find.text('帖子详情'),
        ),
        findsNothing,
      );
      Navigator.of(tester.element(find.byType(ThreadDetailPage))).pop();
      await tester.pumpAndSettle();

      const pageButtonKeys = [
        Key('forum-display-prev-page-button'),
        Key('forum-display-current-page-button'),
        Key('forum-display-load-more-button'),
      ];
      for (final key in pageButtonKeys) {
        final buttonWithKey = find.byKey(key);
        final descendantButton = find.descendant(
          of: buttonWithKey,
          matching: find.byType(TextButton),
        );
        final pageButton = tester.widget<TextButton>(
          descendantButton.evaluate().isEmpty
              ? buttonWithKey
              : descendantButton,
        );
        expect(
          pageButton.style?.backgroundColor?.resolve({}),
          palette.surfaceContainerHigh.withValues(alpha: 0.42),
        );
        final pageButtonShape =
            pageButton.style?.shape?.resolve({}) as RoundedRectangleBorder;
        expect(pageButtonShape.side, BorderSide.none);
        expect(pageButtonShape.borderRadius, BorderRadius.circular(10));
      }
    });

    testWidgets('pull refresh uses network-first forum display load', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            threads: [
              ForumThreadSummary(
                tid: '100',
                subject: '帖子A',
                author: 'alice',
                replies: 1,
                views: 5,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();

      expect(repository.cachePolicies, <CacheLoadPolicy>[
        CacheLoadPolicy.cacheFirst,
      ]);

      final indicator = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await indicator.onRefresh();
      await tester.pumpAndSettle();

      expect(repository.cachePolicies, <CacheLoadPolicy>[
        CacheLoadPolicy.cacheFirst,
        CacheLoadPolicy.networkFirst,
      ]);
    });

    testWidgets('default svg avatar uses the local default avatar asset', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: 1,
            total: 1,
            threads: [
              ForumThreadSummary(
                tid: '100',
                subject: '帖子A',
                author: 'alice',
                replies: 1,
                views: 5,
                dateline: 'today',
                avatarUrl:
                    'https://bbs.yamibo.com/uc_server/data/avatar/noavatar.svg',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pumpAndSettle();

      final avatar = find.byKey(const Key('forum-thread-summary-avatar-100'));
      final image = tester.widget<CachedLibraryImage>(
        find.descendant(of: avatar, matching: find.byType(CachedLibraryImage)),
      );
      expect(image.request, isNull);
      expect(
        image.imageProviderOverride,
        isA<AssetImage>().having(
          (provider) => provider.assetName,
          'assetName',
          forumDefaultAvatarAsset,
        ),
      );
      expect(image.fadeInDuration, const Duration(milliseconds: 300));
    });

    testWidgets(
      'manual content mode projects server text without reloading display',
      (tester) async {
        final conversionService = _ProjectionPrefixBatchConversionService();
        final repository = _FakeForumDisplayRepository((_, page, query) async {
          return ApiSuccess(
            _displayData(
              page: page,
              total: 31,
              threads: [
                ForumThreadSummary(
                  tid: 'projection',
                  subject: '帖子标题',
                  author: 'alice',
                  replies: 0,
                  views: 1,
                  dateline: '今天',
                  excerpt: '帖子摘要',
                  sourceTagName: '漫画',
                  sourceTagUrl: '/forum.php?mod=forumdisplay&fid=2&typeid=7',
                  threadUrl: '/thread-projection-1-1.html',
                ),
                for (var index = 1; index <= 30; index += 1)
                  ForumThreadSummary(
                    tid: 'projection-$index',
                    subject: '帖子$index',
                    author: 'user$index',
                    replies: index,
                    views: index + 1,
                    dateline: '今天',
                    excerpt: '摘要$index',
                    threadUrl: '/thread-projection-$index-1-1.html',
                  ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          _buildTestApp(
            repository,
            extraOverrides: <riverpod_misc.Override>[
              appServerContentConversionModeProvider.overrideWithValue(
                TextConversionMode.toTraditional,
              ),
              textConverterProvider.overrideWith(
                (ref, mode) => _ProjectionTestConverter(mode),
              ),
              plainTextBatchConversionServiceProvider.overrideWithValue(
                conversionService,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('T:公告区'), findsWidgets);
        expect(find.text('T:帖子标题'), findsOneWidget);
        expect(find.text('T:帖子摘要'), findsOneWidget);
        expect(find.text('T:漫画'), findsOneWidget);
        expect(find.text('T:今天'), findsWidgets);
        expect(find.text('alice'), findsOneWidget);
        expect(conversionService.callCount, 1);
        expect(repository.cachePolicies, <CacheLoadPolicy>[
          CacheLoadPolicy.cacheFirst,
        ]);

        await tester.drag(
          find.byKey(const Key('forum-display-list')),
          const Offset(0, -500),
        );
        await tester.pump();

        expect(conversionService.callCount, 1);
        expect(repository.cachePolicies, <CacheLoadPolicy>[
          CacheLoadPolicy.cacheFirst,
        ]);
      },
    );

    testWidgets('thread summary avatar uses avatar cache request', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: 1,
            total: 1,
            threads: [
              ForumThreadSummary(
                tid: '100',
                uid: '42',
                subject: '帖子A',
                author: 'alice',
                replies: 1,
                views: 5,
                dateline: 'today',
                avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/00/00/42_avatar_middle.jpg',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump();

      final avatarImage = tester.widget<CachedLibraryImage>(
        find.descendant(
          of: find.byKey(const Key('forum-thread-summary-avatar-100')),
          matching: find.byType(CachedLibraryImage),
        ),
      );
      expect(avatarImage.request?.role, ImageCacheRole.avatar);
      expect(avatarImage.request?.ownerType, ImageCacheOwnerType.forumDisplay);
      expect(avatarImage.request?.ownerId, '42');
      expect(avatarImage.fadeInDuration, ForumCachedAvatar.fadeInDuration);
    });

    testWidgets('builds cards and starts avatars only near the viewport', (
      tester,
    ) async {
      final cache = _RecordingImageCacheService();
      final threads = List.generate(
        100,
        (index) => ForumThreadSummary(
          tid: '${10000 + index}',
          uid: '${30000 + index}',
          subject: 'Fixture thread $index',
          author: 'fixture-user',
          replies: 1,
          views: 5,
          dateline: 'fixture-time',
          avatarUrl: 'https://bbs.yamibo.com/fixture-avatar-$index.jpg',
        ),
      );
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: 1,
            total: threads.length,
            lastPage: 1,
            topEntries: const [],
            threads: threads,
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, imageCacheService: cache),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('forum-thread-10000')), findsOneWidget);
      expect(find.byKey(const Key('forum-thread-10020')), findsNothing);
      expect(cache.requests, isNotEmpty);
      expect(cache.requests.length, lessThan(20));
      expect(
        cache.requests.any((request) => request.ownerId == '30020'),
        isFalse,
      );

      await tester.scrollUntilVisible(
        find.byKey(const Key('forum-thread-10020')),
        450,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('forum-display-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('forum-thread-10020')), findsOneWidget);
      expect(
        cache.requests.any((request) => request.ownerId == '30020'),
        isTrue,
      );
      expect(find.byKey(const Key('forum-thread-10000')), findsNothing);
      expect(find.byKey(const Key('forum-thread-10099')), findsNothing);
      expect(
        cache.requests.any((request) => request.ownerId == '30099'),
        isFalse,
      );

      // A recycled row must be readable on its first frame back in view.
      _scrollPosition(tester).jumpTo(0);
      await tester.pump();
      _expectCardFullyVisible(tester, '10000');
    });

    testWidgets('loads next page when tapping load more', (tester) async {
      var callCount = 0;
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        callCount++;
        if (page == 1) {
          return ApiSuccess(
            _displayData(
              page: 1,
              total: 2,
              threads: [
                ForumThreadSummary(
                  tid: '100',
                  subject: '帖子A',
                  author: 'alice',
                  replies: 1,
                  views: 5,
                  dateline: 'today',
                ),
              ],
            ),
          );
        }

        return ApiSuccess(
          _displayData(
            page: 2,
            total: 2,
            threads: [
              ForumThreadSummary(
                tid: '101',
                subject: '帖子B',
                author: 'bob',
                replies: 2,
                views: 6,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(
        find.byKey(const Key('forum-display-load-more-button')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('forum-display-load-more-button')));
      await tester.pumpAndSettle();

      expect(find.text('帖子A'), findsNothing);
      expect(find.text('帖子B'), findsOneWidget);
      expect(callCount, 2);
    });

    testWidgets(
      'page navigation transport failure retains content, shows snackbar, and keeps scroll position',
      (tester) async {
        final requestedPages = <int>[];
        final repository = _FakeForumDisplayRepository((_, page, query) async {
          requestedPages.add(page);
          if (page == 2) {
            return const ApiFailure(
              ApiError(type: ApiErrorType.network, message: 'network timeout'),
            );
          }
          return ApiSuccess(
            _displayData(
              page: 1,
              total: 2,
              threads: List<ForumThreadSummary>.generate(
                24,
                (index) => ForumThreadSummary(
                  tid: '${100 + index}',
                  subject: '帖子$index',
                  author: 'alice',
                  replies: index,
                  views: 10 + index,
                  dateline: 'today',
                ),
              ),
            ),
          );
        });

        await tester.pumpWidget(_buildTestApp(repository));
        await tester.pumpAndSettle();

        final loadMore = find.byKey(
          const Key('forum-display-load-more-button'),
        );
        final list = find.byType(CustomScrollView);
        await tester.dragUntilVisible(loadMore, list, const Offset(0, -320));
        await tester.pumpAndSettle();
        final scrollable = tester.state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        );
        final offsetBefore = scrollable.position.pixels;
        expect(offsetBefore, greaterThan(0));

        await tester.tap(loadMore);
        await tester.pumpAndSettle();

        expect(requestedPages, <int>[1, 2]);
        expect(loadMore, findsOneWidget);
        expect(
          find.byKey(const Key('forum-display-page-load-failed')),
          findsOneWidget,
        );
        expect(scrollable.position.pixels, closeTo(offsetBefore, 0.5));
      },
    );

    testWidgets('holding a thread opens it on release without copying', (
      tester,
    ) async {
      final copiedTexts = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final data = Map<String, dynamic>.from(call.arguments as Map);
            copiedTexts.add(data['text'] as String);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            threads: [
              ForumThreadSummary(
                tid: '572604',
                subject: '有源链接的帖子',
                author: 'alice',
                replies: 0,
                views: 1,
                dateline: 'today',
                threadUrl: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=572604&mobile=2',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, threadRepository: _FakeThreadRepository()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final card = find.byKey(const Key('forum-thread-572604'));
      final restingBounds = tester.getRect(card);
      final gesture = await tester.startGesture(restingBounds.center);
      await tester.pump(const Duration(seconds: 1));

      expect(copiedTexts, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.getRect(card), restingBounds);
      expect(find.byType(ThreadDetailPage), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.byType(ThreadDetailPage), findsOneWidget);
      expect(
        tester.widget<ThreadDetailPage>(find.byType(ThreadDetailPage)).tid,
        '572604',
      );
      expect(copiedTexts, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging after holding a thread cancels opening it', (
      tester,
    ) async {
      final copiedTexts = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final data = Map<String, dynamic>.from(call.arguments as Map);
            copiedTexts.add(data['text'] as String);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            threads: [
              ForumThreadSummary(
                tid: '100',
                subject: '只有 tid 的帖子',
                author: 'alice',
                replies: 0,
                views: 1,
                dateline: 'today',
              ),
              ..._manyThreads(suffix: 'hold-drag', count: 20),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final card = find.byKey(const Key('forum-thread-100'));
      final restingBounds = tester.getRect(card);
      final gesture = await tester.startGesture(restingBounds.center);
      await tester.pump(const Duration(seconds: 1));

      expect(copiedTexts, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.getRect(card), restingBounds);
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(const Offset(0, -140));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(_scrollOffset(tester), greaterThan(0));
      expect(find.byType(ThreadDetailPage), findsNothing);
      expect(copiedTexts, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('filter and thread tag taps reload using link query', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        final typeid = query?.parameters['typeid'];
        return ApiSuccess(
          _displayData(
            page: page,
            total: 10,
            threads: [
              ForumThreadSummary(
                tid: typeid == '65' ? 'top-filtered' : 'tag-filtered',
                subject: typeid == '65' ? '公告筛选结果' : '分类筛选结果',
                author: 'alice',
                replies: 0,
                views: 1,
                dateline: 'today',
                sourceTagName: '長篇連載',
                sourceTagUrl: 'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&filter=typeid&typeid=69&mobile=2',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      await tester.tap(find.byKey(const Key('forum-display-type-filter-menu')));
      await tester.pumpAndSettle();
      final openTypeArrowFinder = find.descendant(
        of: find.byKey(const Key('forum-display-type-filter-menu')),
        matching: find.byType(RotationTransition),
      );
      final openTypeArrow =
          openTypeArrowFinder.evaluate().single.widget as RotationTransition;
      expect(openTypeArrow.turns.value, 0.5);
      final menuItemCenter = tester.getCenter(
        find.byKey(
          const Key(
            'forum-display-type-filter-65:'
            'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&'
            'filter=typeid&typeid=65&mobile=2',
          ),
        ),
      );
      final menuTextCenter = tester.getCenter(find.text('公告').last);
      expect((menuItemCenter.dx - menuTextCenter.dx).abs(), lessThan(1));

      await tester.tap(
        find.byKey(
          const Key(
            'forum-display-type-filter-65:'
            'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&'
            'filter=typeid&typeid=65&mobile=2',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(repository.lastQuery?.parameters['filter'], 'typeid');
      expect(repository.lastQuery?.parameters['typeid'], '65');
      expect(find.text('公告筛选结果'), findsOneWidget);

      await tester.tap(find.byKey(const Key('forum-thread-tag-top-filtered')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(repository.lastQuery?.parameters['typeid'], '69');
      expect(find.text('分类筛选结果'), findsOneWidget);
    });

    testWidgets(
      'filter, thread tag, and pagination return scroll to filter start',
      (tester) async {
        final repository = _FakeForumDisplayRepository((_, page, query) async {
          final typeid = query?.parameters['typeid'];
          final suffix = typeid == null ? 'page-$page' : 'type-$typeid';
          return ApiSuccess(
            _displayData(
              page: page,
              total: 24,
              lastPage: 8,
              headImageUrl: 'https://bbs.yamibo.com/data/attachment/album/202603/02/head.png',
              threads: _manyThreads(
                suffix: suffix,
                count: 12,
                includeTagUrl: true,
              ),
            ),
          );
        });

        await tester.pumpWidget(_buildTestApp(repository));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        final filterStartOffset = tester
            .getSize(find.byKey(const Key('forum-display-head-image')))
            .height;
        expect(_scrollOffset(tester), 0);
        expect(filterStartOffset, greaterThan(0));

        await _dragWellPastFilter(tester);
        expect(_scrollOffset(tester), greaterThan(filterStartOffset + 120));

        await tester.tap(
          find.byKey(
            const Key(
              'forum-display-filter-'
              'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&'
              'filter=lastpost&mobile=2',
            ),
          ),
        );
        await tester.pumpAndSettle();
        _expectReturnedToFilterStart(tester, filterStartOffset);
        expect(repository.lastQuery?.parameters['filter'], 'lastpost');

        await _dragWellPastFilter(tester);
        await tester.tap(
          find.byKey(const Key('forum-display-type-filter-menu')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            const Key(
              'forum-display-type-filter-65:'
              'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&'
              'filter=typeid&typeid=65&mobile=2',
            ),
          ),
        );
        await tester.pumpAndSettle();
        _expectReturnedToFilterStart(tester, filterStartOffset);
        expect(repository.lastQuery?.parameters['typeid'], '65');

        await _dragWellPastFilter(tester);
        await tester.tap(find.byKey(const Key('forum-thread-tag-type-65-5')));
        await tester.pumpAndSettle();
        _expectReturnedToFilterStart(tester, filterStartOffset);
        expect(repository.lastQuery?.parameters['typeid'], '69');

        await _jumpNearBottomAndTap(
          tester,
          find.byKey(const Key('forum-display-load-more-button')),
        );
        await tester.pumpAndSettle();
        _expectReturnedToFilterStart(tester, filterStartOffset);
        expect(repository.lastQuery?.page, 2);

        await _jumpNearBottomAndTap(
          tester,
          find.byKey(const Key('forum-display-prev-page-button')),
        );
        await tester.pumpAndSettle();
        _expectReturnedToFilterStart(tester, filterStartOffset);
        expect(repository.lastQuery?.page, 1);

        await _jumpNearBottomAndTap(
          tester,
          find.byKey(const Key('forum-display-current-page-button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('forum-display-page-option-3')));
        await tester.pumpAndSettle();

        _expectReturnedToFilterStart(tester, filterStartOffset);
        expect(repository.lastQuery?.page, 3);
      },
    );

    testWidgets('pinned entry opens thread detail', (tester) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            topEntries: const <ForumDisplayTopEntry>[
              ForumDisplayTopEntry(
                title: '置顶跳转',
                url: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=535389&mobile=2',
                tid: '535389',
                badgeLabel: '置顶',
              ),
            ],
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(repository, threadRepository: _FakeThreadRepository()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final palette = ForumDisplayThemePalette.resolve(
        Theme.of(tester.element(find.byType(ForumDisplayPage))),
      );

      expect(find.text('置顶跳转'), findsNothing);
      expect(
        find.byKey(const Key('forum-display-top-entries-toggle')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('forum-display-top-entries-toggle')),
      );
      await tester.pumpAndSettle();

      expect(find.text('置顶跳转'), findsOneWidget);
      final topBadgeDecoration = _decorationAroundText(tester, '置顶');
      expect(topBadgeDecoration.border, isNull);
      expect(
        topBadgeDecoration.color,
        palette.surfaceContainerHigh.withValues(alpha: 0.42),
      );
      expect(topBadgeDecoration.boxShadow, isNotNull);
      expect(topBadgeDecoration.boxShadow, isNotEmpty);

      await tester.tap(
        find.byKey(const Key('forum-display-top-entries-toggle')),
      );
      await tester.pumpAndSettle();

      expect(find.text('置顶跳转'), findsNothing);

      await tester.tap(
        find.byKey(const Key('forum-display-top-entries-toggle')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('置顶跳转'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('置顶跳转'), findsWidgets);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isTrue);
    });

    testWidgets('current page button opens page menu and loads selected page', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 10,
            lastPage: 8,
            threads: [
              ForumThreadSummary(
                tid: 'page-$page',
                subject: '第$page页结果',
                author: 'alice',
                replies: 0,
                views: 1,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      await tester.tap(
        find.byKey(const Key('forum-display-current-page-button')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('forum-display-page-list')), findsOneWidget);
      expect(find.byKey(const Key('forum-display-page-input')), findsNothing);
      expect(
        find.byKey(const Key('forum-display-page-option-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('forum-display-page-option-8')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('forum-display-page-option-3')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(repository.lastQuery?.page, 3);
      expect(find.text('第3页结果'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('forum-display-current-page-button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forum-display-page-option-8')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(repository.lastQuery?.page, 8);
      expect(find.text('第8页结果'), findsOneWidget);
    });

    testWidgets('renders HTML-first forum chrome and pinned entries', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 52718,
            headImageUrl: 'https://bbs.yamibo.com/data/attachment/album/202603/02/head.png',
            threads: [
              ForumThreadSummary(
                tid: '572604',
                subject: '[个人汉化]测试标题',
                author: 'nkdndixnx',
                replies: 0,
                views: 119,
                dateline: '2026-6-18 14:42',
                excerpt: '请勿随意转载，也请别在外网提及，谢谢',
                sourceTagName: '長篇連載',
                badgeLabel: '投票',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('forum-display-head-image')), findsOneWidget);
      final headImage = tester.widget<CachedLibraryImage>(
        find.descendant(
          of: find.byKey(const Key('forum-display-head-image')),
          matching: find.byType(CachedLibraryImage),
        ),
      );
      expect(headImage.request?.role, ImageCacheRole.forumHeadImage);
      expect(headImage.request?.ownerId, 'forum:2');
      expect(
        headImage.remoteDisplayPolicy,
        CachedImageRemoteDisplayPolicy.afterCacheWrite,
      );
      expect(headImage.fadeInDuration, ForumCachedAvatar.fadeInDuration);
      expect(
        headImage.request?.effectiveRetentionClass,
        ImageRetentionClass.sticky,
      );
      expect(
        tester
            .getSize(find.byKey(const Key('forum-display-head-image')))
            .height,
        72,
      );
      expect(find.byIcon(Icons.image_not_supported_outlined), findsNothing);
      expect(find.text('全部'), findsOneWidget);
      expect(find.text('最新'), findsOneWidget);
      expect(
        find.byKey(const Key('forum-display-type-filter-menu')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('forum-display-compose-button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-display-appbar-stats')),
        findsOneWidget,
      );
      expect(tester.widget<AppBar>(find.byType(AppBar)).bottom, isNull);
      expect(find.text('今日 3'), findsOneWidget);
      expect(find.text('主题 52718'), findsOneWidget);
      expect(find.text('排名 1'), findsOneWidget);
      final stats = find.byKey(const Key('forum-display-appbar-stats'));
      final intrinsicStatsWidth =
          tester.getSize(find.text('今日 3')).width +
          tester.getSize(find.text('主题 52718')).width +
          tester.getSize(find.text('排名 1')).width +
          20;
      expect(tester.getSize(stats).width, closeTo(intrinsicStatsWidth, 0.01));
      expect(find.text('发帖'), findsNothing);
      expect(
        find.byKey(const Key('forum-display-top-entries')),
        findsOneWidget,
      );
      expect(find.text('公告 / 置顶'), findsOneWidget);
      expect(find.text('1'), findsNothing);
      expect(find.text('欢迎光临。'), findsNothing);

      await tester.drag(
        find.byKey(const Key('forum-display-list')),
        const Offset(0, -360),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('forum-display-top-entries-toggle')),
      );
      await tester.pumpAndSettle();

      expect(find.text('公告'), findsWidgets);
      expect(find.text('欢迎光临。'), findsOneWidget);
      expect(find.text('[个人汉化]测试标题'), findsOneWidget);
      expect(find.text('nkdndixnx'), findsOneWidget);
      expect(find.text('2026-6-18 14:42'), findsOneWidget);
      expect(find.textContaining('请勿随意转载'), findsOneWidget);
      expect(find.text('119'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('長篇連載'), findsOneWidget);
      expect(find.text('投票'), findsOneWidget);

      final threadDecoration = _threadCardShadowDecoration(tester, '572604');
      expect(threadDecoration.border, isNull);

      final threadBadgeDecoration = _decorationAroundText(tester, '投票');
      expect(threadBadgeDecoration.boxShadow, isNotNull);
      expect(threadBadgeDecoration.boxShadow, isNotEmpty);
    });

    testWidgets('restores the last known head image aspect ratio by forum', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            headImageUrl: 'https://bbs.yamibo.com/new-head.png',
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(
        _buildTestApp(
          repository,
          extraOverrides: [
            forumImageDimensionIndexProvider.overrideWithValue(
              const _FixedForumImageDimensionIndex(
                ForumImageDimensions(
                  width: 1200,
                  height: 300,
                  source: ForumImageDimensionSource.cacheMetadata,
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final size = tester.getSize(
        find.byKey(const Key('forum-display-head-image')),
      );
      expect(size.height, closeTo(size.width / 4, 0.01));
      expect(find.byIcon(Icons.image_not_supported_outlined), findsNothing);
    });

    testWidgets('app bar gives the thread count all remaining width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(300, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 72611,
            todayPosts: 137,
            rank: 2,
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final stats = find.byKey(const Key('forum-display-appbar-stats'));
      final flexibleStats = find.descendant(
        of: stats,
        matching: find.byType(Flexible),
      );
      expect(flexibleStats, findsOneWidget);
      expect(
        find.descendant(of: flexibleStats, matching: find.text('主题 72611')),
        findsOneWidget,
      );
      final usedStatsWidth =
          tester.getSize(find.text('今日 137')).width +
          tester.getSize(find.text('主题 72611')).width +
          tester.getSize(find.text('排名 2')).width +
          20;
      expect(usedStatsWidth, closeTo(tester.getSize(stats).width, 0.01));
      expect(
        tester.getRect(stats).right,
        closeTo(
          tester
              .getRect(find.byKey(const Key('forum-display-search-button')))
              .left,
          0.01,
        ),
      );
    });

    testWidgets('aligns thread tags to the same right edge', (tester) async {
      final repository = _FakeForumDisplayRepository((_, page, query) async {
        return ApiSuccess(
          _displayData(
            page: page,
            total: 2,
            threads: [
              ForumThreadSummary(
                tid: 'tag-short',
                subject: '短 tag 帖子',
                author: 'alice',
                replies: 7,
                views: 86,
                dateline: 'today',
                excerpt: '短 tag 摘要',
                sourceTagName: '#短',
              ),
              ForumThreadSummary(
                tid: 'tag-long',
                subject: '长 tag 帖子',
                author: 'bob',
                replies: 162,
                views: 1675,
                dateline: 'today',
                excerpt: '长 tag 摘要',
                sourceTagName: '八卦杂谈',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('短'), findsOneWidget);
      expect(find.text('#短'), findsNothing);

      final shortTagRight = tester.getBottomRight(
        find.byKey(const Key('forum-thread-tag-tag-short')),
      );
      final longTagRight = tester.getBottomRight(
        find.byKey(const Key('forum-thread-tag-tag-long')),
      );

      expect((shortTagRight.dx - longTagRight.dx).abs(), lessThan(0.1));
    });

    testWidgets('dark theme uses theme-driven forum display surfaces', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((fid, page, query) async {
        return ApiSuccess(
          _displayData(
            page: 1,
            total: 1,
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            forumDisplayRepositoryProvider.overrideWithValue(repository),
          ],
          child: LocalizedTestApp(
            theme: AppTheme.dark(),
            home: const ForumDisplayPage(fid: '2', title: '公告区'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, AppTheme.dark().scaffoldBackgroundColor);
      expect(find.byKey(const Key('forum-display-list')), findsOneWidget);
      expect(
        find.byKey(const Key('forum-display-top-entries')),
        findsOneWidget,
      );
    });

    testWidgets('renders sub forum entry and opens nested forum display', (
      tester,
    ) async {
      final repository = _FakeForumDisplayRepository((fid, page, query) async {
        if (fid == '52') {
          return ApiSuccess(
            ForumDisplayData(
              fid: '52',
              forumName: '百合会最萌世界杯专版！',
              currentPage: 1,
              perPage: 20,
              totalThreads: 0,
              threads: const <ForumThreadSummary>[],
            ),
          );
        }

        return ApiSuccess(
          _displayData(
            page: page,
            total: 1,
            subForums: const <ForumDisplaySubForum>[
              ForumDisplaySubForum(
                fid: '52',
                title: '百合会最萌世界杯专版！',
                url: 'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=52&mobile=2',
                iconUrl: 'https://bbs.yamibo.com/data/attachment/common/9a/common_52_icon.gif',
              ),
            ],
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(_buildTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('forum-display-sub-forums')), findsOneWidget);
      expect(find.text('子版块'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.text('百合会最萌世界杯专版！'), findsNothing);

      await tester.tap(
        find.byKey(const Key('forum-display-sub-forums-toggle')),
      );
      await tester.pumpAndSettle();

      expect(find.text('百合会最萌世界杯专版！'), findsOneWidget);

      await tester.tap(find.byKey(const Key('forum-display-sub-forum-52')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isTrue);
      expect(find.text('百合会最萌世界杯专版！'), findsWidgets);
      expect(repository.lastQuery?.fid, '52');
    });

    testWidgets('opens search with the current fid before the list loads', (
      tester,
    ) async {
      final response = Completer<ApiResult<ForumDisplayData>>();
      final repository = _FakeForumDisplayRepository(
        (_, _, _) => response.future,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            forumDisplayRepositoryProvider.overrideWithValue(repository),
          ],
          child: const LocalizedTestApp(
            home: ForumDisplayPage(fid: '33', title: '海域区'),
          ),
        ),
      );
      await tester.pump();

      final searchButton = find.byKey(const Key('forum-display-search-button'));
      expect(searchButton, findsOneWidget);
      expect(tester.widget<IconButton>(searchButton).onPressed, isNotNull);
      await tester.tap(searchButton);
      await tester.pumpAndSettle();

      final searchPage = tester.widget<ForumSearchPage>(
        find.byType(ForumSearchPage),
      );
      expect(searchPage.scope, ForumSearchScope.currentForum);
      expect(searchPage.forumId, '33');
      response.complete(
        ApiSuccess(
          _displayData(fid: '33', page: 1, total: 0, threads: const []),
        ),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('search remains available after the list fails to load', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          _FakeForumDisplayRepository(
            (_, _, _) async => const ApiFailure(
              ApiError(type: ApiErrorType.network, message: 'fixture'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final searchButton = find.byKey(const Key('forum-display-search-button'));
      expect(searchButton, findsOneWidget);
      expect(tester.widget<IconButton>(searchButton).onPressed, isNotNull);
    });

    for (final support in [
      DataCapabilitySupport.unsupported,
      DataCapabilitySupport.unknown,
    ]) {
      testWidgets('hides search when source support is ${support.name}', (
        tester,
      ) async {
        final response = Completer<ApiResult<ForumDisplayData>>();
        await tester.pumpWidget(
          _buildTestApp(
            _FakeForumDisplayRepository(
              (_, _, _) => response.future,
              sourceCapabilities: ForumDisplaySourceCapabilities(
                values: ForumDisplaySourceCapabilities.full.values.withSupport(
                  ForumDisplayCapability.searchEntry,
                  support,
                ),
                paginationPrecision: PaginationPrecision.exact,
              ),
            ),
          ),
        );
        await tester.pump();
        final searchButton = find.byKey(
          const Key('forum-display-search-button'),
        );
        expect(searchButton, findsNothing);
        response.complete(
          ApiSuccess(_displayData(page: 1, total: 0, threads: const [])),
        );
        await tester.pumpAndSettle();
        expect(searchButton, findsNothing);
      });
    }

    testWidgets('a completed read can explicitly disable the search entry', (
      tester,
    ) async {
      final response = Completer<ApiResult<ForumDisplayData>>();
      await tester.pumpWidget(
        _buildTestApp(
          _FakeForumDisplayRepository(
            (_, _, _) => response.future,
            readCapabilities: ForumDisplayReadCapabilities(
              values: ForumDisplaySourceCapabilities.full.values.withSupport(
                ForumDisplayCapability.searchEntry,
                DataCapabilitySupport.unsupported,
              ),
              paginationPrecision: PaginationPrecision.exact,
            ),
          ),
        ),
      );
      await tester.pump();
      final searchButton = find.byKey(const Key('forum-display-search-button'));
      expect(searchButton, findsOneWidget);
      response.complete(
        ApiSuccess(_displayData(page: 1, total: 0, threads: const [])),
      );
      await tester.pumpAndSettle();
      expect(searchButton, findsNothing);
    });

    testWidgets('hides search action when forum fid is empty', (tester) async {
      final repository = _FakeForumDisplayRepository((fid, page, query) async {
        return ApiSuccess(
          _displayData(
            fid: '',
            page: 1,
            total: 1,
            threads: const <ForumThreadSummary>[],
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            forumDisplayRepositoryProvider.overrideWithValue(repository),
          ],
          child: const LocalizedTestApp(
            home: ForumDisplayPage(fid: '', title: ''),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('forum-display-search-button')),
        findsNothing,
      );
    });
  });
}

Widget _buildTestApp(
  ForumDisplayRepository repository, {
  Widget home = const ForumDisplayPage(fid: '2', title: '公告区'),
  ThreadRepository? threadRepository,
  ImageCacheService? imageCacheService,
  _FakeForumFavoriteRepository? favoriteRepository,
  List<riverpod_misc.Override> extraOverrides =
      const <riverpod_misc.Override>[],
}) {
  final overrides = [
    forumDisplayRepositoryProvider.overrideWithValue(repository),
    imageCacheServiceProvider.overrideWithValue(
      imageCacheService ?? _NoopImageCacheService(),
    ),
    if (favoriteRepository != null)
      favoriteForumCommandProvider.overrideWithValue(favoriteRepository),
    if (favoriteRepository != null)
      favoriteForumDirectoryRepositoryProvider.overrideWithValue(
        favoriteRepository.directory,
      ),
    if (threadRepository != null)
      threadRepositoryProvider.overrideWithValue(threadRepository),
    ...extraOverrides,
  ];
  return ProviderScope(
    overrides: overrides,
    child: LocalizedTestApp(home: home),
  );
}

double _statisticsOpacity(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find.descendant(
        of: find.byKey(const Key('forum-display-appbar-stats-fade')),
        matching: find.byType(FadeTransition),
      ),
    )
    .opacity
    .value;

void _expectCardFullyVisible(WidgetTester tester, String tid) {
  final card = find.byKey(Key('forum-thread-$tid'));
  expect(card, findsOneWidget);
  final ancestors = find
      .ancestor(of: card, matching: find.byType(FadeTransition))
      .evaluate()
      .toSet();
  // The route may still animate; only inspect fades inside the list itself.
  final listFades = find
      .descendant(
        of: find.byKey(const Key('forum-display-list')),
        matching: find.byType(FadeTransition),
      )
      .evaluate()
      .where(ancestors.contains);
  for (final element in listFades) {
    expect(
      (element.widget as FadeTransition).opacity.value,
      1,
      reason: 'Ready card content must not start transparent.',
    );
  }
}

ForumDisplayData _displayData({
  String fid = '2',
  required int page,
  required int total,
  required List<ForumThreadSummary> threads,
  int todayPosts = 3,
  int rank = 1,
  List<ForumDisplayTopEntry>? topEntries,
  String? headImageUrl,
  List<ForumDisplaySubForum>? subForums,
  int? lastPage,
  ForumDisplayFavoriteAction favoriteAction =
      ForumDisplayFavoriteAction.unknown,
}) {
  return ForumDisplayData(
    fid: fid,
    forumName: '公告区',
    currentPage: page,
    perPage: 1,
    totalThreads: total,
    headImageUrl: headImageUrl,
    todayPosts: todayPosts,
    rank: rank,
    lastPage: lastPage,
    previousPageUrl: page > 1
        ? 'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&page=${page - 1}&mobile=2'
        : null,
    nextPageUrl: page < (lastPage ?? total)
        ? 'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&page=${page + 1}&mobile=2'
        : null,
    hasMoreOverride: page < (lastPage ?? total),
    favoriteAction: favoriteAction,
    primaryFilters: const <ForumDisplayFilterItem>[
      ForumDisplayFilterItem(
        label: '全部',
        url: 'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&mobile=2',
        isSelected: true,
      ),
      ForumDisplayFilterItem(
        label: '最新',
        url: 'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&filter=lastpost&mobile=2',
      ),
    ],
    typeFilters: const <ForumDisplayFilterItem>[
      ForumDisplayFilterItem(
        label: '公告',
        url: 'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&filter=typeid&typeid=65&mobile=2',
        typeid: '65',
      ),
    ],
    subForums: subForums ?? const <ForumDisplaySubForum>[],
    topEntries:
        topEntries ??
        const <ForumDisplayTopEntry>[
          ForumDisplayTopEntry(
            title: '欢迎光临。',
            url: 'https://bbs.yamibo.com/forum.php?mod=announcement&id=17',
            badgeLabel: '公告',
            isAnnouncement: true,
          ),
        ],
    threads: threads,
  );
}

List<ForumThreadSummary> _manyThreads({
  required String suffix,
  required int count,
  bool includeTagUrl = false,
}) {
  return [
    for (var index = 0; index < count; index++)
      ForumThreadSummary(
        tid: '$suffix-$index',
        subject: '帖子 $suffix-$index',
        author: 'alice',
        replies: index,
        views: 100 + index,
        dateline: 'today',
        excerpt: '用于制造滚动空间的摘要 $index',
        sourceTagName: '長篇連載',
        sourceTagUrl: includeTagUrl
            ? 'https://bbs.yamibo.com/forum.php?mod=forumdisplay&fid=2&filter=typeid&typeid=69&mobile=2'
            : null,
      ),
  ];
}

Future<void> _dragWellPastFilter(WidgetTester tester) async {
  await tester.drag(
    find.byKey(const Key('forum-display-list')),
    const Offset(0, -620),
  );
  await tester.pumpAndSettle();
}

Future<void> _jumpNearBottomAndTap(WidgetTester tester, Finder finder) async {
  await _dragWellPastFilter(tester);
  final position = _scrollPosition(tester);
  position.jumpTo(position.maxScrollExtent);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

double _scrollOffset(WidgetTester tester) {
  return _scrollPosition(tester).pixels;
}

ScrollPosition _scrollPosition(WidgetTester tester) {
  final scrollable = find.descendant(
    of: find.byKey(const Key('forum-display-list')),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  return tester.state<ScrollableState>(scrollable).position;
}

void _expectReturnedToFilterStart(WidgetTester tester, double expectedOffset) {
  expect((_scrollOffset(tester) - expectedOffset).abs(), lessThanOrEqualTo(1));
}

BoxDecoration _decorationAroundText(WidgetTester tester, String text) {
  final decoratedBox = tester.widget<DecoratedBox>(
    find
        .ancestor(of: find.text(text), matching: find.byType(DecoratedBox))
        .first,
  );
  return decoratedBox.decoration as BoxDecoration;
}

BoxDecoration _threadCardShadowDecoration(WidgetTester tester, String tid) {
  final threadFinder = find.byKey(Key('forum-thread-$tid'));
  expect(threadFinder, findsOneWidget);
  final decoratedBoxes = find
      .ancestor(of: threadFinder, matching: find.byType(DecoratedBox))
      .evaluate();
  for (final element in decoratedBoxes) {
    final widget = element.widget as DecoratedBox;
    final decoration = widget.decoration;
    if (decoration is BoxDecoration &&
        decoration.boxShadow?.isNotEmpty == true) {
      return decoration;
    }
  }
  throw StateError('No thread card shadow decoration found.');
}

class _FakeForumDisplayRepository implements ForumDisplayRepository {
  _FakeForumDisplayRepository(
    this._loader, {
    this.sourceCapabilities,
    this.readCapabilities,
  });

  final ForumDisplaySourceCapabilities? sourceCapabilities;
  final ForumDisplayReadCapabilities? readCapabilities;

  final Future<ApiResult<ForumDisplayData>> Function(
    String fid,
    int page,
    ForumDisplayQuery? query,
  )
  _loader;
  ForumDisplayQuery? lastQuery;
  final cachePolicies = <CacheLoadPolicy>[];

  @override
  ForumDisplaySourceCapabilities get capabilities =>
      sourceCapabilities ?? ForumDisplaySourceCapabilities.full;

  @override
  Future<DataReadResult<ForumDisplayData, ForumDisplayReadCapabilities>>
  getForumDisplayByQuery(
    ForumDisplayQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
  }) async {
    lastQuery = query;
    cachePolicies.add(cachePolicy);
    return dataReadResultFromApiResult(
      await _loader(query.fid, query.page, query),
      capabilities: readCapabilities ?? capabilities.toReadCapabilities(),
    );
  }
}

FavoriteForumEntry _favoriteForum({
  required String fid,
  required String favid,
  required String title,
}) {
  return FavoriteForumEntry(
    fid: fid,
    title: title,
    remoteFavoriteId: favid,
    description: '',
    threadCount: 0,
    postCount: 0,
    todayPostCount: 0,
  );
}

class _FakeForumFavoriteRepository implements FavoriteForumCommand {
  _FakeForumFavoriteRepository({List<FavoriteForumEntry>? favoriteForums})
    : directory = _FakeFavoriteForumDirectoryRepository(
        favoriteForums ?? <FavoriteForumEntry>[],
      );

  final _FakeFavoriteForumDirectoryRepository directory;
  final favoriteFids = <String>[];
  final unfavoriteFavids = <String>[];
  final commandRequests = <SetForumFavoriteRequest>[];

  @override
  FavoriteMutationCapabilities get capabilities =>
      allFavoriteMutationCapabilities;

  @override
  Future<DataCommandResult<ForumFavoriteReceipt>> execute(
    SetForumFavoriteRequest request,
  ) async {
    commandRequests.add(request);
    if (request.targetState == FavoriteTargetState.favorited) {
      favoriteFids.add(request.fid);
      return appliedForumFavorite(
        fid: request.fid,
        targetState: request.targetState,
      );
    }
    FavoriteForumEntry? entry;
    for (final item in directory.favoriteForums) {
      if (item.fid == request.fid) {
        entry = item;
        break;
      }
    }
    final favid = entry?.remoteFavoriteId;
    if (favid != null) {
      unfavoriteFavids.add(favid);
    }
    return appliedForumFavorite(
      fid: request.fid,
      targetState: request.targetState,
      remoteFavoriteId: favid,
    );
  }
}

class _FakeFavoriteForumDirectoryRepository
    implements FavoriteForumDirectoryRepository {
  _FakeFavoriteForumDirectoryRepository(this.favoriteForums);

  final List<FavoriteForumEntry> favoriteForums;
  int loadCallCount = 0;

  @override
  FavoriteForumDirectorySourceCapabilities get capabilities =>
      _favoriteForumDirectoryCapabilities;

  @override
  Future<
    DataReadResult<
      FavoriteForumDirectoryData,
      FavoriteForumDirectoryReadCapabilities
    >
  >
  load(
    FavoriteForumDirectoryQuery query, {
    CacheLoadPolicy cachePolicy = CacheLoadPolicy.cacheFirst,
  }) async {
    loadCallCount += 1;
    return DataReadSuccess(
      data: FavoriteForumDirectoryData(items: favoriteForums),
      capabilities: capabilities.toReadCapabilities(),
      metadata: const DataReadMetadata.network(),
    );
  }
}

final _favoriteForumDirectoryCapabilities =
    FavoriteForumDirectorySourceCapabilities(
      values: DataCapabilitySet<FavoriteForumDirectoryCapability>.supported(
        FavoriteForumDirectoryCapability.values,
      ),
    );

class _ProjectionPrefixBatchConversionService
    implements PlainTextBatchConversionService {
  int callCount = 0;

  @override
  Future<List<String>> convertAll({
    required List<String> sources,
    required TextConverter converter,
  }) async {
    callCount += 1;
    return <String>[for (final source in sources) 'T:$source'];
  }
}

class _ProjectionTestConverter implements TextConverter {
  const _ProjectionTestConverter(this.mode);

  @override
  String get id => 'projection-test:${mode.name}';

  @override
  final TextConversionMode mode;

  @override
  Future<String> convertHtml(String html) async => html;
}

class _FixedForumImageDimensionIndex implements ForumImageDimensionIndex {
  const _FixedForumImageDimensionIndex(this.dimensions);

  final ForumImageDimensions? dimensions;

  @override
  Future<ForumImageDimensions?> getBySpec(ForumImageLoadSpec spec) async {
    return dimensions;
  }

  @override
  Future<ForumImageDimensions?> getLastKnownBySpec(
    ForumImageLoadSpec spec,
  ) async {
    return dimensions;
  }

  @override
  Future<void> recordDecodedDimensions({
    required ForumImageLoadSpec spec,
    required Size size,
  }) async {}
}

class _NoopImageCacheService implements ImageCacheService {
  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) async {
    return CachedImageResult(
      success: true,
      cacheKey: request.cacheKey,
      localPath: 'memory://${request.cacheKey}',
      fromCache: true,
    );
  }

  @override
  Future<CachedImageResult?> getCached(String cacheKey) async => null;

  @override
  Future<CachedImageResult> copyProtectedLocalFile(
    ImageCacheLocalCopyRequest request,
  ) async {
    return CachedImageResult(
      success: true,
      cacheKey: request.cacheKey,
      localPath: request.sourcePath,
      fromCache: true,
    );
  }

  @override
  Future<int> calculateUsageBytes({bool includeProtected = false}) async => 0;

  @override
  Future<int> deleteByOwner({
    required ImageCacheOwnerType ownerType,
    required String ownerId,
  }) async => 0;

  @override
  Future<void> pruneToLimit({required int maxBytes}) async {}

  @override
  Future<int> clearUnprotectedByRoles({
    required List<ImageCacheRole> roles,
  }) async {
    return 0;
  }

  @override
  Future<void> clearUnprotected() async {}
}

class _RecordingImageCacheService extends _NoopImageCacheService {
  final requests = <ImageCacheRequest>[];

  @override
  Future<CachedImageResult> ensureCached(ImageCacheRequest request) {
    requests.add(request);
    return super.ensureCached(request);
  }
}

class _FakeThreadRepository implements ThreadRepository {
  @override
  ThreadDetailSourceCapabilities get capabilities =>
      ThreadDetailSourceCapabilities.full;

  @override
  Future<DataReadResult<ThreadDetailData, ThreadDetailReadCapabilities>>
  getThreadDetail({
    required String tid,
    int page = 1,
    ThreadDetailQuery query = const ThreadDetailQuery(),
  }) async {
    return DataReadSuccess(
      data: ThreadDetailData(
        tid: tid,
        fid: '2',
        forumName: '公告区',
        subject: '帖子A',
        author: 'alice',
        replies: 0,
        views: 1,
        currentPage: 1,
        perPage: 20,
        posts: [
          ThreadPost(
            pid: 'p1',
            author: 'alice',
            authorId: '1',
            message: '<p>正文</p>',
            number: 1,
            isFirst: true,
            dateline: 'today',
          ),
        ],
      ),
      capabilities: capabilities.toReadCapabilities(),
      metadata: const DataReadMetadata.network(),
    );
  }
}
