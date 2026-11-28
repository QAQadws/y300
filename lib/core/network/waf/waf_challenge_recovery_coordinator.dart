import 'dart:async';

import 'package:y300/core/network/browser_user_agents.dart';
import 'package:y300/core/network/waf/waf_challenge_clearance.dart';
import 'package:y300/core/network/waf/waf_challenge_detector.dart';

/// Result of a background WAF recovery attempt.
///
/// [verified] is the only result that permits the transport layer to replay a
/// request. The other values are intentionally explicit so that an
/// unavailable host is not treated like a user cancellation or a successful
/// verification when applying the loop-prevention cooldown.
enum WafChallengeRecoveryResult {
  verified,
  cancelled,
  unavailable,
  coolingDown,
  failed,
}

typedef WafChallengeRecoveryLauncher =
    Future<WafChallengeRecoveryResult> Function(
      WafChallengeRecoveryRequest request,
    );
typedef WafChallengeRecoveryDetach = void Function();

final class WafChallengeRecoveryRequest {
  const WafChallengeRecoveryRequest({
    required this.triggeringUri,
    required this.method,
    required this.evidence,
    this.userAgent = BrowserUserAgents.mobile,
    this.readTarget,
    this.isCancelled,
  });

  final Uri triggeringUri;
  final String method;
  final WafChallengeEvidence evidence;
  final String userAgent;
  final WafChallengeReadTarget? readTarget;
  final bool Function()? isCancelled;
}

/// A read-only endpoint that needs its own browser visit and native proof.
final class WafChallengeReadTarget {
  const WafChallengeReadTarget({
    required this.uri,
    required this.accountId,
    required this.probe,
  });

  final Uri uri;
  final String accountId;
  final Future<WafChallengeClearance> Function() probe;
}

typedef _RecoveryScope = ({Uri uri, String accountId, String userAgent});

/// Bridges transport-level challenge detection to one background browser.
///
/// The coordinator deliberately knows nothing about Flutter navigation or a
/// WebView. Concurrent requests in the same scope share one future. Other
/// scopes wait for the browser to retire and obtain their own verification.
final class WafChallengeRecoveryCoordinator {
  WafChallengeRecoveryCoordinator({
    Duration retryCooldown = const Duration(seconds: 10),
    DateTime Function()? now,
  }) : _retryCooldown = retryCooldown,
       _now = now ?? DateTime.now;

  final Duration _retryCooldown;
  final DateTime Function() _now;

  WafChallengeRecoveryLauncher? _launcher;
  ({
    _RecoveryScope? scope,
    Future<WafChallengeRecoveryResult> future,
    bool Function()? isCancelled,
  })?
  _inFlight;
  final _lastSuppressedAt = <_RecoveryScope?, DateTime>{};

  WafChallengeRecoveryDetach attachLauncher(
    WafChallengeRecoveryLauncher launcher,
  ) {
    _launcher = launcher;
    return () {
      if (identical(_launcher, launcher)) {
        _launcher = null;
      }
    };
  }

  Future<WafChallengeRecoveryResult> recover(
    WafChallengeRecoveryRequest request,
  ) {
    if (request.isCancelled?.call() == true) {
      return Future.value(WafChallengeRecoveryResult.unavailable);
    }
    final target = request.readTarget;
    final scope = target == null
        ? null
        : (
            uri: target.uri,
            accountId: target.accountId,
            userAgent: request.userAgent,
          );
    final inFlight = _inFlight;
    if (inFlight != null) {
      if (inFlight.scope == scope &&
          (scope == null || inFlight.isCancelled?.call() != true)) {
        return inFlight.future;
      }
      return inFlight.future.then((_) => recover(request));
    }
    final launcher = _launcher;
    if (launcher == null || _isCoolingDown(scope)) {
      return Future<WafChallengeRecoveryResult>.value(
        launcher == null
            ? WafChallengeRecoveryResult.unavailable
            : WafChallengeRecoveryResult.coolingDown,
      );
    }

    late final Future<WafChallengeRecoveryResult> future;
    future = _launchSafely(launcher, request)
        .then((result) {
          // The account-bound read may expire while the browser is retiring.
          if (scope != null && request.isCancelled?.call() == true) {
            return WafChallengeRecoveryResult.unavailable;
          }
          if (result == WafChallengeRecoveryResult.verified ||
              result == WafChallengeRecoveryResult.cancelled) {
            _lastSuppressedAt[scope] = _now();
          }
          return result;
        })
        .whenComplete(() {
          if (identical(_inFlight?.future, future)) {
            _inFlight = null;
          }
        });
    _inFlight = (
      scope: scope,
      future: future,
      isCancelled: request.isCancelled,
    );
    return future;
  }

  bool _isCoolingDown(_RecoveryScope? scope) {
    final now = _now();
    _lastSuppressedAt.removeWhere(
      (_, time) => now.difference(time) >= _retryCooldown,
    );
    return _lastSuppressedAt.containsKey(scope);
  }

  Future<WafChallengeRecoveryResult> _launchSafely(
    WafChallengeRecoveryLauncher launcher,
    WafChallengeRecoveryRequest request,
  ) async {
    try {
      return await launcher(request);
    } catch (_) {
      return WafChallengeRecoveryResult.failed;
    }
  }
}
