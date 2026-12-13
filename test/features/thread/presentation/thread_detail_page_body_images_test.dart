import 'package:flutter/material.dart';

import '../../../test_support/localized_test_app.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' as riverpod_misc;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y300/app/localization/app_server_content_conversion_provider.dart';
import 'package:y300/app/theme/app_theme.dart';

import 'package:y300/core/network/api_result.dart';
import 'package:y300/features/cache/data/providers/image_cache_providers.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart'
    hide ThreadPostRatingsRepository;
import 'package:y300/features/cache/presentation/widgets/cached_library_image.dart';

import 'package:y300/features/reader_shared/domain/continuous_image/continuous_image.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_converter_factory.dart';
import 'package:y300/features/reader_shared/domain/rich_text/text_conversion/text_conversion_mode.dart';
import 'package:y300/features/thread/domain/models/thread_image_open_models.dart';
import 'package:y300/features/thread/domain/models/thread_image_reader_exit_result.dart';
import 'package:y300/features/thread/presentation/thread_detail_controller.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/thread/presentation/html_rendering/thread_post_html_first_body.dart';
import 'package:y300/features/thread/presentation/thread_image_reader_page.dart';
import 'package:y300/features/thread/presentation/thread_detail_page.dart';
import 'package:y300/features/thread/presentation/thread_detail_state.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_widgets.dart';
import 'package:y300/shared/widgets/forum_cached_avatar.dart';
import 'package:y300/shared/widgets/forum_default_avatar.dart';

