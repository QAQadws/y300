import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamibo_forum_client/yamibo_forum_client.dart' as forum;
import 'package:y300/core/network/browser_user_agents.dart';
import 'package:y300/core/network/cookie_store.dart';
import 'package:y300/core/network/waf/waf.dart';
import 'package:y300/core/network/yamibo_forum_client_host_adapters.dart';
import 'package:y300/core/network/yamibo/yamibo_http_gateway.dart';
import 'package:y300/core/network/yamibo/yamibo_request_context.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('YamiboHttpGateway', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    _wafHeaderTests();
    _signInRecoveryTests();

    test(
      'injects a browser User-Agent fallback when the caller omits one',
      () async {
        final adapter = _GatewayTestAdapter(textBody: '{}');
        final gateway = _buildGateway(adapter: adapter);

        await gateway.getJson(
          Uri.parse(
            'https://bbs.yamibo.com/api/mobile/index.php?module=profile',
          ),
          context: const YamiboRequestContext(
            kind: YamiboRequestKind.api,
            operation: 'profile',
            module: 'profile',
          ),
        );

        final ua = adapter.lastHeaders['User-Agent'] as String?;
        expect(ua, isNotNull);
        expect(ua, contains('Mozilla/5.0'));
      },
    );

    test('does not override a caller-supplied User-Agent', () async {
      final adapter = _GatewayTestAdapter(textBody: 'ok');
      final gateway = _buildGateway(adapter: adapter);

      await gateway.getText(
        Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.html,
          operation: 'forum.home.html',
        ),
        headers: const <String, String>{'User-Agent': 'CustomAgent/1.0'},
      );

      expect(adapter.lastHeaders['User-Agent'], 'CustomAgent/1.0');
    });

    test(
      'reports the final URI supplied by an auto-following transport',
      () async {
        final siteOrigin = Uri.parse('https://bbs.yamibo.com');
        final requestUri = siteOrigin.resolve('/forum.php?mod=redirect');
        final finalUri = siteOrigin.resolve('/thread-100-3-1.html');
        final adapter = _GatewayTestAdapter.scripted([
          _ScriptedResponse(
            textBody: 'ok',
            redirects: [RedirectRecord(301, 'GET', finalUri)],
          ),
        ]);

        final result = await _buildGateway(adapter: adapter).getText(
          requestUri,
          context: const YamiboRequestContext(
            kind: YamiboRequestKind.html,
            operation: 'thread.post.locate',
          ),
        );

        expect(adapter.requests.single.uri, requestUri);
        expect(result.dataOrNull?.uri, finalUri);
      },
    );

    test('real redirect keeps the mobile UA and exposes its final URI', () async {
      // Flutter's test binding replaces HttpClient with a 400 response.
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final siteOrigin = Uri.parse('http://127.0.0.1:${server.port}');
      final finalUri = siteOrigin.resolve(
        '/forum.php?mod=viewthread&tid=100&page=3&ordertype=1',
      );
      final userAgents = <String?>[];
      server.listen((request) async {
        userAgents.add(request.headers.value(HttpHeaders.userAgentHeader));
        if (request.uri.queryParameters['goto'] == 'findpost') {
          request.response.statusCode = HttpStatus.movedPermanently;
          request.response.headers.set(HttpHeaders.locationHeader, finalUri);
        } else {
          request.response.headers.contentType = ContentType.html;
          request.response.write(_mobileFloorHtml);
        }
        await request.response.close();
      });
      final gateway = YamiboHttpGateway(
        cookieStore: CookieStore(),
        logger: Logger(
          printer: SimplePrinter(colors: false),
          output: _MemoryLogOutput(),
          filter: ProductionFilter(),
          level: Level.trace,
        ),
        dio: Dio(
          BaseOptions(
            followRedirects: true,
            validateStatus: (status) =>
                status != null && status >= 200 && status < 400,
          ),
        ),
        siteUri: siteOrigin,
      );
      final network = Y300ForumClientNetworkAdapter(
        gateway: gateway,
        apiOrigin: siteOrigin.resolve('/api/mobile/index.php'),
        siteOrigin: siteOrigin,
        resourceUserAgent: BrowserUserAgents.mobile,
      );
      final client = forum.YamiboForumClientBuilder(
        config: forum.ForumClientConfig(
          siteOrigin: siteOrigin,
          apiOrigin: siteOrigin.resolve('/api/mobile/index.php'),
          userAgent: BrowserUserAgents.mobile,
        ),
        network: network,
      ).buildStandardClient();

      final result = await client.locatePost(
        const forum.ThreadPostLocationQuery(tid: '100', pid: '200'),
      );

      expect(
        result.dataOrNull?.resolvedUri,
        finalUri.replace(
          queryParameters: {...finalUri.queryParameters, 'mobile': '2'},
        ),
        reason:
            'failure=${result.failureOrNull?.code} requests=${userAgents.length}',
      );
      expect(userAgents, [BrowserUserAgents.mobile, BrowserUserAgents.mobile]);
    });

    test(
      'getText attaches cookies, saves set-cookie, and logs string length',
      () async {
        final adapter = _GatewayTestAdapter(
          textBody: '<html>ok</html>',
          setCookie: const <String>['auth=after; Path=/; HttpOnly'],
        );
        final logOutput = _MemoryLogOutput();
        final cookieStore = CookieStore();
        final uri = Uri.parse('https://bbs.yamibo.com/index.php?mobile=2');
        await cookieStore.saveFromSetCookie(uri, const <String>[
          'auth=before; Path=/; HttpOnly',
        ]);

        final gateway = _buildGateway(
          adapter: adapter,
          cookieStore: cookieStore,
          logOutput: logOutput,
        );

        final result = await gateway.getText(
          uri,
          context: const YamiboRequestContext(
            kind: YamiboRequestKind.html,
            operation: 'forum.home.chrome',
          ),
        );

        expect(
          result.isSuccess,
          isTrue,
          reason: '${result.errorOrNull?.message} ${result.errorOrNull?.raw}',
        );
        expect(result.dataOrNull?.body, '<html>ok</html>');
        expect(adapter.lastHeaders['Cookie'], 'auth=before');
        expect(await cookieStore.readCookieHeader(uri), 'auth=after');
        expect(
          logOutput.lines.join('\n'),
          contains(
            '[YamiboHTTP][html][forum.home.chrome] GET '
            'https://bbs.yamibo.com/index.php?mobile=2 -> 200',
          ),
        );
        expect(logOutput.lines.join('\n'), contains('requestId=yhttp-1'));
        expect(logOutput.lines.join('\n'), contains('body=String(length=15)'));
      },
    );

    test('getBytes logs imageProbe context and bytes length', () async {
      final adapter = _GatewayTestAdapter(bytesBody: const <int>[1, 2, 3, 4]);
      final logOutput = _MemoryLogOutput();
      final gateway = _buildGateway(adapter: adapter, logOutput: logOutput);

      final result = await gateway.getBytes(
        Uri.parse('https://bbs.yamibo.com/data/attachment/block/banner.jpg'),
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.imageProbe,
          operation: 'forum.home.carouselProbe',
          module: 'forum',
          pageKind: 'home',
        ),
      );

      expect(
        result.isSuccess,
        isTrue,
        reason: '${result.errorOrNull?.message} ${result.errorOrNull?.raw}',
      );
      expect(result.dataOrNull?.body, const <int>[1, 2, 3, 4]);
      expect(
        logOutput.lines.join('\n'),
        contains('[YamiboHTTP][imageProbe][forum.home.carouselProbe] GET'),
      );
      expect(logOutput.lines.join('\n'), contains('requestId=yhttp-1'));
      expect(logOutput.lines.join('\n'), contains('body=Bytes(length=4)'));
    });

    test(
      'streams image resources and restores the image-signature prefix',
      () async {
        final bytes = <int>[
          0x89,
          0x50,
          0x4e,
          0x47,
          0x0d,
          0x0a,
          0x1a,
          0x0a,
          ...List<int>.generate(9000, (index) => index & 0xff),
        ];
        final adapter = _GatewayTestAdapter(
          bytesBody: bytes,
          contentType: 'image/png',
        );
        final gateway = _buildGateway(adapter: adapter);

        final result = await gateway.openImageResource(
          Uri.parse('https://bbs.yamibo.com/data/attachment/image.png'),
          referer: Uri.parse(
            'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=1',
          ),
          userAgent: BrowserUserAgents.desktop,
        );
        final received = await result.dataOrNull!.content
            .expand((chunk) => chunk)
            .toList();

        expect(received, bytes);
        expect(result.dataOrNull?.fileExtension, '.png');
        expect(adapter.fetchCount, 1);
      },
    );

    for (final scenario
        in const <({String name, String? cacheControl, Duration lifetime})>[
          (name: 'default', cacheControl: null, lifetime: Duration(days: 7)),
          (
            name: 'max-age',
            cacheControl: 'max-age=90',
            lifetime: Duration(seconds: 90),
          ),
          (name: 'no-cache', cacheControl: 'no-cache', lifetime: Duration.zero),
          (name: 'no-store', cacheControl: 'no-store', lifetime: Duration.zero),
        ]) {
      test('image resource cache lifetime honors ${scenario.name}', () async {
        final adapter = _GatewayTestAdapter.scripted(<_ScriptedResponse>[
          _ScriptedResponse(
            bytesBody: const <int>[0xff, 0xd8, 0xff, 0xe0],
            contentType: 'image/jpeg',
            headers: <String, List<String>>{
              if (scenario.cacheControl case final cacheControl?)
                'cache-control': <String>[cacheControl],
            },
          ),
        ]);
        final gateway = _buildGateway(adapter: adapter);
        final before = DateTime.now();
        final result = await gateway.openImageResource(
          Uri.parse('https://bbs.yamibo.com/data/attachment/image.jpg'),
          referer: Uri.parse('https://bbs.yamibo.com/forum.php?mod=viewthread'),
          userAgent: BrowserUserAgents.desktop,
        );
        final after = DateTime.now();

        expect(result.isSuccess, isTrue);
        final response = result.dataOrNull!;
        expect(
          response.validUntil.microsecondsSinceEpoch,
          inInclusiveRange(
            before.add(scenario.lifetime).microsecondsSinceEpoch,
            after.add(scenario.lifetime).microsecondsSinceEpoch,
          ),
        );
        await response.content.drain<void>();
      });
    }

    test(
      'accepts a signature-proven dynamic image with a misleading MIME type',
      () async {
        const bytes = <int>[0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10];
        final adapter = _GatewayTestAdapter(
          bytesBody: bytes,
          contentType: 'text/html; charset=utf-8',
        );
        final gateway = _buildGateway(adapter: adapter);

        final result = await gateway.openImageResource(
          Uri.parse(
            'https://bbs.yamibo.com/forum.php?mod=image&aid=1&type=fixnone',
          ),
          referer: Uri.parse(
            'https://bbs.yamibo.com/forum.php?mod=ajax&action=imagelist',
          ),
          userAgent: BrowserUserAgents.desktop,
        );
        final response = result.dataOrNull;

        expect(result.isSuccess, isTrue);
        expect(
          await response!.content.expand((chunk) => chunk).toList(),
          bytes,
        );
        expect(response.fileExtension, '.jpg');
      },
    );

    test('resource 405 triggers one WAF recovery before streaming', () async {
      final uri = Uri.parse('https://bbs.yamibo.com/data/attachment/image.jpg');
      final cookieStore = CookieStore();
      await cookieStore.saveCookies(uri, const <String, String>{
        'EeqY_2132_auth': 'confirmed-auth',
      });
      final adapter = _GatewayTestAdapter.scripted(const <_ScriptedResponse>[
        _ScriptedResponse(
          statusCode: 405,
          textBody: 'Method Not Allowed',
          setCookie: <String>['EeqY_2132_auth=deleted; Max-Age=0; Path=/'],
        ),
        _ScriptedResponse(
          bytesBody: <int>[0xff, 0xd8, 0xff, 0x00],
          contentType: 'image/jpeg',
        ),
      ]);
      final coordinator = WafChallengeRecoveryCoordinator(
        retryCooldown: Duration.zero,
      );
      var launchCount = 0;
      coordinator.attachLauncher((request) async {
        launchCount += 1;
        expect(request.evidence, WafChallengeEvidence.httpStatus405);
        return WafChallengeRecoveryResult.verified;
      });
      final gateway = _buildGateway(
        adapter: adapter,
        cookieStore: cookieStore,
        wafChallengeRecoveryCoordinator: coordinator,
      );

      final result = await gateway.openImageResource(
        uri,
        referer: Uri.parse('https://bbs.yamibo.com/'),
        userAgent: BrowserUserAgents.desktop,
      );

      final bytes = await result.dataOrNull!.content
          .expand((chunk) => chunk)
          .toList();
      expect(bytes, const <int>[0xff, 0xd8, 0xff, 0x00]);
      expect(adapter.fetchCount, 2);
      expect(launchCount, 1);
      expect(
        await cookieStore.readCookieMap(uri),
        containsPair('EeqY_2132_auth', 'confirmed-auth'),
      );
    });

    test(
      'resource redirects isolate Cookie, Referer query, and ETag by host',
      () async {
        final adapter = _GatewayTestAdapter.scripted(<_ScriptedResponse>[
          const _ScriptedResponse(
            statusCode: 302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://cdn.example.invalid/final-image.jpg',
              ],
            },
          ),
          const _ScriptedResponse(
            bytesBody: <int>[0xff, 0xd8, 0xff],
            contentType: 'image/jpeg',
          ),
        ]);
        final cookies = CookieStore();
        await cookies.saveCookies(
          Uri.parse('https://bbs.yamibo.com/'),
          const <String, String>{'sid': 'secret'},
        );
        final gateway = _buildGateway(adapter: adapter, cookieStore: cookies);

        final result = await gateway.openImageResource(
          Uri.parse('https://bbs.yamibo.com/redirect.jpg'),
          referer: Uri.parse(
            'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=1',
          ),
          userAgent: BrowserUserAgents.desktop,
          ifNoneMatch: 'private-etag',
        );

        expect(result.isSuccess, isTrue);
        expect(adapter.requests, hasLength(2));
        expect(adapter.requests.first.headers['Cookie'], 'sid=secret');
        expect(
          adapter.requests.first.headers['Referer'],
          'https://bbs.yamibo.com/forum.php?mod=viewthread&tid=1',
        );
        expect(adapter.requests.first.headers['If-None-Match'], 'private-etag');
        expect(adapter.requests.last.headers.containsKey('Cookie'), isFalse);
        expect(
          adapter.requests.last.headers['Referer'],
          'https://bbs.yamibo.com/forum.php',
        );
        expect(
          adapter.requests.last.headers.containsKey('If-None-Match'),
          isFalse,
        );
      },
    );

    test(
      'resource script-shaped 200 is rejected without WAF recovery',
      () async {
        final adapter = _GatewayTestAdapter.scripted(<_ScriptedResponse>[
          const _ScriptedResponse(
            textBody: '<html><script>var arg1="fixture";</script></html>',
            contentType: 'text/html',
          ),
        ]);
        var launchCount = 0;
        final coordinator =
            WafChallengeRecoveryCoordinator(retryCooldown: Duration.zero)
              ..attachLauncher((_) async {
                launchCount += 1;
                return WafChallengeRecoveryResult.verified;
              });
        final gateway = _buildGateway(
          adapter: adapter,
          wafChallengeRecoveryCoordinator: coordinator,
        );

        final result = await gateway.openImageResource(
          Uri.parse('https://bbs.yamibo.com/data/attachment/image.jpg'),
          referer: Uri.parse('https://bbs.yamibo.com/'),
          userAgent: BrowserUserAgents.desktop,
        );
        expect(result.errorOrNull?.code, 'resource_is_not_image');
        expect(adapter.fetchCount, 1);
        expect(launchCount, 0);
      },
    );

    test('postFormFields preserves duplicate form field names', () async {
      final adapter = _GatewayTestAdapter(textBody: 'ok');
      final gateway = _buildGateway(adapter: adapter);

      final result = await gateway.postFormFields(
        Uri.parse('https://bbs.yamibo.com/forum.php?mod=misc&action=votepoll'),
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.html,
          operation: 'thread.poll.vote',
        ),
        data: const <MapEntry<String, String>>[
          MapEntry<String, String>('formhash', 'fh_poll'),
          MapEntry<String, String>('pollanswers[]', '1'),
          MapEntry<String, String>('pollanswers[]', '2'),
        ],
      );

      expect(result.isSuccess, isTrue);
      expect(
        adapter.lastRequestBody,
        'formhash=fh_poll&pollanswers%5B%5D=1&pollanswers%5B%5D=2',
      );
      expect(adapter.lastHeaders[Headers.contentTypeHeader], contains('form'));
    });

    test('getText failure keeps statusCode and logs the failure', () async {
      final adapter = _GatewayTestAdapter(statusCode: 503, textBody: 'down');
      final logOutput = _MemoryLogOutput();
      final gateway = _buildGateway(adapter: adapter, logOutput: logOutput);

      final result = await gateway.getText(
        Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.html,
          operation: 'forum.home.chrome',
        ),
      );

      expect(result.isFailure, isTrue);
      expect(result.errorOrNull?.statusCode, 503);
      expect(logOutput.lines.join('\n'), contains('-> failed 503'));
      expect(logOutput.lines.join('\n'), contains('requestId=yhttp-1'));
    });

    test(
      'does not classify a script-shaped HTTP 200 response as WAF',
      () async {
        final adapter = _GatewayTestAdapter.scripted(const <_ScriptedResponse>[
          _ScriptedResponse(
            textBody:
                "<html><script>var arg1='ABC';document.cookie="
                "'acw_sc__v2=pass';</script></html>",
          ),
        ]);
        final coordinator = WafChallengeRecoveryCoordinator(
          retryCooldown: Duration.zero,
        );
        var launchCount = 0;
        coordinator.attachLauncher((_) async {
          launchCount += 1;
          return WafChallengeRecoveryResult.verified;
        });
        final gateway = _buildGateway(
          adapter: adapter,
          wafChallengeRecoveryCoordinator: coordinator,
        );

        final result = await gateway.getText(
          Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
          context: const YamiboRequestContext(
            kind: YamiboRequestKind.html,
            operation: 'forum.home.html',
          ),
        );

        expect(result.dataOrNull?.body, contains('var arg1'));
        expect(adapter.fetchCount, 1);
        expect(launchCount, 0);
      },
    );

    test('treats a GET 405 as a one-time suspected challenge', () async {
      final adapter = _GatewayTestAdapter.scripted(const <_ScriptedResponse>[
        _ScriptedResponse(statusCode: 405, textBody: 'Method Not Allowed'),
        _ScriptedResponse(textBody: '<html>recovered</html>'),
      ]);
      final coordinator =
          WafChallengeRecoveryCoordinator(retryCooldown: Duration.zero)
            ..attachLauncher((request) async {
              expect(request.evidence, WafChallengeEvidence.httpStatus405);
              return WafChallengeRecoveryResult.verified;
            });
      final gateway = _buildGateway(
        adapter: adapter,
        wafChallengeRecoveryCoordinator: coordinator,
      );

      final result = await gateway.getText(
        Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.html,
          operation: 'forum.home.html',
        ),
      );

      expect(result.dataOrNull?.body, '<html>recovered</html>');
      expect(adapter.fetchCount, 2);
    });

    test('sign command disables WAF replay through the package bridge', () async {
      final adapter = _GatewayTestAdapter.scripted(const <_ScriptedResponse>[
        _ScriptedResponse(statusCode: 405, textBody: 'Method Not Allowed'),
        _ScriptedResponse(textBody: 'unexpected second submission'),
      ]);
      final logOutput = _MemoryLogOutput();
      var recoveryCalls = 0;
      final coordinator =
          WafChallengeRecoveryCoordinator(retryCooldown: Duration.zero)
            ..attachLauncher((_) async {
              recoveryCalls += 1;
              return WafChallengeRecoveryResult.verified;
            });
      final gateway = _buildGateway(
        adapter: adapter,
        logOutput: logOutput,
        wafChallengeRecoveryCoordinator: coordinator,
      );
      final network = Y300ForumClientNetworkAdapter(
        gateway: gateway,
        apiOrigin: Uri.parse('https://bbs.yamibo.com/api/mobile/index.php'),
        siteOrigin: Uri.parse('https://bbs.yamibo.com'),
        resourceUserAgent: BrowserUserAgents.mobile,
      );

      final result = await network.send(
        forum.ForumRequest(
          method: forum.ForumRequestMethod.get,
          uri: Uri.parse(
            'https://bbs.yamibo.com/plugin.php?id=zqlj_sign&sign=opaque-fixture-value',
          ),
          context: const forum.ForumRequestContext(
            operation: 'daily_sign_in.submit',
          ),
          followRedirects: false,
          allowWafReplay: false,
        ),
      );

      expect(
        result,
        isA<forum.ForumTransportError<forum.ForumResponse<Object?>>>(),
      );
      expect(adapter.fetchCount, 1);
      expect(adapter.requests.single.followRedirects, isFalse);
      expect(recoveryCalls, 0);
      expect(
        logOutput.lines.join('\n'),
        isNot(contains('opaque-fixture-value')),
      );
    });

    test('sign transport errors exclude the one-use value', () async {
      final signUri = Uri.parse(
        'https://bbs.yamibo.com/plugin.php?id=zqlj_sign&sign=opaque-fixture-value',
      );
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
                message: 'connection failed for opaque-fixture-value',
                error: 'opaque-fixture-value',
              ),
            ),
          ),
        );
      final logOutput = _MemoryLogOutput();
      final gateway = YamiboHttpGateway(
        cookieStore: CookieStore(),
        logger: Logger(
          printer: SimplePrinter(colors: false),
          output: logOutput,
          filter: ProductionFilter(),
          level: Level.trace,
        ),
        dio: dio,
      );

      final result = await gateway.getText(
        signUri,
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.html,
          operation: 'daily_sign_in.submit',
        ),
        followRedirects: false,
        allowWafReplay: false,
      );

      expect(result.isFailure, isTrue);
      expect(
        result.errorOrNull?.message,
        isNot(contains('opaque-fixture-value')),
      );
      expect(result.errorOrNull?.raw, isNull);
      expect(
        logOutput.lines.join('\n'),
        isNot(contains('opaque-fixture-value')),
      );
    });

    test('sign command does not follow a redirect through the bridge', () async {
      final adapter = _GatewayTestAdapter.scripted(const <_ScriptedResponse>[
        _ScriptedResponse(
          statusCode: 302,
          headers: <String, List<String>>{
            'location': <String>['/plugin.php?id=zqlj_sign'],
          },
        ),
        _ScriptedResponse(textBody: 'unexpected redirected GET'),
      ]);
      final network = Y300ForumClientNetworkAdapter(
        gateway: _buildGateway(adapter: adapter),
        apiOrigin: Uri.parse('https://bbs.yamibo.com/api/mobile/index.php'),
        siteOrigin: Uri.parse('https://bbs.yamibo.com'),
        resourceUserAgent: BrowserUserAgents.mobile,
      );

      final result = await network.send(
        forum.ForumRequest(
          method: forum.ForumRequestMethod.get,
          uri: Uri.parse(
            'https://bbs.yamibo.com/plugin.php?id=zqlj_sign&sign=opaque-fixture-value',
          ),
          context: const forum.ForumRequestContext(
            operation: 'daily_sign_in.submit',
          ),
          followRedirects: false,
          allowWafReplay: false,
        ),
      );

      expect(
        result,
        isA<forum.ForumTransportSuccess<forum.ForumResponse<Object?>>>(),
      );
      final response =
          (result as forum.ForumTransportSuccess<forum.ForumResponse<Object?>>)
              .response;
      expect(response.statusCode, 302);
      expect(adapter.requests.single.followRedirects, isFalse);
      expect(adapter.fetchCount, 1);
    });

    test(
      'native clearance probe classifies a WAF 405 without opening recovery',
      () async {
        final adapter = _GatewayTestAdapter(
          statusCode: 405,
          textBody: 'Method Not Allowed',
        );
        final coordinator = WafChallengeRecoveryCoordinator(
          retryCooldown: Duration.zero,
        );
        var launchCount = 0;
        coordinator.attachLauncher((_) async {
          launchCount += 1;
          return WafChallengeRecoveryResult.verified;
        });
        final gateway = _buildGateway(
          adapter: adapter,
          wafChallengeRecoveryCoordinator: coordinator,
        );

        final result = await gateway.probeWafChallengeClearance(
          Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
          userAgent: 'probe-agent',
        );

        expect(result, WafChallengeClearance.challenged);
        expect(adapter.fetchCount, 1);
        expect(launchCount, 0);
        expect(adapter.lastHeaders['User-Agent'], 'probe-agent');
      },
    );

    test(
      'native clearance probe accepts normal HTML and preserves cookies',
      () async {
        final cookieStore = CookieStore();
        final uri = Uri.parse('https://bbs.yamibo.com/index.php?mobile=2');
        await cookieStore.saveCookies(uri, const <String, String>{
          'EeqY_2132_auth': 'confirmed-auth',
        });
        final adapter = _GatewayTestAdapter(
          textBody: '<html><body>forum home</body></html>',
          setCookie: <String>['acw_sc__v2=probe-pass; Path=/'],
        );
        final gateway = _buildGateway(
          adapter: adapter,
          cookieStore: cookieStore,
        );

        final result = await gateway.probeWafChallengeClearance(
          uri,
          userAgent: 'probe-agent',
        );

        expect(result, WafChallengeClearance.cleared);
        expect(adapter.lastHeaders['Cookie'], contains('confirmed-auth'));
        expect(adapter.lastHeaders['User-Agent'], 'probe-agent');
        expect(
          await cookieStore.readCookieMap(uri),
          containsPair('EeqY_2132_auth', 'confirmed-auth'),
        );
        expect(
          await cookieStore.readCookieMap(uri),
          isNot(contains('acw_sc__v2')),
        );
      },
    );

    test(
      'native clearance probe ignores script-shaped HTTP 200 content',
      () async {
        final adapter = _GatewayTestAdapter(
          textBody:
              "<html><script>var arg1='ABC';document.cookie='acw_sc__v2=x';"
              '</script></html>',
        );
        final gateway = _buildGateway(adapter: adapter);

        final result = await gateway.probeWafChallengeClearance(
          Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
          userAgent: 'probe-agent',
        );

        expect(result, WafChallengeClearance.cleared);
      },
    );

    test(
      'native clearance probe treats server errors as inconclusive',
      () async {
        final gateway = _buildGateway(
          adapter: _GatewayTestAdapter(statusCode: 503, textBody: 'down'),
        );

        final result = await gateway.probeWafChallengeClearance(
          Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
          userAgent: 'probe-agent',
        );

        expect(result, WafChallengeClearance.inconclusive);
      },
    );

    test('treats a POST 405 as WAF and replays it once', () async {
      final adapter = _GatewayTestAdapter.scripted(const <_ScriptedResponse>[
        _ScriptedResponse(statusCode: 405, textBody: 'Method Not Allowed'),
        _ScriptedResponse(textBody: 'posted'),
      ]);
      final coordinator = WafChallengeRecoveryCoordinator(
        retryCooldown: Duration.zero,
      );
      var launchCount = 0;
      coordinator.attachLauncher((_) async {
        launchCount += 1;
        return WafChallengeRecoveryResult.verified;
      });
      final gateway = _buildGateway(
        adapter: adapter,
        wafChallengeRecoveryCoordinator: coordinator,
      );

      final result = await gateway.postForm(
        Uri.parse('https://bbs.yamibo.com/forum.php?mod=example'),
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.html,
          operation: 'example.post',
        ),
        data: const <String, String>{'value': '1'},
      );

      expect(result.dataOrNull?.body, 'posted');
      expect(adapter.fetchCount, 2);
      expect(launchCount, 1);
    });

    test('multipart WAF replay rebuilds the request body', () async {
      final adapter = _GatewayTestAdapter.scripted(const <_ScriptedResponse>[
        _ScriptedResponse(statusCode: 405, textBody: 'Method Not Allowed'),
        _ScriptedResponse(textBody: '42'),
      ]);
      final coordinator = WafChallengeRecoveryCoordinator(
        retryCooldown: Duration.zero,
      )..attachLauncher((_) async => WafChallengeRecoveryResult.verified);
      final gateway = _buildGateway(
        adapter: adapter,
        wafChallengeRecoveryCoordinator: coordinator,
      );
      var factoryCalls = 0;

      final result = await gateway.postMultipartFactory(
        Uri.parse(
          'https://bbs.yamibo.com/api/mobile/index.php?module=forumupload',
        ),
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.resource,
          operation: 'attachment.upload',
          module: 'forumupload',
        ),
        dataFactory: () {
          factoryCalls += 1;
          return FormData.fromMap(<String, Object>{
            'attempt': factoryCalls.toString(),
            'Filedata': MultipartFile.fromBytes(<int>[
              factoryCalls,
            ], filename: 'fixture.jpg'),
          });
        },
        options: Options(responseType: ResponseType.plain),
      );

      expect(result.dataOrNull?.body, '42');
      expect(adapter.fetchCount, 2);
      expect(factoryCalls, 2);
    });

    test(
      'does not loop when the retried request is still challenged',
      () async {
        final adapter = _GatewayTestAdapter(
          statusCode: 405,
          textBody: 'Method Not Allowed',
        );
        final coordinator = WafChallengeRecoveryCoordinator(
          retryCooldown: Duration.zero,
        );
        var launchCount = 0;
        coordinator.attachLauncher((_) async {
          launchCount += 1;
          return WafChallengeRecoveryResult.verified;
        });
        final gateway = _buildGateway(
          adapter: adapter,
          wafChallengeRecoveryCoordinator: coordinator,
        );

        final result = await gateway.getText(
          Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
          context: const YamiboRequestContext(
            kind: YamiboRequestKind.html,
            operation: 'forum.home.html',
          ),
        );

        expect(result.isFailure, isTrue);
        expect(result.errorOrNull?.code, 'security_challenge_persisted');
        expect(adapter.fetchCount, 2);
        expect(launchCount, 1);
      },
    );

    test('challenge responses cannot delete an existing auth cookie', () async {
      final uri = Uri.parse('https://bbs.yamibo.com/index.php?mobile=2');
      final cookieStore = CookieStore();
      await cookieStore.saveCookies(uri, const <String, String>{
        'EeqY_2132_auth': 'confirmed-auth',
      });
      final adapter = _GatewayTestAdapter.scripted(const <_ScriptedResponse>[
        _ScriptedResponse(
          statusCode: 405,
          textBody: 'Method Not Allowed',
          setCookie: <String>['EeqY_2132_auth=deleted; Max-Age=0; Path=/'],
        ),
        _ScriptedResponse(textBody: '<html>recovered</html>'),
      ]);
      final coordinator = WafChallengeRecoveryCoordinator(
        retryCooldown: Duration.zero,
      )..attachLauncher((_) async => WafChallengeRecoveryResult.verified);
      final gateway = _buildGateway(
        adapter: adapter,
        cookieStore: cookieStore,
        wafChallengeRecoveryCoordinator: coordinator,
      );

      final result = await gateway.getText(
        uri,
        context: const YamiboRequestContext(
          kind: YamiboRequestKind.html,
          operation: 'forum.home.html',
        ),
      );

      expect(result.isSuccess, isTrue);
      expect(
        await cookieStore.readCookieMap(uri),
        containsPair('EeqY_2132_auth', 'confirmed-auth'),
      );
      expect(adapter.lastHeaders['Cookie'], contains('confirmed-auth'));
    });
  });
}

