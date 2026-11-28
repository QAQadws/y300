import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:y300/core/network/waf/waf.dart';

void main() {
  final request = WafChallengeRecoveryRequest(
    triggeringUri: Uri.parse('https://bbs.yamibo.com/index.php?mobile=2'),
    method: 'GET',
    evidence: WafChallengeEvidence.httpStatus405,
    userAgent: 'test-agent',
  );

  test(
    'reports unavailable while no foreground launcher is attached',
    () async {
      final coordinator = WafChallengeRecoveryCoordinator();
      expect(
        await coordinator.recover(request),
        WafChallengeRecoveryResult.unavailable,
      );
    },
  );

  test('deduplicates concurrent status and header recovery requests', () async {
    final coordinator = WafChallengeRecoveryCoordinator();
    final completer = Completer<WafChallengeRecoveryResult>();
    var launchCount = 0;
    coordinator.attachLauncher((_) {
      launchCount += 1;
      return completer.future;
    });

    final first = coordinator.recover(request);
    final second = coordinator.recover(
      WafChallengeRecoveryRequest(
        triggeringUri: request.triggeringUri,
        method: 'GET',
        evidence: WafChallengeEvidence.httpAutoRatelimit,
        userAgent: request.userAgent,
      ),
    );
    expect(launchCount, 1);

    completer.complete(WafChallengeRecoveryResult.verified);
    expect(await first, WafChallengeRecoveryResult.verified);
    expect(await second, WafChallengeRecoveryResult.verified);
  });

  test('only suppresses verified or cancelled attempts', () async {
    var now = DateTime.utc(2026, 8, 3);
    final coordinator = WafChallengeRecoveryCoordinator(
      retryCooldown: const Duration(seconds: 10),
      now: () => now,
    );
    var launchCount = 0;
    var nextResult = WafChallengeRecoveryResult.verified;
    coordinator.attachLauncher((_) async {
      launchCount += 1;
      return nextResult;
    });

    expect(
      await coordinator.recover(request),
      WafChallengeRecoveryResult.verified,
    );
    expect(
      await coordinator.recover(request),
      WafChallengeRecoveryResult.coolingDown,
    );
    expect(launchCount, 1);

    now = now.add(const Duration(seconds: 11));
    nextResult = WafChallengeRecoveryResult.unavailable;
    expect(
      await coordinator.recover(request),
      WafChallengeRecoveryResult.unavailable,
    );
    expect(launchCount, 2);

    expect(
      await coordinator.recover(request),
      WafChallengeRecoveryResult.unavailable,
    );
    expect(launchCount, 3);

    nextResult = WafChallengeRecoveryResult.cancelled;
    expect(
      await coordinator.recover(request),
      WafChallengeRecoveryResult.cancelled,
    );
    expect(
      await coordinator.recover(request),
      WafChallengeRecoveryResult.coolingDown,
    );
  });

  test(
    'home success neither verifies nor suppresses a queued sign-in read',
    () async {
      final coordinator = WafChallengeRecoveryCoordinator();
      final home = Completer<WafChallengeRecoveryResult>();
      final read = Completer<WafChallengeRecoveryResult>();
      final readLaunched = Completer<void>();
      final signIn = _signInRequest();
      final launched = <Uri>[];
      coordinator.attachLauncher((request) {
        launched.add(request.triggeringUri);
        if (request.readTarget == null) return home.future;
        readLaunched.complete();
        return read.future;
      });

      final homeResult = coordinator.recover(request);
      final cancelled = coordinator.recover(
        _signInRequest(isCancelled: () => home.isCompleted),
      );
      final signInResult = coordinator.recover(signIn);
      final concurrent = coordinator.recover(_signInRequest());
      expect(launched, [request.triggeringUri]);

      home.complete(WafChallengeRecoveryResult.verified);
      expect(await homeResult, WafChallengeRecoveryResult.verified);
      expect(await cancelled, WafChallengeRecoveryResult.unavailable);
      await readLaunched.future;
      expect(launched, [request.triggeringUri, signIn.triggeringUri]);
      read.complete(WafChallengeRecoveryResult.failed);
      expect(await signInResult, WafChallengeRecoveryResult.failed);
      expect(await concurrent, WafChallengeRecoveryResult.failed);
    },
  );

  test(
    'late success from a cancelled sign-in read cannot clear its replacement',
    () async {
      final coordinator = WafChallengeRecoveryCoordinator();
      final retired = Completer<WafChallengeRecoveryResult>();
      var launchCount = 0;
      coordinator.attachLauncher((_) async {
        launchCount++;
        return launchCount == 1
            ? retired.future
            : WafChallengeRecoveryResult.failed;
      });
      var cancelled = false;
      final oldRead = coordinator.recover(
        _signInRequest(isCancelled: () => cancelled),
      );
      cancelled = true;
      final newRead = coordinator.recover(_signInRequest());
      retired.complete(WafChallengeRecoveryResult.verified);

      expect(await oldRead, WafChallengeRecoveryResult.unavailable);
      expect(await newRead, WafChallengeRecoveryResult.failed);
      expect(launchCount, 2);
    },
  );

  test('launcher failures are contained', () async {
    final coordinator = WafChallengeRecoveryCoordinator();
    coordinator.attachLauncher((_) => throw StateError('route failed'));
    expect(
      await coordinator.recover(request),
      WafChallengeRecoveryResult.failed,
    );

    // A launch failure is infrastructure state, not a user cancellation;
    // the next request may try again immediately.
    expect(
      await coordinator.recover(request),
      WafChallengeRecoveryResult.failed,
    );
  });
}

WafChallengeRecoveryRequest _signInRequest({bool Function()? isCancelled}) {
  final uri = Uri.parse(
    'https://bbs.yamibo.com/plugin.php?id=zqlj_sign&mobile=2',
  );
  return WafChallengeRecoveryRequest(
    triggeringUri: uri,
    method: 'GET',
    evidence: WafChallengeEvidence.httpStatus405,
    readTarget: WafChallengeReadTarget(
      uri: uri,
      accountId: '42',
      probe: () async => WafChallengeClearance.challenged,
    ),
    isCancelled: isCancelled,
  );
}
