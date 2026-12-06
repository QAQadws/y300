import 'package:flutter/material.dart';
import 'package:y300/features/content_rendering_shared/content_rendering.dart';
import 'package:y300/features/cache/domain/models/forum_image_load_spec.dart';
import 'package:y300/features/cache/domain/models/image_cache_models.dart';
import 'package:yamibo_forum_client/yamibo_forum_client_contracts.dart';
import 'package:y300/features/thread/presentation/html_rendering/thread_post_html_first_body.dart';
import 'package:y300/features/thread/presentation/widgets/thread_detail_theme.dart';

/// Controls which interactions a reusable post card is allowed to expose.
///
/// The parser-mode page uses [full]. Comment surfaces use [readOnly], so they
/// can reuse the same post rendering implementation without presenting
/// no-op author, image, rating or post-action controls.
@immutable
class ThreadPostCardInteractionPolicy {
  const ThreadPostCardInteractionPolicy({
    required this.allowAuthorProfile,
    required this.allowPostLinks,
    required this.allowImageOpen,
    required this.allowImageFallbackCopy,
    required this.allowPostActions,
    required this.allowCommentAuthorProfile,
    this.allowRatingAuthorProfile = true,
    required this.showPoll,
    required this.showComments,
    required this.showRating,
  });

  const ThreadPostCardInteractionPolicy.full()
    : this(
        allowAuthorProfile: true,
        allowPostLinks: true,
        allowImageOpen: true,
        allowImageFallbackCopy: true,
        allowPostActions: true,
        allowCommentAuthorProfile: true,
        allowRatingAuthorProfile: true,
        showPoll: true,
        showComments: true,
        showRating: true,
      );

  const ThreadPostCardInteractionPolicy.readOnly()
    : this(
        allowAuthorProfile: false,
        allowPostLinks: true,
        allowImageOpen: false,
        allowImageFallbackCopy: false,
        allowPostActions: false,
        allowCommentAuthorProfile: false,
        allowRatingAuthorProfile: false,
        showPoll: false,
        showComments: false,
        showRating: false,
      );

  final bool allowAuthorProfile;
  final bool allowPostLinks;
  final bool allowImageOpen;
  final bool allowImageFallbackCopy;
  final bool allowPostActions;
  final bool allowCommentAuthorProfile;
  final bool allowRatingAuthorProfile;
  final bool showPoll;
  final bool showComments;
  final bool showRating;
}

/// Immutable context for reusable HTML post cards.
///
/// Hosts supply image ownership and layout hooks; body presentation and
/// viewport state remain in their existing owners.
@immutable
class ThreadPostRenderContext {
  const ThreadPostRenderContext({
    required this.palette,
    required this.imageReferer,
    required this.renderOwnerFor,
    this.imageRefererFor = _emptyImageReferer,
    this.onImageLayoutShift,
    this.imageFallbackAspectRatioFor,
    this.onBlockImageResolved,
    this.onImageDiagnostics,
    this.bodyPresentationFor,
    this.imageViewportCoordinator,
  });

  final ThreadDetailNativePalette palette;
  final String? imageReferer;
  final String Function(ThreadPost post) renderOwnerFor;
  final String Function(ThreadPost post) imageRefererFor;
  final void Function(ForumHtmlImageLayoutShift shift)? onImageLayoutShift;
  final double? Function(
    ThreadPost post,
    ForumImageLoadSpec spec,
    ImageCacheRequest request,
  )?
  imageFallbackAspectRatioFor;
  final void Function(
    ThreadPost post,
    ForumImageLoadSpec spec,
    ImageCacheRequest request,
    Size size,
  )?
  onBlockImageResolved;
  final ThreadPostHtmlFirstImageDiagnostics? onImageDiagnostics;
  final ForumHtmlBodyPresentation? Function(ThreadPost post)?
  bodyPresentationFor;
  final ForumHtmlImageViewportCoordinator? imageViewportCoordinator;

  static String commentRenderOwner({
    required String sourceTid,
    required String pid,
  }) {
    final tid = sourceTid.trim().isEmpty ? 'unknown-thread' : sourceTid.trim();
    final postId = pid.trim().isEmpty ? 'unknown-post' : pid.trim();
    return 'comic-comment-$tid-$postId';
  }

  static String _emptyImageReferer(ThreadPost post) => '';
}