void _wafHeaderTests() {
  const rateLimitHeaders = <String, List<String>>{
    'X-Tengine-Error': ['  DENIED BY HTTP_AUTO_RATELIMIT  '],
  };
  final uri = Uri.parse('https://bbs.yamibo.com/index.php?mobile=2');
  const context = YamiboRequestContext(
    kind: YamiboRequestKind.html,
    operation: 'fixture.waf',
  );

  for (final responseType in forum.ForumResponseType.values) {
    test(
      'header challenge recovers $responseType through the Host bridge',
      () async {
        final adapter = _GatewayTestAdapter.scripted(const [
          _ScriptedResponse(
            headers: rateLimitHeaders,
            textBody: '<script>opaque</script>',
          ),
          _ScriptedResponse(textBody: '{"ok":true}', bytesBody: [1, 2, 3]),
        ]);
        final store = CookieStore();
        final coordinator = WafChallengeRecoveryCoordinator(
          retryCooldown: Duration.zero,
        );
        var launches = 0;
        coordinator.attachLauncher((request) async {
          launches++;
          expect(request.evidence, WafChallengeEvidence.httpAutoRatelimit);
          await store.saveCookies(uri, {'pass': 'fresh'});
          return WafChallengeRecoveryResult.verified;
        });
        final gateway = _buildGateway(
          adapter: adapter,
          cookieStore: store,
          wafChallengeRecoveryCoordinator: coordinator,
        );
        final network = Y300ForumClientNetworkAdapter(
          gateway: gateway,
          apiOrigin: uri,
          siteOrigin: uri,
          resourceUserAgent: 'fixture',
        );
        final result = await network.send(
          forum.ForumRequest(
            method: forum.ForumRequestMethod.get,
            uri: uri,
            context: const forum.ForumRequestContext(operation: 'fixture.waf'),
            responseType: responseType,
          ),
        );
        expect(
          result,
          isA<forum.ForumTransportSuccess<forum.ForumResponse<Object?>>>(),
        );
        expect(launches, 1);
        expect(adapter.fetchCount, 2);
        expect(adapter.lastHeaders['Cookie'], contains('pass=fresh'));
        if (responseType == forum.ForumResponseType.json) {
          expect(
            (result
                    as forum.ForumTransportSuccess<
                      forum.ForumResponse<Object?>
                    >)
                .response
                .body,
            {'ok': true},
          );
        }
      },
    );
  }

  test(
    'persistent header challenge preserves status and omits raw payload',
    () async {
      final adapter = _GatewayTestAdapter.scripted(const [
        _ScriptedResponse(headers: rateLimitHeaders, textBody: 'opaque'),
        _ScriptedResponse(headers: rateLimitHeaders, textBody: 'opaque'),
      ]);
      final coordinator = WafChallengeRecoveryCoordinator()
        ..attachLauncher((_) async => WafChallengeRecoveryResult.verified);
      final result = await _buildGateway(
        adapter: adapter,
        wafChallengeRecoveryCoordinator: coordinator,
      ).getText(uri, context: context);
      expect(result.errorOrNull?.code, 'security_challenge_persisted');
      expect(result.errorOrNull?.statusCode, 200);
      expect(result.errorOrNull?.raw, isNull);
      expect(adapter.fetchCount, 2);
    },
  );

  test('disabled header recovery does not launch or replay a POST', () async {
    final adapter = _GatewayTestAdapter.scripted(const [
      _ScriptedResponse(headers: rateLimitHeaders),
    ]);
    var launches = 0;
    final coordinator = WafChallengeRecoveryCoordinator()
      ..attachLauncher((_) async {
        launches++;
        return WafChallengeRecoveryResult.verified;
      });
    final result =
        await _buildGateway(
          adapter: adapter,
          wafChallengeRecoveryCoordinator: coordinator,
        ).postForm(
          uri,
          context: context,
          data: const {'field': 'value'},
          allowWafReplay: false,
        );
    expect(result.errorOrNull?.code, 'security_verification_not_completed');
    expect(launches, 0);
    expect(adapter.fetchCount, 1);
  });

  for (final denial in [
    'denied by Referer ACL',
    'denied by req auth: expired timestamp',
  ]) {
    for (final status in [200, 403]) {
      test(
        '$denial $status fails closed without a browser or cookie merge',
        () async {
          final adapter = _GatewayTestAdapter.scripted([
            _ScriptedResponse(
              statusCode: status,
              headers: {
                'x-tengine-error': [denial],
              },
              setCookie: const ['auth=untrusted; Path=/'],
              textBody: 'opaque',
            ),
          ]);
          var launches = 0;
          final coordinator = WafChallengeRecoveryCoordinator()
            ..attachLauncher((_) async {
              launches++;
              return WafChallengeRecoveryResult.verified;
            });
          final store = CookieStore();
          final result = await _buildGateway(
            adapter: adapter,
            cookieStore: store,
            wafChallengeRecoveryCoordinator: coordinator,
          ).getText(uri, context: context);
          expect(result.errorOrNull?.code, 'security_access_denied');
          expect(result.errorOrNull?.statusCode, status);
          expect(result.errorOrNull?.raw, isNull);
          expect(await store.readCookieMap(uri), isEmpty);
          expect(launches, 0);
        },
      );
    }
  }

  for (final status in [200, 304]) {
    test(
      'image header challenge $status uses recovery before content or cache validation',
      () async {
        final adapter = _GatewayTestAdapter.scripted([
          _ScriptedResponse(
            statusCode: status,
            headers: rateLimitHeaders,
            contentType: 'image/jpeg',
            bytesBody: const [0],
          ),
          const _ScriptedResponse(
            contentType: 'image/jpeg',
            bytesBody: [1, 2, 3],
          ),
        ]);
        var launches = 0;
        final coordinator = WafChallengeRecoveryCoordinator()
          ..attachLauncher((request) async {
            launches++;
            expect(request.evidence, WafChallengeEvidence.httpAutoRatelimit);
            return WafChallengeRecoveryResult.verified;
          });
        final result = await _buildGateway(
          adapter: adapter,
          wafChallengeRecoveryCoordinator: coordinator,
        ).openImageResource(uri, referer: uri, userAgent: 'fixture');
        expect(
          await result.dataOrNull!.content.expand((chunk) => chunk).toList(),
          [1, 2, 3],
        );
        expect(launches, 1);
        expect(adapter.fetchCount, 2);
      },
    );
  }

  test('image denial maps through the bridge as a security failure', () async {
    final adapter = _GatewayTestAdapter.scripted(const [
      _ScriptedResponse(
        headers: {
          'x-tengine-error': ['denied by IP ACL = blacklist'],
        },
        contentType: 'image/jpeg',
        bytesBody: [1],
      ),
    ]);
    final network = Y300ForumClientNetworkAdapter(
      gateway: _buildGateway(adapter: adapter),
      apiOrigin: uri,
      siteOrigin: uri,
      resourceUserAgent: 'fixture',
    );
    final result = await network.open(
      forum.ForumResourceRequest(
        reference: forum.ForumResourceReferenceResolver(siteOrigin: uri)
            .resolve('/image.jpg', referer: uri)!,
      ),
    );
    final failure = (result as forum.ForumResourceError).failure;
    expect(failure.kind, forum.ForumResourceFailureKind.securityChallenge);
    expect(failure.code, 'security_access_denied');
  });

  for (final scenario in [
    (
      header: 'denied by http_auto_ratelimit',
      expected: WafChallengeClearance.challenged,
    ),
    (
      header: 'denied by Referer ACL',
      expected: WafChallengeClearance.inconclusive,
    ),
    (
      header: 'denied by req auth: expired timestamp',
      expected: WafChallengeClearance.inconclusive,
    ),
  ]) {
    test(
      'probe ${scenario.header} never grants clearance or opens recovery',
      () async {
        final adapter = _GatewayTestAdapter.scripted([
          _ScriptedResponse(
            headers: {
              'x-tengine-error': [scenario.header],
            },
            textBody: 'opaque',
          ),
        ]);
        var launches = 0;
        final coordinator = WafChallengeRecoveryCoordinator()
          ..attachLauncher((_) async {
            launches++;
            return WafChallengeRecoveryResult.verified;
          });
        final clearance = await _buildGateway(
          adapter: adapter,
          wafChallengeRecoveryCoordinator: coordinator,
        ).probeWafChallengeClearance(uri, userAgent: 'fixture');
        expect(clearance, scenario.expected);
        expect(launches, 0);
        expect(adapter.fetchCount, 1);
      },
    );
  }

  test('third-party image denial never launches forum recovery', () async {
    final adapter = _GatewayTestAdapter.scripted(const [
      _ScriptedResponse(
        headers: rateLimitHeaders,
        textBody: '<html>challenge</html>',
      ),
    ]);
    var launches = 0;
    final coordinator = WafChallengeRecoveryCoordinator()
      ..attachLauncher((_) async {
        launches++;
        return WafChallengeRecoveryResult.verified;
      });
    final result =
        await _buildGateway(
          adapter: adapter,
          wafChallengeRecoveryCoordinator: coordinator,
        ).openImageResource(
          Uri.parse('https://other.test/image.jpg'),
          referer: uri,
          userAgent: 'fixture',
        );
    expect(result.errorOrNull?.code, 'resource_is_not_image');
    expect(launches, 0);
    expect(adapter.lastHeaders, isNot(contains('Cookie')));
  });
}

