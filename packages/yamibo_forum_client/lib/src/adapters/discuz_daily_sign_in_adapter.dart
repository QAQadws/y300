import '../client/forum_client_config.dart';
import '../contracts/data_command_contract.dart';
import '../contracts/data_read_contract.dart';
import '../contracts/forum_daily_sign_in.dart';
import '../network/forum_network.dart';
import '../network/forum_request.dart';
import '../network/forum_request_profile.dart';
import '../network/forum_response.dart';
import '../network/forum_transport.dart';
import '../parsing/discuz_html_document.dart';
import 'discuz_daily_sign_in_command_evidence.dart';
import 'discuz_daily_sign_in_page_parser.dart';

/// Network-only mobile sign-in source shared by the read and command ports.
/// No document or snapshot cache is used.
final class DiscuzDailySignInAdapter {
  /// Creates an adapter over the one shared forum transport.
  DiscuzDailySignInAdapter({
    required ForumClientConfig config,
    required this.network,
    required this.requestProfiles,
    this.parser = const DiscuzDailySignInPageParser(),
    this.createPreparationTimer = Stopwatch.new,
  }) : _pageUri = config.siteOrigin.replace(
         path: '/plugin.php',
         queryParameters: const {'id': 'zqlj_sign', 'mobile': '2'},
       );

  final Uri _pageUri;

  /// Shared transport owned by the host.
  final ForumClientNetwork network;

  /// Mobile HTML browser identity used by this source.
  final ForumRequestProfileResolver requestProfiles;

  /// Read-only parser for the current page.
  final DiscuzDailySignInPageParser parser;

  /// Monotonic expiry timer factory, replaceable for deterministic tests.
  final Stopwatch Function() createPreparationTimer;

  /// Source-declared status and optional statistics support.
  ForumDailySignInSourceCapabilities get capabilities =>
      ForumDailySignInSourceCapabilities(
        values: DataCapabilitySet.supported(
          ForumDailySignInReadCapability.values,
        ),
      );

  /// Command support; positive attribution awaits observed response evidence.
  ForumDailySignInCommandCapabilities get commandCapabilities =>
      ForumDailySignInCommandCapabilities(
        values: DataCapabilitySet.from(
          supported: const [ForumDailySignInCommandCapability.signIn],
          unsupported: const [
            ForumDailySignInCommandCapability.readBackConfirmation,
          ],
        ),
      );

  /// Reads the current user's status directly from the forum.
  Future<
    DataReadResult<ForumDailySignInSnapshot, ForumDailySignInReadCapabilities>
  >
  load(ForumDailySignInQuery query) async {
    final result = await _readPage(query.userId, query.cancellation);
    if (result
        case DataReadFailure<
              DiscuzDailySignInPage,
              ForumDailySignInReadCapabilities
            >
            failure) {
      return failure.retype();
    }
    final success =
        result
            as DataReadSuccess<
              DiscuzDailySignInPage,
              ForumDailySignInReadCapabilities
            >;
    return DataReadSuccess(
      data: success.data.snapshot,
      capabilities: success.capabilities,
      metadata: success.metadata,
    );
  }

  /// Reads the page once and retains its action only inside an opaque proof.
  Future<
    DataReadResult<
      ForumDailySignInPreparation,
      ForumDailySignInReadCapabilities
    >
  >
  prepare(ForumDailySignInQuery query) async {
    final prepared = await _readPage(query.userId, query.cancellation);
    if (prepared
        case DataReadFailure<
              DiscuzDailySignInPage,
              ForumDailySignInReadCapabilities
            >
            failure) {
      return failure.retype();
    }
    final success =
        (prepared
            as DataReadSuccess<
              DiscuzDailySignInPage,
              ForumDailySignInReadCapabilities
            >);
    return DataReadSuccess(
      data: ForumDailySignInPreparation(
        snapshot: success.data.snapshot,
        token: _DiscuzDailySignInToken(
          owner: this,
          page: success.data,
          cancellation: query.cancellation,
          timer: createPreparationTimer()..start(),
        ),
      ),
      capabilities: success.capabilities,
      metadata: success.metadata,
    );
  }

