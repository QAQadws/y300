import 'dart:async';

import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import 'package:yamibo_forum_client/yamibo_forum_client.dart'
    show
        ForumResourceMetadataPolicy,
        ForumResponse,
        ForumWafResponseDecision,
        ForumWafHttpClientAdapter,
        ForumWafReadVerification;
import 'package:y300/core/config/app_config.dart';
import 'package:y300/core/network/api_result.dart';
import 'package:y300/core/network/browser_user_agents.dart';
import 'package:y300/core/network/cookie_store.dart';
import 'package:y300/core/network/waf/waf.dart';
import 'package:y300/core/network/yamibo/yamibo_http_response.dart';
import 'package:y300/core/network/yamibo/yamibo_request_context.dart';
import 'package:y300/core/network/yamibo/yamibo_request_logger.dart';
import 'package:y300/core/network/yamibo/yamibo_resource_stream.dart';

class YamiboHttpGateway {
  YamiboHttpGateway({
    required CookieStore cookieStore,
    required Logger logger,
    WafChallengeRecoveryCoordinator? wafChallengeRecoveryCoordinator,
    Dio? dio,
    bool enableLog = true,
    String defaultUserAgent = BrowserUserAgents.mobile,
    Uri? siteUri,
  }) : _cookieStore = cookieStore,
       _wafChallengeRecoveryCoordinator = wafChallengeRecoveryCoordinator,
       _defaultUserAgent = defaultUserAgent,
       _siteUri = siteUri ?? Uri.parse(AppConfig.siteBaseUrl),
       _requestLogger = YamiboRequestLogger(
         logger: logger,
         enableLog: enableLog,
       ),
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: AppConfig.siteBaseUrl,
               connectTimeout: AppConfig.connectTimeout,
               receiveTimeout: AppConfig.receiveTimeout,
               followRedirects: true,
               validateStatus: (status) =>
                   status != null && status >= 200 && status < 400,
             ),
           ) {
    _dio.httpClientAdapter = ForumWafHttpClientAdapter(
      delegate: _dio.httpClientAdapter,
      isManagedUri: _isSameSite,
    );
  }

  final CookieStore _cookieStore;
  final WafChallengeRecoveryCoordinator? _wafChallengeRecoveryCoordinator;
  final String _defaultUserAgent;
  final Uri _siteUri;
  final YamiboRequestLogger _requestLogger;
  final Dio _dio;
  int _nextRequestSequence = 0;

  static const int _resourceSignatureLimit = 512;
  static const int _maxResourceRedirects = 5;

  Future<ApiResult<YamiboHttpResponse<String>>> getText(
    Uri uri, {
    required YamiboRequestContext context,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    bool? followRedirects,
    ValidateStatus? validateStatus,
    bool allowWafReplay = true,
    ForumWafReadVerification? wafReadVerification,
  }) async {
    return _request<String>(
      method: 'GET',
      uri,
      context: context,
      headers: headers,
      responseType: ResponseType.plain,
      cancelToken: cancelToken,
      followRedirects: followRedirects,
      validateStatus: validateStatus,
      allowWafReplay: allowWafReplay,
      wafReadVerification: wafReadVerification,
      normalizeBody: (data) => data?.toString() ?? '',
    );
  }

  Future<ApiResult<YamiboHttpResponse<Object?>>> getJson(
    Uri uri, {
    required YamiboRequestContext context,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    bool? followRedirects,
    bool allowWafReplay = true,
  }) async {
    return _request<Object?>(
      method: 'GET',
      uri,
      context: context,
      headers: headers,
      responseType: ResponseType.json,
      cancelToken: cancelToken,
      followRedirects: followRedirects,
      allowWafReplay: allowWafReplay,
      normalizeBody: (data) => data,
    );
  }

  Future<ApiResult<YamiboHttpResponse<List<int>>>> getBytes(
    Uri uri, {
    required YamiboRequestContext context,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    bool? followRedirects,
    bool allowWafReplay = true,
  }) async {
    return _request<List<int>>(
      method: 'GET',
      uri,
      context: context,
      headers: headers,
      responseType: ResponseType.bytes,
      cancelToken: cancelToken,
      followRedirects: followRedirects,
      allowWafReplay: allowWafReplay,
      normalizeBody: (data) {
        if (data is List<int>) {
          return data;
        }
        return const <int>[];
      },
    );
  }

  /// Opens an image resource through the application-owned Cookie/WAF/Dio
  /// session without buffering the complete response in memory.
  Future<ApiResult<YamiboResourceStreamResponse>> openImageResource(
    Uri uri, {
    required Uri referer,
    required String userAgent,
    String? ifNoneMatch,
    CancelToken? cancelToken,
  }) {
    return _openImageResource(
      uri,
      referer: referer,
      userAgent: userAgent,
      ifNoneMatch: ifNoneMatch,
      cancelToken: cancelToken,
      redirectCount: 0,
      recoveryAttempt: 0,
      allowConditionalHeaders: true,
    );
  }

  Future<ApiResult<YamiboResourceStreamResponse>> _openImageResource(
    Uri uri, {
    required Uri referer,
    required String userAgent,
    required String? ifNoneMatch,
    required CancelToken? cancelToken,
    required int redirectCount,
    required int recoveryAttempt,
    required bool allowConditionalHeaders,
  }) async {
    if (!_isHttpResource(uri) || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return const ApiFailure(
        ApiError(
          type: ApiErrorType.business,
          message: 'invalid_resource_reference',
          code: 'invalid_resource_reference',
        ),
      );
    }
    final sameSite = _isSameSiteResource(uri);
    final effectiveReferer = _resourceReferer(referer, sameSite: sameSite);
    final headers = <String, String>{
      'User-Agent': userAgent.trim().isEmpty ? _defaultUserAgent : userAgent,
      'Accept':
          'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
      'Referer': effectiveReferer.toString(),
      if (allowConditionalHeaders && ifNoneMatch?.trim().isNotEmpty == true)
        'If-None-Match': ifNoneMatch!.trim(),
    };
    if (sameSite) {
      final cookieHeader = await _cookieStore.readCookieHeader(uri);
      if (cookieHeader != null && cookieHeader.isNotEmpty) {
        headers['Cookie'] = cookieHeader;
      }
    }

    try {
      final response = await _dio.requestUri<ResponseBody>(
        uri,
        options: Options(
          method: 'GET',
          headers: headers,
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) => status != null,
        ),
        cancelToken: cancelToken,
      );
      final body = response.data;
      if (body == null) {
        return const ApiFailure(
          ApiError(
            type: ApiErrorType.network,
            message: 'missing_resource_stream',
            code: 'missing_resource_stream',
          ),
        );
      }
      final status = response.statusCode ?? 0;

      final decision = sameSite
          ? WafChallengeDetector.classify(
              statusCode: status,
              headers: response.headers.map,
            )
          : ForumWafResponseDecision.none;
      if (decision == ForumWafResponseDecision.accessDenied) {
        await _cancelResourceBodyBestEffort(body.stream);
        return ApiFailure(_securityAccessDeniedError(status));
      }
      final challenge = decision.evidence;
      if (challenge != null) {
        await _cancelResourceBodyBestEffort(body.stream);
        if (recoveryAttempt > 0) {
          return ApiFailure(
            _securityChallengeError(statusCode: status, alreadyRetried: true),
          );
        }
        final recovery = await _recoverSecurityChallenge(
          uri: uri,
          method: 'GET',
          evidence: challenge,
          userAgent: userAgent,
        );
        if (recovery != WafChallengeRecoveryResult.verified) {
          return ApiFailure(
            _securityChallengeError(statusCode: status, alreadyRetried: false),
          );
        }
        return await _openImageResource(
          uri,
          referer: referer,
          userAgent: userAgent,
          ifNoneMatch: ifNoneMatch,
          cancelToken: cancelToken,
          redirectCount: redirectCount,
          recoveryAttempt: recoveryAttempt + 1,
          allowConditionalHeaders: allowConditionalHeaders,
        );
      }

      if (_isResourceRedirect(status)) {
        await _cancelResourceBodyBestEffort(body.stream);
        final location = response.headers.value('location');
        final target = location == null ? null : uri.resolve(location);
        if (target == null ||
            !_isHttpResource(target) ||
            target.userInfo.isNotEmpty ||
            redirectCount >= _maxResourceRedirects ||
            (uri.scheme == 'https' && target.scheme == 'http')) {
          return ApiFailure(
            ApiError(
              type: ApiErrorType.server,
              message: 'resource_redirect_rejected',
              code: 'resource_redirect_rejected',
              statusCode: status,
            ),
          );
        }
        return await _openImageResource(
          target.removeFragment(),
          referer: referer,
          userAgent: userAgent,
          ifNoneMatch: ifNoneMatch,
          cancelToken: cancelToken,
          redirectCount: redirectCount + 1,
          recoveryAttempt: recoveryAttempt,
          allowConditionalHeaders:
              allowConditionalHeaders && _sameResourceAuthority(uri, target),
        );
      }

      if (status == 304) {
        await _cancelResourceBodyBestEffort(body.stream);
        return ApiSuccess(
          YamiboResourceStreamResponse(
            uri: response.realUri,
            statusCode: status,
            content: const Stream<List<int>>.empty(),
            contentType: response.headers.value('content-type'),
            eTag: response.headers.value('etag'),
            validUntil: _resourceValidUntil(response.headers.map),
            fileExtension: ForumResourceMetadataPolicy.imageFileExtension(
              response.headers.value('content-type'),
              response.realUri,
            ),
          ),
        );
      }

      if (sameSite) await _saveCookies(response);

      if (status < 200 || status >= 300) {
        await _cancelResourceBodyBestEffort(body.stream);
        return ApiFailure(_resourceStatusError(status));
      }

      final contentType = response.headers.value('content-type');
      if (ForumResourceMetadataPolicy.hasDeclaredImageContentType(
        contentType,
      )) {
        return ApiSuccess(
          YamiboResourceStreamResponse(
            uri: response.realUri,
            statusCode: status,
            content: _directResourceStream(body.stream),
            contentLength: body.contentLength,
            contentType: contentType,
            eTag: response.headers.value('etag'),
            validUntil: _resourceValidUntil(response.headers.map),
            fileExtension: ForumResourceMetadataPolicy.imageFileExtension(
              contentType,
              response.realUri,
            ),
          ),
        );
      }

      final iterator = StreamIterator<List<int>>(body.stream);
      final prefix = await _readResourcePrefix(iterator);
      if (!ForumResourceMetadataPolicy.isSupportedImage(
        contentType,
        prefix.bytes,
      )) {
        await _cancelResourceIteratorBestEffort(iterator);
        return ApiFailure(
          ApiError(
            type: ApiErrorType.parse,
            message: 'resource_is_not_image',
            code: 'resource_is_not_image',
            statusCode: status,
          ),
        );
      }

      return ApiSuccess(
        YamiboResourceStreamResponse(
          uri: response.realUri,
          statusCode: status,
          content: _resourceStream(prefix, iterator),
          contentLength: body.contentLength,
          contentType: contentType,
          eTag: response.headers.value('etag'),
          validUntil: _resourceValidUntil(response.headers.map),
          fileExtension: ForumResourceMetadataPolicy.imageFileExtension(
            contentType,
            response.realUri,
            signature: prefix.bytes,
          ),
        ),
      );
    } on DioException catch (error) {
      return ApiFailure(_mapDioError(error));
    } catch (_) {
      return const ApiFailure(
        ApiError(
          type: ApiErrorType.unknown,
          message: 'resource_unknown',
          code: 'resource_unknown',
        ),
      );
    }
  }

  /// Checks whether the shared native cookie jar can now access a same-site
  /// page without the WAF challenge.
  ///
  /// This intentionally bypasses [_request]'s recovery hook. It is called
  /// while the background recovery WebView is still mounted; routing the probe
  /// through the coordinator would make it await itself forever. Challenge
  /// responses are not persisted or used for session extraction.
  Future<WafChallengeClearance> probeWafChallengeClearance(
    Uri uri, {
    required String userAgent,
    CancelToken? cancelToken,
    Map<String, String>? readHeaders,
    ForumWafReadVerification? readVerification,
  }) async {
    if (!_isSameSite(uri) ||
        (readVerification != null && !_isSafeSignInRead(uri, 'GET'))) {
      return WafChallengeClearance.inconclusive;
    }

    final headers = readVerification != null
        ? <String, String>{...?readHeaders}
        : <String, String>{
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
            'Cache-Control': 'no-cache',
            'Pragma': 'no-cache',
            'Referer': _siteUri
                .replace(
                  path: '/',
                  queryParameters: const <String, String>{},
                  fragment: '',
                )
                .toString(),
          };
    if (!_hasHeader(headers, 'user-agent')) {
      headers['User-Agent'] = userAgent.trim().isEmpty
          ? _defaultUserAgent
          : userAgent;
    }
    headers.removeWhere((name, _) => name.toLowerCase() == 'cookie');
    final cookieHeader = await _cookieStore.readCookieHeader(uri);
    if (cookieHeader != null && cookieHeader.isNotEmpty) {
      headers['Cookie'] = cookieHeader;
    }

    try {
      final response = await _dio.requestUri<dynamic>(
        uri,
        options: Options(
          method: 'GET',
          headers: headers,
          responseType: ResponseType.plain,
          followRedirects: readVerification == null,
          // A 405 is evidence, not a Dio transport exception, so the probe
          // must inspect every HTTP status itself.
          validateStatus: (status) => status != null,
        ),
        cancelToken: cancelToken,
      );
      if (!_isSameSite(response.realUri)) {
        return WafChallengeClearance.inconclusive;
      }
      final decision = WafChallengeDetector.classify(
        statusCode: response.statusCode,
        headers: response.headers.map,
      );
      if (decision.evidence != null) {
        return WafChallengeClearance.challenged;
      }
      if (decision == ForumWafResponseDecision.accessDenied) {
        return WafChallengeClearance.inconclusive;
      }
      final statusCode = response.statusCode;
      if (readVerification != null) {
        final body = response.data;
        if (statusCode == 200 &&
            response.realUri == uri &&
            body is String &&
            readVerification.accepts(
              ForumResponse(
                uri: response.realUri,
                statusCode: statusCode,
                headers: response.headers.map,
                body: body,
              ),
            )) {
          return WafChallengeClearance.cleared;
        }
        return WafChallengeClearance.inconclusive;
      }
      if (statusCode != null && statusCode >= 200 && statusCode < 400) {
        return WafChallengeClearance.cleared;
      }
      return WafChallengeClearance.inconclusive;
    } on DioException catch (error) {
      final response = error.response;
      if (response != null) {
        final evidence = WafChallengeDetector.detect(
          statusCode: response.statusCode,
          headers: response.headers.map,
        );
        if (evidence != null) {
          return WafChallengeClearance.challenged;
        }
      }
      return WafChallengeClearance.inconclusive;
    } catch (_) {
      return WafChallengeClearance.inconclusive;
    }
  }

  Future<ApiResult<YamiboHttpResponse<String>>> postForm(
    Uri uri, {
    required YamiboRequestContext context,
    required Map<String, String> data,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    Options? options,
    bool? followRedirects,
    ValidateStatus? validateStatus,
    bool allowWafReplay = true,
  }) async {
    return _request<String>(
      uri,
      method: 'POST',
      context: context,
      headers: headers,
      responseType: ResponseType.plain,
      cancelToken: cancelToken,
      data: data,
      contentType: options?.contentType ?? Headers.formUrlEncodedContentType,
      followRedirects: followRedirects ?? options?.followRedirects,
      validateStatus: validateStatus ?? options?.validateStatus,
      allowWafReplay: allowWafReplay,
      normalizeBody: (responseData) => responseData?.toString() ?? '',
    );
  }

  Future<ApiResult<YamiboHttpResponse<String>>> postFormFields(
    Uri uri, {
    required YamiboRequestContext context,
    required List<MapEntry<String, String>> data,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    Options? options,
    bool? followRedirects,
    ValidateStatus? validateStatus,
    bool allowWafReplay = true,
  }) async {
    return _request<String>(
      uri,
      method: 'POST',
      context: context,
      headers: headers,
      responseType: ResponseType.plain,
      cancelToken: cancelToken,
      data: _encodeFormFields(data),
      contentType: options?.contentType ?? Headers.formUrlEncodedContentType,
      followRedirects: followRedirects ?? options?.followRedirects,
      validateStatus: validateStatus ?? options?.validateStatus,
      allowWafReplay: allowWafReplay,
      normalizeBody: (responseData) => responseData?.toString() ?? '',
    );
  }

  Future<ApiResult<YamiboHttpResponse<Object?>>> postFormJson(
    Uri uri, {
    required YamiboRequestContext context,
    required Map<String, String> data,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    Options? options,
    bool? followRedirects,
    ValidateStatus? validateStatus,
    bool allowWafReplay = true,
  }) async {
    return _request<Object?>(
      uri,
      method: 'POST',
      context: context,
      headers: headers,
      responseType: ResponseType.json,
      cancelToken: cancelToken,
      data: data,
      contentType: options?.contentType ?? Headers.formUrlEncodedContentType,
      followRedirects: followRedirects ?? options?.followRedirects,
      validateStatus: validateStatus ?? options?.validateStatus,
      allowWafReplay: allowWafReplay,
      normalizeBody: (responseData) => responseData,
    );
  }

  Future<ApiResult<YamiboHttpResponse<Object?>>> postMultipart(
    Uri uri, {
    required YamiboRequestContext context,
    required FormData data,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    Options? options,
    ProgressCallback? onSendProgress,
    bool allowWafReplay = true,
  }) async {
    return _request<Object?>(
      uri,
      method: 'POST',
      context: context,
      headers: headers,
      responseType: options?.responseType ?? ResponseType.json,
      cancelToken: cancelToken,
      data: data,
      contentType: options?.contentType,
      followRedirects: options?.followRedirects,
      validateStatus: options?.validateStatus,
      onSendProgress: onSendProgress,
      allowWafReplay: allowWafReplay,
      normalizeBody: (responseData) => responseData,
    );
  }

  /// Sends replay-safe multipart data built afresh for each transport attempt.
  ///
  /// The factory is invoked again only for the single verified HTTP 405 WAF
  /// replay. Ordinary network failures are never retried here.
  Future<ApiResult<YamiboHttpResponse<Object?>>> postMultipartFactory(
    Uri uri, {
    required YamiboRequestContext context,
    required FormData Function() dataFactory,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    Options? options,
    ProgressCallback? onSendProgress,
    bool allowWafReplay = true,
  }) async {
    return _request<Object?>(
      uri,
      method: 'POST',
      context: context,
      headers: headers,
      responseType: options?.responseType ?? ResponseType.json,
      cancelToken: cancelToken,
      dataFactory: dataFactory,
      contentType: options?.contentType,
      followRedirects: options?.followRedirects,
      validateStatus: options?.validateStatus,
      onSendProgress: onSendProgress,
      allowWafReplay: allowWafReplay,
      normalizeBody: (responseData) => responseData,
    );
  }

  Future<ApiResult<YamiboHttpResponse<T>>> _request<T>(
    Uri uri, {
    required String method,
    required YamiboRequestContext context,
    required ResponseType responseType,
    required T Function(Object? data) normalizeBody,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    Object? data,
    Object? Function()? dataFactory,
    String? contentType,
    bool? followRedirects,
    ValidateStatus? validateStatus,
    ProgressCallback? onSendProgress,
    bool allowWafReplay = true,
    ForumWafReadVerification? wafReadVerification,
    int attempt = 0,
  }) async {
    final startedAt = DateTime.now();
    final requestId = _generateRequestId();
    final requestHeaders = <String, String>{...?headers};
    // The forum fronting layer treats non-browser requests differently, so we
    // guarantee a browser User-Agent on every request here at the single
    // transport chokepoint — no caller (e.g. the mobile JSON API) can
    // accidentally omit it. Callers that set their own UA are left untouched.
    if (!_hasHeader(requestHeaders, 'user-agent')) {
      requestHeaders['User-Agent'] = _defaultUserAgent;
    }
    final effectiveUserAgent = _headerValue(requestHeaders, 'user-agent');
    final cookieHeader = await _cookieStore.readCookieHeader(uri);
    if (cookieHeader != null && cookieHeader.isNotEmpty) {
      requestHeaders['Cookie'] = cookieHeader;
    }

    try {
      final response = await _dio.requestUri<dynamic>(
        uri,
        data: dataFactory?.call() ?? data,
        options: Options(
          method: method,
          headers: requestHeaders,
          responseType: responseType,
          contentType: contentType,
          followRedirects: followRedirects,
          validateStatus: validateStatus,
        ),
        cancelToken: cancelToken,
        onSendProgress: onSendProgress,
      );
      final body = normalizeBody(response.data);

      final decision = _classifySecurityResponse(
        uri: response.realUri,
        statusCode: response.statusCode,
        headers: response.headers.map,
      );
      if (decision == ForumWafResponseDecision.accessDenied) {
        return ApiFailure(_securityAccessDeniedError(response.statusCode));
      }
      final challengeEvidence = decision.evidence;
      if (challengeEvidence != null) {
        final recovery = allowWafReplay && attempt == 0
            ? await _recoverSecurityChallenge(
                uri: response.requestOptions.uri,
                method: response.requestOptions.method,
                evidence: challengeEvidence,
                userAgent: effectiveUserAgent,
                headers: headers,
                readVerification: wafReadVerification,
                cancelToken: cancelToken,
              )
            : null;
        if (cancelToken?.cancelError case final cancellation?) {
          return ApiFailure(_mapDioError(cancellation));
        }
        final recovered = recovery == WafChallengeRecoveryResult.verified;
        _requestLogger.logSecurityChallenge(
          context: context,
          requestId: requestId,
          method: response.requestOptions.method,
          uri: response.requestOptions.uri,
          statusCode: response.statusCode,
          evidence: challengeEvidence.name,
          willRetry: recovered,
          recovery:
              recovery?.name ??
              (allowWafReplay ? 'retryLimitReached' : 'replayDisabled'),
        );
        if (recovered) {
          return await _request<T>(
            uri,
            method: method,
            context: context,
            responseType: responseType,
            normalizeBody: normalizeBody,
            headers: headers,
            cancelToken: cancelToken,
            data: dataFactory == null ? _cloneRequestData(data) : null,
            dataFactory: dataFactory,
            contentType: contentType,
            followRedirects: followRedirects,
            validateStatus: validateStatus,
            onSendProgress: onSendProgress,
            allowWafReplay: allowWafReplay,
            attempt: attempt + 1,
          );
        }
        return ApiFailure(
          _securityChallengeError(
            statusCode: response.statusCode,
            alreadyRetried: attempt > 0,
          ),
        );
      }

      await _saveCookies(response);

      final elapsedMs = _elapsedMs(startedAt);
      _requestLogger.logSuccess(
        context: context,
        requestId: requestId,
        method: response.requestOptions.method,
        uri: response.requestOptions.uri,
        statusCode: response.statusCode,
        elapsedMs: elapsedMs,
        body: body,
      );
      return ApiSuccess(
        YamiboHttpResponse<T>(
          // Dio keeps the original request in requestOptions after following
          // redirects. Protocol readers need the final response address.
          uri: response.realUri,
          statusCode: response.statusCode,
          headers: response.headers.map,
          body: body,
        ),
      );
    } on DioException catch (error) {
      final elapsedMs = _elapsedMs(startedAt);
      final response = error.response;
      final decision = _classifySecurityResponse(
        uri: response?.realUri ?? error.requestOptions.uri,
        statusCode: response?.statusCode,
        headers: response?.headers.map ?? const {},
      );
      if (decision == ForumWafResponseDecision.accessDenied) {
        return ApiFailure(_securityAccessDeniedError(response?.statusCode));
      }
      final challengeEvidence = decision.evidence;
      if (challengeEvidence != null) {
        final recovery = allowWafReplay && attempt == 0
            ? await _recoverSecurityChallenge(
                uri: error.requestOptions.uri,
                method: error.requestOptions.method,
                evidence: challengeEvidence,
                userAgent: effectiveUserAgent,
                headers: headers,
                readVerification: wafReadVerification,
                cancelToken: cancelToken,
              )
            : null;
        if (cancelToken?.cancelError case final cancellation?) {
          return ApiFailure(_mapDioError(cancellation));
        }
        final recovered = recovery == WafChallengeRecoveryResult.verified;
        _requestLogger.logSecurityChallenge(
          context: context,
          requestId: requestId,
          method: error.requestOptions.method,
          uri: error.requestOptions.uri,
          statusCode: response?.statusCode,
          evidence: challengeEvidence.name,
          willRetry: recovered,
          recovery:
              recovery?.name ??
              (allowWafReplay ? 'retryLimitReached' : 'replayDisabled'),
        );
        if (recovered) {
          return _request<T>(
            uri,
            method: method,
            context: context,
            responseType: responseType,
            normalizeBody: normalizeBody,
            headers: headers,
            cancelToken: cancelToken,
            data: dataFactory == null ? _cloneRequestData(data) : null,
            dataFactory: dataFactory,
            contentType: contentType,
            followRedirects: followRedirects,
            validateStatus: validateStatus,
            onSendProgress: onSendProgress,
            allowWafReplay: allowWafReplay,
            attempt: attempt + 1,
          );
        }
        return ApiFailure(
          _securityChallengeError(
            statusCode: response?.statusCode,
            alreadyRetried: attempt > 0,
          ),
        );
      }
      if (response != null) {
        await _saveCookies(response);
      }
      _requestLogger.logFailure(
        context: context,
        requestId: requestId,
        method: error.requestOptions.method,
        uri: error.requestOptions.uri,
        statusCode: error.response?.statusCode,
        elapsedMs: elapsedMs,
        error: error,
      );
      return ApiFailure(_mapDioError(error));
    } catch (_) {
      return const ApiFailure(
        ApiError(
          type: ApiErrorType.unknown,
          message: 'network.unknown',
          code: 'network_unknown',
        ),
      );
    }
  }

  ForumWafResponseDecision _classifySecurityResponse({
    required Uri uri,
    required int? statusCode,
    required Map<String, List<String>> headers,
  }) {
    if (!_isSameSite(uri)) {
      return ForumWafResponseDecision.none;
    }
    return WafChallengeDetector.classify(
      statusCode: statusCode,
      headers: headers,
    );
  }

  ApiError _securityAccessDeniedError(int? statusCode) => ApiError(
    type: ApiErrorType.server,
    message: 'network.security_verification_not_completed',
    code: 'security_access_denied',
    statusCode: statusCode,
  );

  Future<WafChallengeRecoveryResult> _recoverSecurityChallenge({
    required Uri uri,
    required String method,
    required WafChallengeEvidence evidence,
    required String? userAgent,
    Map<String, String>? headers,
    ForumWafReadVerification? readVerification,
    CancelToken? cancelToken,
  }) async {
    final coordinator = _wafChallengeRecoveryCoordinator;
    if (coordinator == null) {
      return WafChallengeRecoveryResult.unavailable;
    }
    final effectiveUserAgent = userAgent ?? _defaultUserAgent;
    WafChallengeReadTarget? readTarget;
    if (readVerification != null) {
      if (!_isSafeSignInRead(uri, method)) {
        return WafChallengeRecoveryResult.unavailable;
      }
      readTarget = WafChallengeReadTarget(
        uri: uri,
        accountId: readVerification.accountId,
        probe: () => probeWafChallengeClearance(
          uri,
          userAgent: effectiveUserAgent,
          readHeaders: headers,
          readVerification: readVerification,
        ),
      );
    }
    return coordinator.recover(
      WafChallengeRecoveryRequest(
        triggeringUri: uri,
        method: method,
        evidence: evidence,
        userAgent: effectiveUserAgent,
        readTarget: readTarget,
        isCancelled: cancelToken == null ? null : () => cancelToken.isCancelled,
      ),
    );
  }

  bool _isSafeSignInRead(Uri uri, String method) {
    if (method != 'GET' ||
        !_isSameSite(uri) ||
        uri.origin != _siteUri.origin ||
        uri.userInfo.isNotEmpty ||
        uri.path != '/plugin.php' ||
        uri.hasFragment) {
      return false;
    }
    // Some Discuz GET links mutate state. Only the exact status page is safe.
    final query = uri.queryParametersAll;
    return query.length == 2 &&
        query['id']?.singleOrNull == 'zqlj_sign' &&
        query['mobile']?.singleOrNull == '2';
  }

  ApiError _securityChallengeError({
    required int? statusCode,
    required bool alreadyRetried,
  }) {
    return ApiError(
      type: ApiErrorType.server,
      message: alreadyRetried
          ? 'network.security_challenge_persisted'
          : 'network.security_verification_not_completed',
      code: alreadyRetried
          ? 'security_challenge_persisted'
          : 'security_verification_not_completed',
      statusCode: statusCode,
    );
  }

  Object? _cloneRequestData(Object? data) {
    return data is FormData ? data.clone() : data;
  }

  bool _isSameSite(Uri uri) {
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return false;
    }
    return uri.host.toLowerCase() == _siteUri.host.toLowerCase();
  }

  Future<void> _saveCookies(Response<dynamic> response) async {
    final setCookie = response.headers.map['set-cookie'] ?? const <String>[];
    await _cookieStore.saveFromSetCookie(
      response.requestOptions.uri,
      setCookie,
    );
  }

  ApiError _mapDioError(DioException error) {
    final statusCode = error.response?.statusCode;
    final responseData = error.response?.data;
    // Dio exceptions can embed the original URI, including a one-use sign
    // value. Keep this command's diagnostics stable and free of raw payloads.
    final containsSign = error.requestOptions.uri.queryParameters.keys.any(
      (name) => name.toLowerCase() == 'sign',
    );
    final rawError = containsSign ? null : responseData ?? error.error;

    if (error.type == DioExceptionType.cancel) {
      return ApiError(
        type: ApiErrorType.network,
        message: '请求已取消',
        code: 'request_cancelled',
        statusCode: statusCode,
        raw: rawError,
      );
    }

    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return ApiError(
        type: ApiErrorType.timeout,
        message: '请求超时，请稍后重试',
        statusCode: statusCode,
        raw: rawError,
      );
    }

    if (statusCode == 401 || statusCode == 403) {
      return ApiError(
        type: ApiErrorType.unauthorized,
        message: '登录态失效，请重新登录',
        statusCode: statusCode,
        raw: rawError,
      );
    }

    if (statusCode != null && statusCode >= 500) {
      return ApiError(
        type: ApiErrorType.server,
        message: '服务端异常($statusCode)',
        statusCode: statusCode,
        raw: rawError,
      );
    }

    if (error.type == DioExceptionType.badResponse) {
      return ApiError(
        type: ApiErrorType.server,
        message: '请求失败($statusCode)',
        statusCode: statusCode,
        raw: rawError,
      );
    }

    return ApiError(
      type: ApiErrorType.network,
      message: containsSign
          ? 'network.failure'
          : '网络异常: ${error.message ?? 'unknown'}',
      statusCode: statusCode,
      raw: rawError,
    );
  }

  int _elapsedMs(DateTime startedAt) {
    return DateTime.now().difference(startedAt).inMilliseconds;
  }

  /// Case-insensitive header presence check. HTTP header names are
  /// case-insensitive, so a caller-supplied `User-Agent` / `user-agent` must
  /// suppress the fallback regardless of casing.
  bool _hasHeader(Map<String, String> headers, String name) {
    final lower = name.toLowerCase();
    return headers.keys.any((key) => key.toLowerCase() == lower);
  }

  String? _headerValue(Map<String, String> headers, String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) {
        final value = entry.value.trim();
        return value.isEmpty ? null : value;
      }
    }
    return null;
  }

  String _generateRequestId() {
    _nextRequestSequence += 1;
    return 'yhttp-$_nextRequestSequence';
  }

  String _encodeFormFields(List<MapEntry<String, String>> fields) {
    return fields
        .map(
          (entry) =>
              '${Uri.encodeQueryComponent(entry.key)}='
              '${Uri.encodeQueryComponent(entry.value)}',
        )
        .join('&');
  }

  bool _isHttpResource(Uri uri) =>
      uri.scheme == 'http' || uri.scheme == 'https';

  bool _isSameSiteResource(Uri uri) =>
      _isHttpResource(uri) &&
      uri.host.toLowerCase() == _siteUri.host.toLowerCase() &&
      uri.port == _siteUri.port;

  bool _sameResourceAuthority(Uri first, Uri second) =>
      first.scheme == second.scheme &&
      first.host.toLowerCase() == second.host.toLowerCase() &&
      first.port == second.port;

  Uri _resourceReferer(Uri referer, {required bool sameSite}) {
    final fallback = _siteUri.replace(path: '/', query: null, fragment: null);
    if (!_isHttpResource(referer) || !_isSameSiteResource(referer)) {
      return fallback;
    }
    if (sameSite) return referer.removeFragment();
    return _uriWithoutQueryOrFragment(referer);
  }

  Uri _uriWithoutQueryOrFragment(Uri uri) => Uri(
    scheme: uri.scheme,
    userInfo: uri.userInfo,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path,
  );

  bool _isResourceRedirect(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;

  Future<_YamiboResourcePrefix> _readResourcePrefix(
    StreamIterator<List<int>> iterator,
  ) async {
    final prefix = <int>[];
    List<int>? tail;
    while (prefix.length < _resourceSignatureLimit &&
        await iterator.moveNext()) {
      final chunk = iterator.current;
      final remaining = _resourceSignatureLimit - prefix.length;
      if (chunk.length <= remaining) {
        prefix.addAll(chunk);
      } else {
        prefix.addAll(chunk.take(remaining));
        tail = chunk.sublist(remaining);
      }
      if (tail != null) break;
    }
    return _YamiboResourcePrefix(bytes: prefix, tail: tail);
  }

  Stream<List<int>> _resourceStream(
    _YamiboResourcePrefix prefix,
    StreamIterator<List<int>> iterator,
  ) async* {
    var received = 0;
    try {
      if (prefix.bytes.isNotEmpty) {
        received += prefix.bytes.length;
        yield prefix.bytes;
      }
      final tail = prefix.tail;
      if (tail != null && tail.isNotEmpty) {
        received += tail.length;
        yield tail;
      }
      while (await iterator.moveNext()) {
        final chunk = iterator.current;
        received += chunk.length;
        yield chunk;
      }
    } on DioException catch (error) {
      throw YamiboResourceStreamException(
        error: _mapDioError(error),
        bytesReceived: received,
      );
    } catch (_) {
      throw YamiboResourceStreamException(
        error: const ApiError(
          type: ApiErrorType.network,
          message: 'resource_stream_failed',
          code: 'resource_stream_failed',
        ),
        bytesReceived: received,
      );
    } finally {
      await _cancelResourceIteratorBestEffort(iterator);
    }
  }

  ApiError _resourceStatusError(int status) {
    if (status == 401 || status == 403) {
      return ApiError(
        type: ApiErrorType.unauthorized,
        message: 'resource_unauthorized',
        code: 'resource_unauthorized',
        statusCode: status,
      );
    }
    if (status == 404) {
      return const ApiError(
        type: ApiErrorType.business,
        message: 'resource_not_found',
        code: 'resource_not_found',
        statusCode: 404,
      );
    }
    return ApiError(
      type: ApiErrorType.server,
      message: 'resource_http_error',
      code: 'resource_http_error',
      statusCode: status,
    );
  }

  DateTime _resourceValidUntil(Map<String, List<String>> headers) {
    final lifetime = ForumResourceMetadataPolicy.cacheLifetime(headers);
    return DateTime.now().add(lifetime);
  }

  Stream<List<int>> _directResourceStream(Stream<List<int>> source) async* {
    var received = 0;
    try {
      await for (final chunk in source) {
        received += chunk.length;
        yield chunk;
      }
    } on DioException catch (error) {
      throw YamiboResourceStreamException(
        error: _mapDioError(error),
        bytesReceived: received,
      );
    } catch (_) {
      throw YamiboResourceStreamException(
        error: const ApiError(
          type: ApiErrorType.network,
          message: 'resource_stream_failed',
          code: 'resource_stream_failed',
        ),
        bytesReceived: received,
      );
    }
  }

  Future<void> _cancelResourceBodyBestEffort(Stream<List<int>> source) async {
    final iterator = StreamIterator<List<int>>(source);
    await _cancelResourceIteratorBestEffort(iterator);
  }

  Future<void> _cancelResourceIteratorBestEffort(
    StreamIterator<List<int>> iterator,
  ) async {
    try {
      await iterator.cancel();
    } catch (_) {
      // Resource cleanup must not replace the already classified response.
    }
  }
}

class _YamiboResourcePrefix {
  const _YamiboResourcePrefix({required this.bytes, required this.tail});

  final List<int> bytes;
  final List<int>? tail;
}