void _signInRecoveryTests() {
  final siteOrigin = Uri.parse('https://bbs.yamibo.com');
  final signInUri = siteOrigin.resolve('/plugin.php?id=zqlj_sign&mobile=2');
  final unsigned = File(
    'packages/yamibo_forum_client/test/fixtures/daily_sign_in/unsigned.html',
  ).readAsStringSync(encoding: utf8);

  for (final (label, probeResponse, expected) in [
    (
      'another 405',
      const _ScriptedResponse(statusCode: 405),
      WafChallengeClearance.challenged,
    ),
    (
      'a redirect to a 200 home page',
      _ScriptedResponse(
        textBody: unsigned,
        redirects: [RedirectRecord(302, 'GET', siteOrigin.resolve('/'))],
      ),
      WafChallengeClearance.inconclusive,
    ),
    (
      '200 HTML for another account',
      _ScriptedResponse(textBody: unsigned.replaceFirst("'42'", "'43'")),
      WafChallengeClearance.inconclusive,
    ),
    (
      'a 200 login page at the exact URL',
      const _ScriptedResponse(textBody: '<form id="loginform"></form>'),
      WafChallengeClearance.inconclusive,
    ),
    (
      '200 with the current account sign-in status',
      _ScriptedResponse(textBody: unsigned),
      WafChallengeClearance.cleared,
    ),
  ]) {
    test('sign-in recovery checks the original read against $label', () async {
      final adapter = _GatewayTestAdapter.scripted([
        const _ScriptedResponse(statusCode: 405),
        probeResponse,
        if (expected == WafChallengeClearance.cleared)
          _ScriptedResponse(textBody: unsigned),
      ]);
      final coordinator = WafChallengeRecoveryCoordinator();
      final cookieStore = CookieStore();
      var launchCount = 0;
      WafChallengeClearance? clearance;
      coordinator.attachLauncher((request) async {
        launchCount++;
        final target = request.readTarget!;
        expect(target.uri, signInUri);
        expect(target.accountId, '42');
        final service = WafChallengeVerificationService(
          syncCookies: (uri, {isCurrent}) async {
            expect(uri, signInUri);
            await cookieStore.saveCookies(uri, {'test_cookie': 'browser'});
          },
          probe: ({required uri, required userAgent}) async {
            fail('The home probe must not be used for the sign-in page.');
          },
        );
        clearance = await service.verify(
          uri: target.uri,
          userAgent: request.userAgent,
          endpointProbe: target.probe,
        );
        return clearance == WafChallengeClearance.cleared
            ? WafChallengeRecoveryResult.verified
            : WafChallengeRecoveryResult.failed;
      });
      final gateway = _buildGateway(
        adapter: adapter,
        cookieStore: cookieStore,
        wafChallengeRecoveryCoordinator: coordinator,
      );
      final client = forum.YamiboForumClientBuilder(
        config: forum.ForumClientConfig(
          siteOrigin: siteOrigin,
          userAgent: 'test-agent',
        ),
        network: Y300ForumClientNetworkAdapter(
          gateway: gateway,
          siteOrigin: siteOrigin,
          apiOrigin: siteOrigin.resolve('/api/mobile/index.php'),
          resourceUserAgent: 'test-agent',
        ),
      ).buildStandardClient();

      final result = await client.loadDailySignIn(
        const forum.ForumDailySignInQuery(userId: '42'),
      );

      expect(clearance, expected);
      expect(launchCount, 1);
      final verified = expected == WafChallengeClearance.cleared;
      expect(
        result.dataOrNull?.status,
        verified ? forum.ForumDailySignInStatus.unsigned : null,
      );
      expect(adapter.requests, hasLength(verified ? 3 : 2));
      for (final request in adapter.requests) {
        expect(request.uri, signInUri);
        expect(request.method, 'GET');
        expect(request.followRedirects, isFalse);
        expect(request.headers['User-Agent'], 'test-agent');
        expect(request.headers, isNot(contains('Referer')));
        expect(
          request.headers['Accept'],
          adapter.requests.first.headers['Accept'],
        );
      }
      expect(adapter.requests[1].headers['Cookie'], 'test_cookie=browser');
    });
  }

  test('a sign-in action cannot opt into a background browser visit', () async {
    final adapter = _GatewayTestAdapter(statusCode: 405);
    final coordinator = WafChallengeRecoveryCoordinator();
    var launchCount = 0;
    coordinator.attachLauncher((_) async {
      launchCount++;
      return WafChallengeRecoveryResult.verified;
    });
    final gateway = _buildGateway(
      adapter: adapter,
      wafChallengeRecoveryCoordinator: coordinator,
    );
    final action = signInUri.replace(
      queryParameters: {...signInUri.queryParameters, 'sign': 'fixture'},
    );

    final result = await gateway.getText(
      action,
      context: const YamiboRequestContext(
        kind: YamiboRequestKind.html,
        operation: 'profile.daily_sign_in.read',
        silent: true,
      ),
      followRedirects: false,
      wafReadVerification: forum.ForumWafReadVerification(
        accountId: '42',
        accepts: (_) => true,
      ),
    );

    expect(result.errorOrNull?.statusCode, 405);
    expect(adapter.fetchCount, 1);
    expect(launchCount, 0);
  });
}