  /// Consumes a proof or prepares a fresh page, then submits at most once.
  /// The caller owns any subsequent state readback.
  Future<DataCommandResult<ForumDailySignInReceipt>> execute(
    ForumDailySignInRequest request,
  ) async {
    var proof = request.preparationToken;
    if (proof == null) {
      final prepared = await prepare(
        ForumDailySignInQuery(
          userId: request.userId,
          cancellation: request.cancellation,
        ),
      );
      if (prepared
          case DataReadFailure<
                ForumDailySignInPreparation,
                ForumDailySignInReadCapabilities
              >
              failure) {
        return DataCommandNotSent(_notSentFailure(failure));
      }
      proof = prepared.dataOrNull!.token;
    }
    if (proof is! _DiscuzDailySignInToken ||
        !identical(proof.owner, this) ||
        proof.page.snapshot.userId != request.userId ||
        proof.consumed) {
      return _invalidPreparation();
    }
    final page = proof.page;
    // Claim before awaiting the send gate so concurrent consumers cannot send
    // the same action twice, including after a failed authorization.
    proof.consumed = true;
    if (!proof.isValid) return _invalidPreparation();
    if (request.expectedForumDay != null &&
        request.expectedForumDay != page.snapshot.forumDay) {
      return const DataCommandNotSent(
        DataCommandFailure(
          kind: DataCommandFailureKind.validation,
          retryPolicy: DataCommandRetryPolicy.explicitOnly,
          code: 'daily_sign_in_forum_day_changed',
          diagnosticMessage: 'daily_sign_in_forum_day_changed',
        ),
      );
    }
    if (page.snapshot.status == ForumDailySignInStatus.signed) {
      return const DataCommandNotSent(
        DataCommandFailure(
          kind: DataCommandFailureKind.validation,
          retryPolicy: DataCommandRetryPolicy.never,
          code: 'daily_sign_in_already_signed',
          diagnosticMessage: 'daily_sign_in_already_signed',
        ),
      );
    }
    if (request.cancellation?.isCancelled ?? false) {
      return const DataCommandNotSent(
        DataCommandFailure(
          kind: DataCommandFailureKind.cancelled,
          retryPolicy: DataCommandRetryPolicy.explicitOnly,
          code: 'daily_sign_in_cancelled_before_send',
          diagnosticMessage: 'daily_sign_in_cancelled_before_send',
        ),
      );
    }

    // Only the fresh, validated page may supply this opaque one-use action.
    final signUri = page.signUri;
    if (signUri == null) {
      return const DataCommandNotSent(
        DataCommandFailure(
          kind: DataCommandFailureKind.parse,
          retryPolicy: DataCommandRetryPolicy.explicitOnly,
          code: 'daily_sign_in_action_missing',
          diagnosticMessage: 'daily_sign_in_action_missing',
        ),
      );
    }
    if (request.beforeSend case final beforeSend?) {
      ForumDailySignInSendAuthorization authorization;
      try {
        authorization = await beforeSend(
          ForumDailySignInPreparedAttempt(
            userId: page.snapshot.userId,
            forumDay: page.snapshot.forumDay,
          ),
        );
      } catch (_) {
        authorization = ForumDailySignInSendAuthorization.unavailable;
      }
      switch (authorization) {
        case ForumDailySignInSendAuthorization.allow:
          break;
        case ForumDailySignInSendAuthorization.suppress:
          return const DataCommandNotSent(
            DataCommandFailure(
              kind: DataCommandFailureKind.validation,
              retryPolicy: DataCommandRetryPolicy.explicitOnly,
              code: 'daily_sign_in_send_suppressed',
              diagnosticMessage: 'daily_sign_in_send_suppressed',
            ),
          );
        case ForumDailySignInSendAuthorization.unavailable:
          return const DataCommandNotSent(
            DataCommandFailure(
              kind: DataCommandFailureKind.unknown,
              retryPolicy: DataCommandRetryPolicy.explicitOnly,
              code: 'daily_sign_in_send_gate_failed',
              diagnosticMessage: 'daily_sign_in_send_gate_failed',
            ),
          );
      }
    }
    if (request.cancellation?.isCancelled ?? false) {
      return const DataCommandNotSent(
        DataCommandFailure(
          kind: DataCommandFailureKind.cancelled,
          retryPolicy: DataCommandRetryPolicy.explicitOnly,
          code: 'daily_sign_in_cancelled_before_send',
          diagnosticMessage: 'daily_sign_in_cancelled_before_send',
        ),
      );
    }
    if (!proof.isValid) return _invalidPreparation();
    ForumTransportResult<ForumResponse<Object?>> sent;
    try {
      sent = await network.send(
        ForumRequest(
          method: ForumRequestMethod.get,
          uri: signUri,
          context: const ForumRequestContext(
            operation: 'profile.daily_sign_in.submit',
            module: 'profile',
            pageKind: 'daily_sign_in.submit',
            silent: true,
          ),
          headers: requestProfiles
              .resolve(ForumRequestProfileKind.mobileHtml, referer: _pageUri)
              .headers,
          followRedirects: false,
          allowWafReplay: false,
          cancellation: request.cancellation,
        ),
      );
    } catch (_) {
      return const DataCommandOutcomeUnknown(
        DataCommandFailure(
          kind: DataCommandFailureKind.unknown,
          retryPolicy: DataCommandRetryPolicy.explicitOnly,
          code: 'daily_sign_in_transport_unconfirmed',
          diagnosticMessage: 'daily_sign_in_transport_unconfirmed',
        ),
      );
    }

    final observation = _textObservation(sent);
    return unconfirmedDailySignInPostSend(observation);
  }