import '../test_support/thread_detail_page_test_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ThreadDetailPage', () {
    testWidgets('uses HTML-first body renderer by default', (tester) async {
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>默认旧正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-body-p1')), findsOneWidget);
      expect(find.byType(ThreadPostHtmlBody), findsOneWidget);
      expect(find.byType(ThreadPostHtmlFirstBody), findsOneWidget);
      expect(richTextContaining('默认旧正文'), findsOneWidget);
    });

    testWidgets(
      'HTML-first diagnostic renderer keeps native poll footer separate',
      (tester) async {
        final repository = FakeThreadRepository.withQuery((
          tid,
          page,
          query,
        ) async {
          return ApiSuccess(
            threadDetailTestData(
              tid: tid,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<p>HTML-first 正文</p>'
                      '<div class="showcollapse_box">'
                      '<div class="showcollapse_title">目录</div>'
                      '<div class="showcollapse_content">隐藏内容</div>'
                      '</div>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                  poll: const ThreadPoll(
                    isMultipleChoice: false,
                    summary: '单选投票',
                    options: <ThreadPollOption>[
                      ThreadPollOption(id: '1', label: '投票选项'),
                    ],
                  ),
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(buildThreadDetailTestApp(repository));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(
          find.byKey(const Key('thread-post-html-first-body-p1')),
          findsOneWidget,
        );
        expect(find.byType(ThreadPostHtmlFirstBody), findsOneWidget);
        expect(find.byKey(const Key('thread-poll-card')), findsOneWidget);
        expect(find.text('投票选项'), findsOneWidget);
        expect(richTextContaining('HTML-first 正文'), findsOneWidget);
      },
    );

    testWidgets(
      'HTML-first theme changes reprepare colors without reloading the thread',
      (tester) async {
        var requestCount = 0;
        final repository = FakeThreadRepository.withQuery((
          tid,
          page,
          query,
        ) async {
          requestCount++;
          return ApiSuccess(
            threadDetailTestData(
              tid: tid,
              posts: [
                ThreadPost(
                  pid: 'theme-p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<font id="theme-body" color="black">正文</font>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          buildThreadDetailTestApp(repository, theme: AppTheme.dark()),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        final darkHtml = tester
            .widget<HtmlWidget>(
              find.byKey(const Key('forum-html-renderer-theme-p1')),
            )
            .html;
        final darkBody = const CsslibAuthorColorParser().parseOwn(
          html_parser.parseFragment(darkHtml).querySelector('#theme-body')!,
        );
        expect(darkBody.foreground?.toARGB32(), isNot(0xFF000000));
        expect(requestCount, 1);

        await tester.pumpWidget(
          buildThreadDetailTestApp(repository, theme: AppTheme.light()),
        );
        await tester.pumpAndSettle();

        final lightHtml = tester
            .widget<HtmlWidget>(
              find.byKey(const Key('forum-html-renderer-theme-p1')),
            )
            .html;
        final lightBody = const CsslibAuthorColorParser().parseOwn(
          html_parser.parseFragment(lightHtml).querySelector('#theme-body')!,
        );
        expect(lightBody.foreground?.toARGB32(), 0xFF000000);
        expect(lightHtml, isNot(darkHtml));
        expect(requestCount, 1);
      },
    );

    testWidgets('HTML-first images use project cache requests', (tester) async {
      final imageCacheService = RecordingImageCacheService();
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<p>HTML-first 图片</p>'
                    '<img src="data/attachment/forum/page-1.jpg" width="200" height="120">'
                    '<p>表情 <img src="static/image/smiley/comcom/2.gif" alt=""></p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          imageCacheService: imageCacheService,
        ),
      );
      await pumpThreadBodyUntil(tester, () {
        final roles = imageCacheService.requests.map((request) => request.role);
        return roles.contains(ImageCacheRole.threadInline) &&
            roles.contains(ImageCacheRole.remoteSmiley);
      });

      expect(
        imageCacheService.requests.map((request) => request.role),
        containsAll(<ImageCacheRole>[
          ImageCacheRole.threadInline,
          ImageCacheRole.remoteSmiley,
        ]),
      );
      final threadImage = imageCacheService.requests.firstWhere(
        (request) => request.role == ImageCacheRole.threadInline,
      );
      expect(threadImage.ownerType, ImageCacheOwnerType.thread);
      expect(threadImage.ownerId, '100');
      expect(threadImage.sourceUrl, contains('page-1.jpg'));

      final smiley = imageCacheService.requests.firstWhere(
        (request) => request.role == ImageCacheRole.remoteSmiley,
      );
      expect(smiley.ownerType, ImageCacheOwnerType.sticker);
      expect(smiley.effectiveRetentionClass, ImageRetentionClass.sticky);
      expect(smiley.sourceUrl, contains('static/image/smiley/comcom/2.gif'));
    });

    testWidgets(
      'HTML-first image taps open reader by readable sequence index',
      (tester) async {
        final repository = FakeThreadRepository.withQuery((
          tid,
          page,
          query,
        ) async {
          return ApiSuccess(
            threadDetailTestData(
              tid: tid,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<img src="https://example.com/page-same.jpg">'
                      '<img src="https://example.com/page-same.jpg">'
                      '<p>表情 <img src="static/image/smiley/comcom/2.gif"></p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            imageCacheService: RecordingImageCacheService(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        final secondImage = find.byKey(
          const Key('thread-post-html-first-readable-image-p1-1'),
        );
        await tapVisibleTop(tester, secondImage);
        await pumpThreadUiTransition(tester);

        expect(find.byType(ThreadImageReaderPage), findsOneWidget);
        expect(
          find.byKey(const Key('thread-image-reader-page-view')),
          findsOneWidget,
        );
      },
    );

    testWidgets('image reader return prepares the last read body image', (
      tester,
    ) async {
      final repository = imageReturnRepository(imageReturnMessage());
      await openImageReturnReader(tester, repository);
      final origin = imageReturnScrollable(tester).position.pixels;
      final viewportHeight = tester
          .getSize(
            find.byKey(const Key('thread-detail-list'), skipOffstage: false),
          )
          .height;

      await readImageReturnPages(tester, 9);
      await tester.tapAt(
        tester.getCenter(
          find.byKey(const Key('shared-reader-center-tap-zone')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 330));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.byKey(const Key('shared-reader-top-back-button')));
      await pumpImageReturnTransition(tester);

      expect(find.byType(ThreadImageReaderPage), findsNothing);
      expect(
        tester.getTopLeft(imageReturnBodyImage(9)).dy,
        closeTo(
          tester.getTopLeft(find.byKey(const Key('thread-detail-list'))).dy,
          1,
        ),
      );
      expect(
        imageReturnScrollable(tester).position.pixels,
        greaterThan(origin + viewportHeight),
      );
    });

    testWidgets('image reader system return distinguishes duplicate URLs', (
      tester,
    ) async {
      final repository = imageReturnRepository(
        imageReturnMessage(duplicateFirstPair: true),
      );
      final reader = await openImageReturnReader(tester, repository);
      expect(
        reader.request.group.entries[0].url,
        reader.request.group.entries[1].url,
      );

      await readImageReturnPages(tester, 1);
      await tester.binding.handlePopRoute();
      await pumpImageReturnTransition(tester);

      expect(find.byType(ThreadImageReaderPage), findsNothing);
      final viewportTop = tester
          .getTopLeft(find.byKey(const Key('thread-detail-list')))
          .dy;
      expect(
        tester.getTopLeft(imageReturnBodyImage(1)).dy,
        closeTo(viewportTop, 1),
      );
      expect(
        tester.getTopLeft(imageReturnBodyImage(0)).dy,
        lessThan(viewportTop - 100),
      );
    });

    testWidgets('image reader return without navigation preserves the origin', (
      tester,
    ) async {
      final repository = imageReturnRepository(imageReturnMessage());
      await openImageReturnReader(tester, repository, initialIndex: 2);
      final origin = imageReturnScrollable(tester).position.pixels;
      expect(origin, greaterThan(100));

      await tester.binding.handlePopRoute();
      await pumpImageReturnTransition(tester);

      expect(find.byType(ThreadImageReaderPage), findsNothing);
      expect(
        imageReturnScrollable(tester).position.pixels,
        closeTo(origin, 0.1),
      );
    });

    testWidgets('image reader return positions the body before route removal', (
      tester,
    ) async {
      final repository = imageReturnRepository(imageReturnMessage());
      final reader = await openImageReturnReader(tester, repository);
      await prepareImageReturn(tester, reader, imageReturnResult(reader, 9));

      // The reader still covers the body: return must be ready before it is
      // removed, rather than exposing the old position for a visible frame.
      expect(find.byType(ThreadImageReaderPage), findsOneWidget);
      expect(
        tester.getTopLeft(imageReturnBodyImage(9, skipOffstage: false)).dy,
        closeTo(
          tester
              .getTopLeft(
                find.byKey(
                  const Key('thread-detail-list'),
                  skipOffstage: false,
                ),
              )
              .dy,
          1,
        ),
      );

      await tester.binding.handlePopRoute();
      await pumpImageReturnTransition(tester);
      expect(
        tester.getTopLeft(imageReturnBodyImage(9)).dy,
        closeTo(
          tester.getTopLeft(find.byKey(const Key('thread-detail-list'))).dy,
          1,
        ),
      );
    });

    testWidgets('image reader return rejects malformed and unchanged targets', (
      tester,
    ) async {
      final repository = imageReturnRepository(imageReturnMessage());
      final reader = await openImageReturnReader(
        tester,
        repository,
        initialIndex: 2,
      );
      final origin = imageReturnScrollable(tester).position.pixels;
      final target = imageReturnResult(reader, 9);
      final invalidResults = [
        imageReturnResult(reader, 2),
        ThreadImageReaderExitResult(
          tid: 'other-thread',
          pid: target.pid,
          indexInPost: target.indexInPost,
          cacheKey: target.cacheKey,
          url: target.url,
        ),
        ThreadImageReaderExitResult(
          tid: target.tid,
          pid: 'missing-post',
          indexInPost: target.indexInPost,
          cacheKey: target.cacheKey,
          url: target.url,
        ),
        ThreadImageReaderExitResult(
          tid: target.tid,
          pid: target.pid,
          indexInPost: target.indexInPost,
          cacheKey: 'stale-image-key',
          url: target.url,
        ),
        ThreadImageReaderExitResult(
          tid: target.tid,
          pid: target.pid,
          indexInPost: target.indexInPost,
          cacheKey: target.cacheKey,
          url: 'https://example.com/changed.jpg',
        ),
        ThreadImageReaderExitResult(
          tid: target.tid,
          pid: target.pid,
          indexInPost: 999,
          cacheKey: target.cacheKey,
          url: target.url,
        ),
      ];
      for (final result in invalidResults) {
        await prepareImageReturn(tester, reader, result);
        expect(
          imageReturnScrollable(tester).position.pixels,
          closeTo(origin, 0.1),
        );
      }

      await tester.binding.handlePopRoute();
      await pumpImageReturnTransition(tester);
      expect(
        imageReturnScrollable(tester).position.pixels,
        closeTo(origin, 0.1),
      );
    });

    testWidgets(
      'image reader return preserves origin for a closed fold target',
      (tester) async {
        final repository = imageReturnRepository(
          '<img src="https://example.com/visible.jpg">'
          '<div class="showcollapse_box">'
          '<div class="showcollapse_title">Hidden pages</div>'
          '<div class="showcollapse_content"><img src="https://example.com/hidden.jpg"></div>'
          '</div><p>After the fold</p>',
        );
        final reader = await openImageReturnReader(tester, repository);
        expect(reader.request.group.entries, hasLength(2));
        expect(imageReturnBodyImage(1, skipOffstage: false), findsNothing);
        final origin = imageReturnScrollable(tester).position.pixels;

        await prepareImageReturn(tester, reader, imageReturnResult(reader, 1));
        expect(
          imageReturnScrollable(tester).position.pixels,
          closeTo(origin, 0.1),
        );
        await tester.binding.handlePopRoute();
        await pumpImageReturnTransition(tester);
        expect(
          imageReturnScrollable(tester).position.pixels,
          closeTo(origin, 0.1),
        );
        expect(imageReturnBodyImage(1), findsNothing);
      },
    );

    testWidgets('image reader return rejects a refreshed source snapshot', (
      tester,
    ) async {
      var message = imageReturnMessage();
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        return ApiSuccess(
          threadDetailTestData(tid: tid, posts: [imageReturnPost(message)]),
        );
      });
      final reader = await openImageReturnReader(tester, repository);
      final oldResult = imageReturnResult(reader, 9);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ThreadDetailPage, skipOffstage: false)),
      );
      final controller = container.read(
        threadDetailControllerProvider(
          const ThreadDetailArgs(tid: '100', subject: '测试主题'),
        ).notifier,
      );
      message = imageReturnMessage().replaceAll(
        'page-9.jpg',
        'replacement-9.jpg',
      );
      await controller.refresh();
      await pumpImageReturnTransition(tester);
      final refreshedOrigin = imageReturnScrollable(tester).position.pixels;

      await prepareImageReturn(tester, reader, oldResult);
      expect(
        imageReturnScrollable(tester).position.pixels,
        closeTo(refreshedOrigin, 0.1),
      );
      await tester.binding.handlePopRoute();
      await pumpImageReturnTransition(tester);
      expect(find.byType(ThreadImageReaderPage), findsNothing);
      expect(
        imageReturnScrollable(tester).position.pixels,
        closeTo(refreshedOrigin, 0.1),
      );
    });

    testWidgets('HTML-first smiley taps do not open image reader', (
      tester,
    ) async {
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<p>表情 <img src="static/image/smiley/comcom/2.gif"></p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          imageCacheService: RecordingImageCacheService(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(
        find.byKey(const Key('thread-post-html-first-readable-image-p1-0')),
        findsNothing,
      );
      expect(find.byType(ThreadImageReaderPage), findsNothing);
    });

    testWidgets('visible HTML-first images do not start a second predecode', (
      tester,
    ) async {
      final precacheService = RecordingForumImagePrecacheService();
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<p>HTML-first 图片预热</p>'
                    '<img src="data/attachment/forum/page-1.jpg">'
                    '<p>表情 <img src="static/image/smiley/comcom/2.gif"></p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          forumImagePrecacheService: precacheService,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(precacheService.decodedSpecs, isEmpty);
    });

    testWidgets('production HTML-first renderer avoids post-build predecode', (
      tester,
    ) async {
      final precacheService = RecordingForumImagePrecacheService();
      final repository = FakeThreadRepository.withQuery((
        tid,
        page,
        query,
      ) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<img src="data/attachment/forum/page-1.jpg">',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        buildThreadDetailTestApp(
          repository,
          forumImagePrecacheService: precacheService,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(precacheService.decodedSpecs, isEmpty);
    });

    testWidgets('default svg author avatar uses the local default asset', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                avatarUrl:
                    'https://bbs.yamibo.com/uc_server/data/avatar/noavatar.svg',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pumpAndSettle();

      final avatar = find.byKey(const Key('thread-author-avatar-p1'));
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
    });

    testWidgets('normal author avatar uses avatar cache request', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                avatarUrl: 'https://bbs.yamibo.com/uc_server/data/avatar/000/00/00/01_avatar_small.jpg',
                message: '<p>正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump();
      await tester.pump();

      final avatarImage = tester.widget<CachedLibraryImage>(
        find.descendant(
          of: find.byKey(const Key('thread-author-avatar-p1')),
          matching: find.byType(CachedLibraryImage),
        ),
      );
      expect(avatarImage.request?.role, ImageCacheRole.avatar);
      expect(avatarImage.request?.ownerType, ImageCacheOwnerType.thread);
      expect(avatarImage.request?.ownerId, '1');
      expect(avatarImage.fadeInDuration, ForumCachedAvatar.fadeInDuration);
      expect(
        avatarImage.request?.sourceUrl,
        'https://bbs.yamibo.com/uc_server/data/avatar/000/00/00/01_avatar_small.jpg',
      );
    });

    testWidgets('does not predecode images from a distant built post', (
      tester,
    ) async {
      final imagePrecacheService = RecordingForumImagePrecacheService();
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<img file="data/attachment/forum/page-1.jpg" />'
                    '<p>表情 <img src="static/image/smiley/comcom/2.gif" /></p>'
                    '${List.filled(80, '<p>用于把第二楼推出初始 cacheExtent 的长正文。</p>').join()}',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
              ThreadPost(
                pid: 'p2',
                author: 'bob',
                authorId: '2',
                message: '<img file="data/attachment/forum/page-2.jpg" />',
                number: 2,
                isFirst: false,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: threadDetailTestOverrides(
            repository,
            forumImagePrecacheService: imagePrecacheService,
          ),
          child: const LocalizedTestApp(
            home: ThreadDetailPage(tid: '100', subject: '测试主题'),
          ),
        ),
      );

      await tester.pump();
      await tester.pump();

      expect(
        imagePrecacheService.decodedSpecs.any(
          (spec) => spec.sourceUrl.contains('page-2.jpg'),
        ),
        isFalse,
      );
      expect(imagePrecacheService.decodedSpecs, isEmpty);
      expect(imagePrecacheService.diskSpecs.length, lessThanOrEqualTo(1));
    });

    testWidgets('stretches whole post card segments to the same width', (
      tester,
    ) async {
      final state = ThreadDetailPageState.initial(tid: '100', subject: '测试主题')
          .copyWith(
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>短正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageCacheServiceProvider.overrideWithValue(
              NoopImageCacheService(),
            ),
          ],
          child: LocalizedTestApp(
            home: Scaffold(
              body: ThreadDetailContent(
                state: state,
                imageReferer: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
                onLoadPreviousPage: () {},
                onLoadNextPage: () {},
                onLoadPageNumber: (_) {},
                onOpenAuthorProfile: (_) {},
                onOpenCommentAuthorProfile: (_) {},
                onCopyActionUrl: (_, _) {},
                onOpenPostLink: (_) {},
                onOpenPostActions: (_) {},
                onTogglePollOption: (_, _) {},
                onSubmitPollVote: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final headerWidth = tester
          .getSize(find.byKey(const Key('thread-post-card-p1')))
          .width;
      final bodyWidth = tester
          .getSize(find.byKey(const Key('thread-post-body-p1')))
          .width;
      final footerWidth = tester
          .getSize(find.byKey(const Key('thread-post-footer-p1')))
          .width;

      expect(bodyWidth, headerWidth);
      expect(footerWidth, headerWidth);
    });

    testWidgets('collapsing comments reduces post card height', (tester) async {
      final state = ThreadDetailPageState.initial(tid: '100', subject: '测试主题')
          .copyWith(
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>短正文</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
                comments: const <ThreadPostCommentEntry>[
                  ThreadPostCommentEntry(
                    author: 'alice',
                    message: '第一条点评内容',
                    dateline: 'today',
                  ),
                  ThreadPostCommentEntry(
                    author: 'bob',
                    message: '第二条点评内容',
                    dateline: 'today',
                  ),
                  ThreadPostCommentEntry(
                    author: 'carol',
                    message: '第三条点评内容',
                    dateline: 'today',
                  ),
                ],
              ),
            ],
          );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageCacheServiceProvider.overrideWithValue(
              NoopImageCacheService(),
            ),
          ],
          child: LocalizedTestApp(
            home: Scaffold(
              body: ThreadDetailContent(
                state: state,
                imageReferer: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
                onLoadPreviousPage: () {},
                onLoadNextPage: () {},
                onLoadPageNumber: (_) {},
                onOpenAuthorProfile: (_) {},
                onOpenCommentAuthorProfile: (_) {},
                onCopyActionUrl: (_, _) {},
                onOpenPostLink: (_) {},
                onOpenPostActions: (_) {},
                onTogglePollOption: (_, _) {},
                onSubmitPollVote: (_) {},
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      final expandedHeight = tester
          .getSize(find.byKey(const Key('thread-post-comment-section')))
          .height;

      await tester.tap(find.byKey(const Key('thread-post-comment-header')));
      await tester.pump();

      final collapsedHeight = tester
          .getSize(find.byKey(const Key('thread-post-comment-section')))
          .height;
      expect(collapsedHeight, lessThan(expandedHeight));
      expect(find.text('第一条点评内容'), findsNothing);
    });

    testWidgets(
      'ThreadDetailContent builds reader image request with thread context',
      (tester) async {
        ThreadImageOpenRequest? opened;
        final state = ThreadDetailPageState.initial(tid: '100', subject: '测试主题')
            .copyWith(
              currentPage: 1,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message:
                      '<img file="data/attachment/forum/page-1.jpg" width="200" height="120">'
                      '<img file="data/attachment/forum/page-2.jpg" width="200" height="120">',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              imageCacheServiceProvider.overrideWithValue(
                NoopImageCacheService(),
              ),
            ],
            child: LocalizedTestApp(
              home: Scaffold(
                body: ThreadDetailContent(
                  state: state,
                  imageReferer: 'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
                  onLoadPreviousPage: () {},
                  onLoadNextPage: () {},
                  onLoadPageNumber: (_) {},
                  onOpenAuthorProfile: (_) {},
                  onOpenCommentAuthorProfile: (_) {},
                  onCopyActionUrl: (_, _) {},
                  onOpenPostLink: (_) {},
                  onOpenPostImages: (_, request) => opened = request,
                  onOpenPostActions: (_) {},
                  onTogglePollOption: (_, _) {},
                  onSubmitPollVote: (_) {},
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        expect(find.byType(ThreadPostHtmlBody), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('thread-post-html-first-readable-image-p1-0')),
        );
        await tester.pump();

        final readerRequest = opened;
        expect(readerRequest, isNotNull);
        expect(readerRequest!.tid, '100');
        expect(readerRequest.pid, 'p1');
        expect(readerRequest.postNumber, 1);
        expect(
          readerRequest.referer,
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
        );
        expect(readerRequest.initialIndex, 0);
        expect(readerRequest.group.entries, hasLength(2));
        expect(
          readerRequest.initialEntry?.cacheKey,
          startsWith('thread/inline/'),
        );
        expect(
          readerRequest.initialEntry?.url,
          'https://bbs.yamibo.com/data/attachment/forum/page-1.jpg',
        );
        expect(readerRequest.continuousImages, hasLength(2));
        expect(
          readerRequest.continuousImages.first.sourceKind,
          ContinuousImageSourceKind.threadImageReader,
        );
        expect(
          readerRequest.continuousImages.first.cacheKey,
          readerRequest.initialEntry?.cacheKey,
        );
      },
    );

    testWidgets('opens thread image reader page when tapping post image', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          threadDetailTestData(
            tid: tid,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message:
                    '<img file="data/attachment/forum/page-1.jpg" width="200" height="120">'
                    '<img file="data/attachment/forum/page-2.jpg" width="200" height="120">',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await pumpThreadBodyUntil(
        tester,
        () => find
            .byKey(const Key('thread-post-html-first-readable-image-p1-0'))
            .evaluate()
            .isNotEmpty,
      );
      await waitForThreadEntry(tester);
      await tester.tap(
        find.byKey(const Key('thread-post-html-first-readable-image-p1-0')),
      );
      await pumpThreadUiTransition(tester);

      expect(find.byType(ThreadImageReaderPage), findsOneWidget);
      expect(
        find.byKey(const Key('thread-image-reader-page-view')),
        findsOneWidget,
      );
      expect(find.text('图片阅读'), findsOneWidget);
    });

    testWidgets('renders long text post as one HTML-first body', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 260);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final longParagraph = List.filled(520, '长正文片段').join();
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '长正文帖子',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'long-1',
                author: 'author',
                authorId: '1',
                message: '<p>$longParagraph</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-card-long-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-long-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-long-1-0')), findsNothing);
      expect(find.byType(ThreadPostHtmlBody), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const Key('thread-detail-list')),
          matching: find.byType(SelectionArea),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byType(Scrollable).first,
          matching: find.byType(SelectionArea),
        ),
        findsNothing,
      );
      final bodyRichTexts = tester.widgetList<RichText>(
        find.descendant(
          of: find.byKey(const Key('thread-post-body-long-1')),
          matching: find.byType(RichText),
        ),
      );
      expect(bodyRichTexts, isNotEmpty);
      expect(
        bodyRichTexts.every((text) => text.selectionRegistrar == null),
        isTrue,
      );
    });

    testWidgets('uses one HTML-first body entry for image dense posts', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 260);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final imageHtml = List.generate(
        7,
        (index) =>
            '<img src="static/image/common/none.gif" file="data/attachment/forum/page-$index.jpg" />',
      ).join();
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '55',
            subject: '多图帖子',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: 1,
            lastPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'image-1',
                author: 'author',
                authorId: '1',
                message: '<p>开头</p>$imageHtml<p>结尾</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-card-image-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-image-1')), findsOneWidget);
      expect(find.byKey(const Key('thread-post-body-image-1-0')), findsNothing);
      expect(find.byKey(const Key('thread-post-body-image-1-6')), findsNothing);
      expect(
        find.byKey(
          const Key('thread-post-html-first-readable-image-image-1-0'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('uses current thread page as post image referer', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '30',
            subject: '带图主题',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: page,
            perPage: 20,
            desktopUrl:
                'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=$tid&page=$page',
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<img src="static/image/common/none.gif" file="data/attachment/forum/page-1.jpg" />',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();

      final image = tester.widget<CachedLibraryImage>(
        find.descendant(
          of: find.byKey(
            const Key('thread-post-html-first-readable-image-p1-0'),
          ),
          matching: find.byType(CachedLibraryImage),
        ),
      );
      final request = image.request;
      expect(request, isNotNull);
      expect(
        request!.sourceUrl,
        'https://bbs.yamibo.com/data/attachment/forum/page-1.jpg',
      );
      expect(
        image.referer,
        'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=100&page=1',
      );
    });

    testWidgets('renders comic forum posts without eager shelf parsing', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '30',
            typeid: '398',
            subject: '【测试汉化组】第1话',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>漫画正文</p><img src="https://img.test/1.jpg"/><img src="https://img.test/%E3.jpg"/><a href="thread-100-1-1.html">1</a><a href="thread-101-1-1.html">2</a>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('thread-post-card-p1')), findsOneWidget);
      expect(
        find.byKey(const Key('thread-post-html-first-body-p1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('comic-add-to-shelf-button')), findsNothing);
      expect(find.byKey(const Key('comic-in-shelf-button')), findsNothing);
      expect(find.text('漫画 · 韩国漫画'), findsNothing);
      expect(find.textContaining('漫画候选（评分'), findsNothing);
    });

    testWidgets('hides local shelf entry for fid 49 novel first post', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '49',
            typeid: '293',
            subject: '测试小说帖',
            author: 'alice',
            replies: 0,
            views: 12,
            currentPage: 1,
            perPage: 20,
            posts: [
              ThreadPost(
                pid: 'p1',
                author: 'alice',
                authorId: '1',
                message: '<p>第1章 开始</p>',
                number: 1,
                isFirst: true,
                dateline: 'today',
              ),
            ],
          ),
        );
      });

      final novelRepository = FakeNovelRepository();

      await tester.pumpWidget(
        buildThreadDetailTestApp(repository, novelRepository: novelRepository),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('小说 · 原创'), findsNothing);
      expect(find.byKey(const Key('comic-add-to-shelf-button')), findsNothing);
      expect(find.byKey(const Key('comic-in-shelf-button')), findsNothing);
    });

    testWidgets(
      'keeps comic second-floor content as normal post detail content',
      (tester) async {
        final repository = FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '30',
              typeid: '398',
              subject: '【测试汉化组】第1话',
              author: 'alice',
              replies: 1,
              views: 12,
              currentPage: 1,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice',
                  authorId: '1',
                  message: '<p>前言</p><img src="https://img.test/cover.jpg"/>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
                ThreadPost(
                  pid: 'p2',
                  author: 'alice',
                  authorId: '1',
                  message: '<img src="https://img.test/page-1.jpg"/><img src="https://img.test/page-2.jpg"/>',
                  number: 2,
                  isFirst: false,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(buildThreadDetailTestApp(repository));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.byKey(const Key('thread-post-card-p1')), findsOneWidget);
        expect(
          find.byKey(const Key('thread-post-html-first-body-p1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('comic-add-to-shelf-button')),
          findsNothing,
        );
      },
    );

    testWidgets('opens compact display settings from more menu', (
      tester,
    ) async {
      final repository = FakeThreadRepository((tid, page) async {
        return ApiSuccess(
          ThreadDetailData(
            tid: tid,
            fid: '33',
            subject: '测试主题',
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
        );
      });

      await tester.pumpWidget(buildThreadDetailTestApp(repository));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('thread-detail-display-settings-menu-item')),
        findsOneWidget,
      );

      await tester.tap(find.text('显示设置'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('thread-detail-display-settings-sheet')),
        findsOneWidget,
      );
      final bottomSheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(bottomSheet.showDragHandle, isFalse);
      expect(
        find.byKey(const Key('forum-html-reader-conversion-mode-control')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-conversion-none')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-conversion-simplified')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-conversion-traditional')),
        findsNothing,
      );
      expect(find.text('字号'), findsOneWidget);
      expect(find.text('间隔'), findsOneWidget);
      expect(
        find.byKey(const Key('forum-html-reader-font-scale-slider')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('forum-html-reader-line-height-slider')),
        findsOneWidget,
      );
      final fontScaleSlider = find.descendant(
        of: find.byKey(const Key('forum-html-reader-font-scale-slider')),
        matching: find.byType(Slider),
      );
      final lineHeightSlider = find.descendant(
        of: find.byKey(const Key('forum-html-reader-line-height-slider')),
        matching: find.byType(Slider),
      );
      expect(fontScaleSlider, findsOneWidget);
      expect(lineHeightSlider, findsOneWidget);
      expect(tester.getSize(fontScaleSlider).height, greaterThanOrEqualTo(48));
      expect(
        tester.getCenter(lineHeightSlider).dy -
            tester.getCenter(fontScaleSlider).dy,
        greaterThanOrEqualTo(72),
      );
      expect(
        find.byKey(const Key('forum-html-reader-paragraph-spacing-slider')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-preserve-font-size-switch')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-preserve-color-switch')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-preserve-background-switch')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('forum-html-reader-reset-button')),
        findsNothing,
      );
    });

    testWidgets(
      'legacy conversion preference does not affect production body',
      (tester) async {
        final preferencesRepository = FakeForumHtmlReaderPreferencesRepository(
          ForumHtmlReaderPreferences.defaults().copyWith(
            conversionMode: TextConversionMode.toSimplified,
          ),
        );
        final repository = FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              subject: '測試主题',
              author: 'alice樣',
              replies: 0,
              views: 1,
              currentPage: 1,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: 'alice樣',
                  authorId: '1',
                  message: '<p>正文樣本</p>',
                  number: 1,
                  isFirst: true,
                  dateline: 'today',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            forumHtmlReaderPreferencesRepository: preferencesRepository,
          ),
        );
        await tester.pumpAndSettle();

        expect(richTextContaining('正文樣本'), findsOneWidget);
        expect(find.textContaining('alice樣'), findsOneWidget);
        expect(
          preferencesRepository.current.conversionMode,
          TextConversionMode.toSimplified,
        );

        await tester.tap(find.byKey(const Key('thread-detail-more-menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('显示设置'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('forum-html-reader-conversion-mode-control')),
          findsNothing,
        );
        expect(richTextContaining('正文樣本'), findsOneWidget);
        expect(richTextContaining('正文样本'), findsNothing);
        expect(find.textContaining('alice樣'), findsOneWidget);
        expect(find.textContaining('alice样'), findsNothing);
      },
    );

    testWidgets(
      'manual language mode projects server content without another request',
      (tester) async {
        final historyRecorder = RecordingHistoryVisitRecorder();
        final converter = ThreadProjectionTestConverter(
          TextConversionMode.toTraditional,
        );
        final repository = FakeThreadRepository((tid, page) async {
          return ApiSuccess(
            ThreadDetailData(
              tid: tid,
              fid: '33',
              forumName: '软件区',
              subject: '软件主题',
              author: '发型用户名',
              replies: 0,
              views: 1,
              currentPage: 1,
              perPage: 20,
              posts: [
                ThreadPost(
                  pid: 'p1',
                  author: '发型用户名',
                  authorId: '1',
                  message:
                      '<p>软件内容</p>'
                      '<a href="/home.php?mod=space&amp;uid=1">发型用户名</a>',
                  number: 1,
                  isFirst: true,
                  dateline: '软件时间',
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          buildThreadDetailTestApp(
            repository,
            historyVisitRecorder: historyRecorder,
            additionalOverrides: <riverpod_misc.Override>[
              appServerContentConversionModeProvider.overrideWithValue(
                TextConversionMode.toTraditional,
              ),
              textConverterProvider.overrideWith((ref, mode) => converter),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(appBarTitleText('軟體區'), findsOneWidget);
        expect(find.text('軟體主題'), findsOneWidget);
        expect(richTextContaining('軟體內容'), findsOneWidget);
        expect(find.textContaining('发型用户名'), findsWidgets);
        expect(find.textContaining('髮型用戶名'), findsNothing);
        expect(repository.queryHistory, hasLength(1));
        expect(converter.callCount, 2);
        expect(historyRecorder.drafts, hasLength(1));
        expect(historyRecorder.drafts.single.title, '软件主题');
        expect(historyRecorder.drafts.single.forumName, '软件区');

        await tester.pump();
        expect(converter.callCount, 2);
      },
    );
  });
}