YamiboHttpGateway _buildGateway({
  required _GatewayTestAdapter adapter,
  CookieStore? cookieStore,
  _MemoryLogOutput? logOutput,
  WafChallengeRecoveryCoordinator? wafChallengeRecoveryCoordinator,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: 'https://bbs.yamibo.com',
      validateStatus: (status) =>
          status != null && status >= 200 && status < 400,
    ),
  )..httpClientAdapter = adapter;
  return YamiboHttpGateway(
    cookieStore: cookieStore ?? CookieStore(),
    logger: Logger(
      printer: SimplePrinter(colors: false),
      output: logOutput ?? _MemoryLogOutput(),
      filter: ProductionFilter(),
      level: Level.trace,
    ),
    wafChallengeRecoveryCoordinator: wafChallengeRecoveryCoordinator,
    dio: dio,
  );
}

class _ScriptedResponse {
  const _ScriptedResponse({
    this.statusCode = 200,
    this.textBody = '',
    this.bytesBody = const <int>[],
    this.setCookie = const <String>[],
    this.contentType,
    this.headers = const <String, List<String>>{},
    this.redirects = const <RedirectRecord>[],
  });

  final int statusCode;
  final String textBody;
  final List<int> bytesBody;
  final List<String> setCookie;
  final String? contentType;
  final Map<String, List<String>> headers;
  final List<RedirectRecord> redirects;
}