  DataCommandNotSent<ForumDailySignInReceipt> _invalidPreparation() =>
      const DataCommandNotSent(
        DataCommandFailure(
          kind: DataCommandFailureKind.validation,
          retryPolicy: DataCommandRetryPolicy.explicitOnly,
          code: 'daily_sign_in_preparation_invalid',
          diagnosticMessage: 'daily_sign_in_preparation_invalid',
        ),
      );

  Future<
    DataReadResult<DiscuzDailySignInPage, ForumDailySignInReadCapabilities>
  >
  _readPage(String userId, ForumRequestCancellation? cancellation) async {
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(userId)) {
      return const DataReadFailure(
        kind: DataReadFailureKind.business,
        code: 'daily_sign_in_user_invalid',
        diagnosticMessage: 'daily_sign_in_user_invalid',
      );
    }
    if (cancellation?.isCancelled ?? false) {
      return const DataReadFailure(
        kind: DataReadFailureKind.cancelled,
        code: 'daily_sign_in_read_cancelled',
        diagnosticMessage: 'daily_sign_in_read_cancelled',
      );
    }
    ForumTransportResult<ForumResponse<Object?>> result;
    try {
      result = await network.send(
        ForumRequest(
          method: ForumRequestMethod.get,
          uri: _pageUri,
          context: const ForumRequestContext(
            operation: 'profile.daily_sign_in.read',
            module: 'profile',
            pageKind: 'daily_sign_in',
          ),
          headers: requestProfiles
              .resolve(ForumRequestProfileKind.mobileHtml)
              .headers,
          followRedirects: false,
          wafReadVerification: ForumWafReadVerification(
            accountId: userId,
            accepts: (response) => _acceptsRecoveryRead(response, userId),
          ),
          cancellation: cancellation,
        ),
      );
    } catch (_) {
      return const DataReadFailure(
        kind: DataReadFailureKind.unknown,
        code: 'daily_sign_in_read_unknown',
        diagnosticMessage: 'daily_sign_in_read_unknown',
      );
    }
    if (result case ForumTransportError<ForumResponse<Object?>>(
      :final failure,
    )) {
      return DataReadFailure(
        kind: failure.statusCode == 404
            ? DataReadFailureKind.unsupported
            : failure.statusCode == 401 || failure.statusCode == 403
            ? DataReadFailureKind.unauthorized
            : toReadFailureKind(failure.kind),
        code: 'daily_sign_in_transport_failed',
        statusCode: failure.statusCode,
        diagnosticMessage: 'daily_sign_in_transport_failed',
      );
    }
    final response =
        (result as ForumTransportSuccess<ForumResponse<Object?>>).response;
    if (response.statusCode != 200 || response.body is! String) {
      return DataReadFailure(
        kind: response.statusCode == 401 || response.statusCode == 403
            ? DataReadFailureKind.unauthorized
            : response.statusCode == 404
            ? DataReadFailureKind.unsupported
            : DataReadFailureKind.parse,
        code: 'daily_sign_in_response_invalid',
        statusCode: response.statusCode,
        diagnosticMessage: 'daily_sign_in_response_invalid',
      );
    }
    try {
      final page = _parsePage(response, userId);
      return DataReadSuccess(
        data: page,
        capabilities: ForumDailySignInReadCapabilities(
          values: DataCapabilitySet.from(
            supported: [
              ForumDailySignInReadCapability.todayStatus,
              if (page.snapshot.statistics != null)
                ForumDailySignInReadCapability.orderedStatistics,
            ],
            unsupported: [
              if (page.snapshot.statistics == null)
                ForumDailySignInReadCapability.orderedStatistics,
            ],
          ),
        ),
        metadata: const DataReadMetadata.network(),
      );
    } on DiscuzDailySignInParseFailure catch (failure) {
      return DataReadFailure(
        kind: failure.kind,
        code: failure.code,
        diagnosticMessage: failure.code,
      );
    } catch (_) {
      return const DataReadFailure(
        kind: DataReadFailureKind.parse,
        code: 'daily_sign_in_parse_failed',
        diagnosticMessage: 'daily_sign_in_parse_failed',
      );
    }
  }

  bool _acceptsRecoveryRead(ForumResponse<String> response, String userId) {
    if (response.statusCode != 200) return false;
    try {
      _parsePage(response, userId);
      return true;
    } on DiscuzDailySignInParseFailure {
      return false;
    }
  }

  DiscuzDailySignInPage _parsePage(
    ForumResponse<Object?> response,
    String userId,
  ) => parser.parseDocument(
    DiscuzHtmlDocument.forResponse(response).document,
    requestedUri: _pageUri,
    sourceUri: response.uri,
    expectedUserId: userId,
  );

  DataCommandFailure _notSentFailure(
    DataReadFailure<
      ForumDailySignInPreparation,
      ForumDailySignInReadCapabilities
    >
    read,
  ) {
    final kind = switch (read.kind) {
      DataReadFailureKind.unauthorized =>
        DataCommandFailureKind.unauthenticated,
      DataReadFailureKind.cancelled => DataCommandFailureKind.cancelled,
      DataReadFailureKind.timeout => DataCommandFailureKind.timeout,
      DataReadFailureKind.network => DataCommandFailureKind.network,
      DataReadFailureKind.server => DataCommandFailureKind.server,
      DataReadFailureKind.parse => DataCommandFailureKind.parse,
      DataReadFailureKind.unsupported => DataCommandFailureKind.unsupported,
      DataReadFailureKind.business => DataCommandFailureKind.validation,
      DataReadFailureKind.unknown => DataCommandFailureKind.unknown,
    };
    return DataCommandFailure(
      kind: kind,
      retryPolicy: kind == DataCommandFailureKind.unsupported
          ? DataCommandRetryPolicy.never
          : DataCommandRetryPolicy.explicitOnly,
      code: read.code,
      statusCode: read.statusCode,
      diagnosticMessage: read.diagnosticMessage,
    );
  }

  ForumTransportResult<ForumResponse<String>> _textObservation(
    ForumTransportResult<ForumResponse<Object?>> result,
  ) => switch (result) {
    ForumTransportError<ForumResponse<Object?>>(:final failure) =>
      ForumTransportError(failure),
    ForumTransportSuccess<ForumResponse<Object?>>(:final response) =>
      ForumTransportSuccess(
        ForumResponse(
          uri: response.uri,
          statusCode: response.statusCode,
          headers: const {},
          body: response.body is String ? response.body as String : '',
        ),
      ),
  };
}

