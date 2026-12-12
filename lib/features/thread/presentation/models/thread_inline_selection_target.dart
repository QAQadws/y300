import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';

/// Scoped text region inside a post card that can enter inline selection.
enum ThreadPostSelectionZone { body, comments, ratings }

/// Context captured from a long-press gesture before opening post actions.
@immutable
class ThreadPostActionTrigger {
  const ThreadPostActionTrigger({
    required this.post,
    this.zone = ThreadPostSelectionZone.body,
    this.chunkOrdinal,
    this.globalPosition,
  });

  final ThreadPost post;
  final ThreadPostSelectionZone zone;
  final int? chunkOrdinal;
  final Offset? globalPosition;
}

/// Active inline text selection state scoped to one zone of one post.
@immutable
class ThreadInlineSelectionTarget {
  const ThreadInlineSelectionTarget({
    required this.pid,
    required this.zone,
    this.chunkOrdinal,
    this.initialSelectionPosition,
    required this.session,
  });

  final String pid;
  final ThreadPostSelectionZone zone;
  final int? chunkOrdinal;
  final Offset? initialSelectionPosition;
  final Object session;

  bool matchesBody(String postPid, {int? chunkOrdinal}) =>
      zone == ThreadPostSelectionZone.body &&
      pid == postPid &&
      this.chunkOrdinal == chunkOrdinal;

  bool matchesComments(String postPid) =>
      zone == ThreadPostSelectionZone.comments && pid == postPid;

  bool matchesRatings(String postPid) =>
      zone == ThreadPostSelectionZone.ratings && pid == postPid;
}