class _GatewayTestAdapter implements HttpClientAdapter {
  /// Single-response ctor kept for existing tests: emits [textBody]/[bytesBody]
  /// on every fetch call.
  _GatewayTestAdapter({
    int statusCode = 200,
    String textBody = '',
    List<int> bytesBody = const <int>[],
    List<String> setCookie = const <String>[],
    String? contentType,
  }) : _responses = <_ScriptedResponse>[
         _ScriptedResponse(
           statusCode: statusCode,
           textBody: textBody,
           bytesBody: bytesBody,
           setCookie: setCookie,
           contentType: contentType,
         ),
       ],
       _replayLastForever = true;

  _GatewayTestAdapter.scripted(List<_ScriptedResponse> responses)
    : assert(responses.isNotEmpty),
      _responses = List<_ScriptedResponse>.of(responses),
      _replayLastForever = false;

  final List<_ScriptedResponse> _responses;
  final bool _replayLastForever;
  int fetchCount = 0;
  final List<RequestOptions> requests = <RequestOptions>[];
  Map<String, dynamic> lastHeaders = const <String, dynamic>{};
  String? lastRequestBody;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    lastHeaders = options.headers;
    lastRequestBody = await _readRequestBody(requestStream);
    final index = fetchCount;
    fetchCount += 1;
    final scripted = index < _responses.length
        ? _responses[index]
        : (_replayLastForever
              ? _responses.last
              : throw StateError('No more scripted responses'));
    final headers = <String, List<String>>{
      ...scripted.headers,
      if (scripted.setCookie.isNotEmpty) 'set-cookie': scripted.setCookie,
      if (scripted.contentType != null)
        Headers.contentTypeHeader: <String>[scripted.contentType!],
    };
    if (options.responseType == ResponseType.bytes) {
      return ResponseBody.fromBytes(
        scripted.bytesBody,
        scripted.statusCode,
        headers: headers,
      );
    }
    if (options.responseType == ResponseType.stream) {
      return ResponseBody.fromBytes(
        scripted.bytesBody.isNotEmpty
            ? scripted.bytesBody
            : scripted.textBody.codeUnits,
        scripted.statusCode,
        headers: headers,
      );
    }
    final responseHeaders = switch (options.responseType) {
      ResponseType.json => <String, List<String>>{
        ...headers,
        Headers.contentTypeHeader: const <String>['application/json'],
      },
      ResponseType.plain => <String, List<String>>{
        ...headers,
        Headers.contentTypeHeader: const <String>['text/html; charset=utf-8'],
      },
      _ => headers,
    };
    return ResponseBody.fromString(
      scripted.textBody,
      scripted.statusCode,
      headers: responseHeaders,
    )..redirects = scripted.redirects;
  }

  Future<String?> _readRequestBody(Stream<Uint8List>? requestStream) async {
    if (requestStream == null) {
      return null;
    }
    final bytes = await requestStream.expand((chunk) => chunk).toList();
    if (bytes.isEmpty) {
      return '';
    }
    return String.fromCharCodes(bytes);
  }
}

class _MemoryLogOutput extends LogOutput {
  final lines = <String>[];

  @override
  void output(OutputEvent event) {
    lines.addAll(event.lines);
  }
}

const String _mobileFloorHtml = '''
<html><head><link rel="canonical" href="/thread-100-3-1.html"></head>
<body id="forum"><div class="viewthread"><div class="plc" id="pid200">
<div class="display"><div class="message">Chapter ending.</div></div>
</div></div><div class="pg"><strong>3</strong></div></body></html>
''';