/// Read contract backed by a shared sign-in adapter.
final class DiscuzDailySignInRepository
    implements
        ForumDailySignInRepository,
        ForumDailySignInPreparationRepository {
  /// Creates the read port.
  const DiscuzDailySignInRepository(this._adapter);

  final DiscuzDailySignInAdapter _adapter;

  @override
  ForumDailySignInSourceCapabilities get capabilities => _adapter.capabilities;

  @override
  Future<
    DataReadResult<ForumDailySignInSnapshot, ForumDailySignInReadCapabilities>
  >
  load(ForumDailySignInQuery query) => _adapter.load(query);

  @override
  Future<
    DataReadResult<
      ForumDailySignInPreparation,
      ForumDailySignInReadCapabilities
    >
  >
  prepare(ForumDailySignInQuery query) => _adapter.prepare(query);
}

final class _DiscuzDailySignInToken
    implements ForumDailySignInPreparationToken {
  _DiscuzDailySignInToken({
    required this.owner,
    required this.page,
    required this.cancellation,
    required this.timer,
  });

  final DiscuzDailySignInAdapter owner;
  final DiscuzDailySignInPage page;
  final ForumRequestCancellation? cancellation;
  final Stopwatch timer;
  bool consumed = false;

  bool get isValid =>
      !(cancellation?.isCancelled ?? false) &&
      timer.elapsed < const Duration(seconds: 30);

  @override
  String toString() => 'ForumDailySignInPreparationToken(redacted)';
}

/// Command contract backed by a shared sign-in adapter.
final class DiscuzDailySignInCommandAdapter implements ForumDailySignInCommand {
  /// Creates the command port.
  const DiscuzDailySignInCommandAdapter(this._adapter);

  final DiscuzDailySignInAdapter _adapter;

  @override
  ForumDailySignInCommandCapabilities get capabilities =>
      _adapter.commandCapabilities;

  @override
  Future<DataCommandResult<ForumDailySignInReceipt>> execute(
    ForumDailySignInRequest request,
  ) => _adapter.execute(request);
}
