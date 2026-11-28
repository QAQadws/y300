# yamibo_forum_client

`yamibo_forum_client` is an unofficial pure-Dart read, basic-authentication,
and structured-command client used by Y300 for Yamibo forum data. It owns request descriptions,
Discuz/HTML adapters, parsing, source-neutral models, capabilities, command
outcomes, cache codecs, transport error mapping, and the protocol side of WAF
recovery.

The package remains unpublished (`publish_to: none`) and can be consumed using
a local path or a Git dependency targeting this monorepo subdirectory. Version
`0.10.x` is governed by [VERSIONING.md](VERSIONING.md); API maturity is listed
in [API_STABILITY.md](API_STABILITY.md). The package is licensed under
`GPL-3.0-only`; see [LICENSE](LICENSE). A Chinese guide is available in
[README.zh-CN.md](README.zh-CN.md).

## Public boundaries

- `yamibo_forum_client.dart`: facade, standard builder, standalone runtime
  ports, stores, and configuration;
- `yamibo_forum_client_contracts.dart`: source-neutral contracts, models,
  capabilities, read results, and stable reference/image helpers;
- `yamibo_forum_client_adapters.dart`: the experimental adapter factory and
  the small parser/mapper surface required by advanced composition roots.

Applications should consume the facade or contracts barrel. Do not import
package `src/` files.

## Passive message attention

`ForumMessageAttentionObservation` describes verified viewer evidence using
`unknown`, `absent`, and `present`. These are message-center arrival indicators,
including Discuz announcements, rather than conversation unread flags. A mobile
aggregate does not establish either category; incomplete evidence never implies
zero. `notificationCount` is optional and never counts private messages.

The experimental adapters barrel exports `DiscuzMessageAttentionHtmlParser`
and `DiscuzMessageAttentionApiParser`. Both take `siteOrigin` and parse with
`sourceUri` (the final response URI) and `expectedUserId`. They return `null`
for unsupported or untrusted responses and retain individual unknown fields.
HTML requires a complete document, a unique head `discuz_uid`, and supported
public mobile/desktop navigation. API input is an already decoded envelope
with `Variables.member_uid`; raw JSON decoding and duplicate-key handling are
the decoder's responsibility. `space.uid` never establishes viewer identity.

HTML evidence belongs to the public navigation shell across supported index,
forum, public-space, search, tag, portal/group, and read-only editor-preparation
routes. Request and final-response policies distinguish these reads from
commands and consuming PM/notice/follow pages, whose shell can retain a
pre-consumption member snapshot. Unknown plugin operations and partial/AJAX
responses are not inferred safe. Missing navigation, including a template's
`nofooter` mode, remains unknown. The default touch profile-only footer can
establish a positive aggregate hint, but its absent dot alone cannot establish
zero. API modules remain `forumindex`, `forumdisplay`, `viewthread`, `profile`,
`myfavforum`, `myfavthread`, and `smiley` (versions 1–4). Supported templates have
self-contained fixtures in the package.

The parsers remain pure and perform no I/O or publication. To observe existing
network reads, pass a `ForumMessageAttentionObserver` as
`messageAttentionObserver` to the builder or adapter factory. Its synchronous
`captureRequest()` may return null to skip a request; otherwise it binds the
verified viewer, a positive send-time sequence, and an opaque immutable owner
token. `onObservation()` receives that same context. Hosts must recheck current
account/session/source ownership and merge evidence by sequence and coverage.
Observer failures never change the business response.

The package wraps the shared transport once and samples only eligible,
uncancelled GETs with successful final 2xx responses and supported same-site
request/response routes. Authentication and formhash preflights, consuming
message/notice reads, writes, bytes, and cache replay do not publish. WAF replay
remains transport-owned; resource streams and multipart capabilities are
preserved. No observer keeps the original network identity. Advanced source
overrides must use a factory with the same observer rather than construct reads
against an unobserved transport.

HTML decoding is shared at the response boundary rather than moving observation
into individual repositories. A package-internal, lazy decoding context is
weakly associated with the exact `ForumResponse` object. Navigation extraction,
business parsers, login/access checks, and editor preparation reuse its one DOM
and tokenizer diagnostics. This is derived response data, not a URL/source-text
cache; equal text in separate responses never shares mutable DOM. Consumers
treat the source document as read-only and clone subtrees they change. Retaining
a response can retain its decoded document; releasing response references lets
the weak attachment be collected. No DOM or hint field is added to persistent
business models, cached documents, or snapshots.

Request ownership, sequence, cancellation and publication stay per send and are
never cached in the decoding context. A valid navigation observation does not
depend on successful business extraction; observer failure cannot fail a read.
Cached HTML can be decoded independently but never publishes fresh evidence.
The original response/result/body identities and standalone string-parser entry
points are retained. Internal decoding contexts are not a supported public API.

For explicit calibration, `loadMessageAttention(ForumMessageAttentionQuery(...))`
uses the optional `messageAttention` source contract. Standard assembly provides
a fresh, uncached `forumindex version=1&checknotice=1` read through the same
transport. The query requires `expectedUserId` and supports cancellation;
successful reads verify final status, exact same-site endpoint/query, API version,
and `member_uid`. Unsupported sources fail closed. Partial evidence retains
unknown fields and advertises only established capabilities. This read opens no
message/notice list and does not synchronize UCenter arrival flags.

Explicit probes bypass passive publication using the internal
`message.attention.probe` request context. The caller assigns one sequence before
the facade call and accepts its successful current network result once, after
rechecking ownership. Scheduling, freshness, cancellation, retries, and polling
policy remain Host responsibilities; the package starts no timers.

Private-message and notification queries optionally accept `expectedUserId`.
When supplied, standard adapters verify the issued endpoint/query, response
version, and `member_uid` before merging session data or returning success.
Omitting it preserves existing read behavior. Notification v3 and private-message
v1 remain unchanged.

Attention remains ephemeral and does not persist message state or sample WebView.
Hosts establish per-category consumption barriers only after accepted active
business reads succeed, using the maximum sequence issued at completion. A
success does not itself clear attention; only newer verified evidence calibrates
the affected category. Excluding a consuming response does not establish that
the source has cleared attention. Cached documents can be parsed, but a parse
result does not establish freshness.

## Installation

Use a local path inside this repository:

```yaml
dependencies:
  yamibo_forum_client:
    path: packages/yamibo_forum_client
```

External repositories can depend on the package subdirectory and should pin a
reviewed commit until formal tags are available:

```yaml
dependencies:
  yamibo_forum_client:
    git:
      url: https://github.com/QAQadws/y300.git
      ref: <verified-commit>
      path: packages/yamibo_forum_client
```

## Quick start

```dart
final client = YamiboForumClientBuilder.ephemeralDio()
    .buildStandardClient();

final result = await client.loadForumDirectory(
  const ForumDirectoryQuery(),
);
```

`ephemeralDio()` supplies the verified Yamibo origins and browser identities,
plus in-memory Cookie, session, document, snapshot, and sticker stores. It is
appropriate for evaluation, tests, and short-lived command-line tools. All
state disappears when the process exits.

## Production composition

```dart
final client = YamiboForumClientBuilder.standardDio(
  config: ForumClientConfig.yamibo(),
  cookies: persistentCookieStore,
  caches: ForumClientCachePorts(
    documents: persistentDocumentStore,
    snapshots: persistentSnapshotStore,
    stickers: persistentStickerStore,
  ),
  waf: platformWafDelegate,
  logger: applicationLogger,
).buildStandardClient();

final result = await client.loadForumDirectory(
  const ForumDirectoryQuery(),
);
switch (result) {
  case DataReadSuccess(:final data, :final capabilities, :final metadata):
    // Render only fields whose capability is supported. Metadata tells the
    // caller whether this came from network, snapshot, or stale fallback.
  case DataReadFailure(:final kind, :final code):
    // Map the stable failure kind/code into application-specific UI.
}
```

The identifiers named `persistent...`, `platformWafDelegate`, and
`applicationLogger` above are Host
implementations. The package supplies the Dio transport, request profiles,
session projection, standard formhash discovery, adapters, and source plan.
Package tests never contact the live forum.

`ForumClientConfig.yamibo()` deliberately assigns a mobile Chromium identity
to mobile HTML and Discuz API requests, and a desktop Chromium identity to
desktop HTML and protected resources. Hosts that override a user agent must
also use that exact identity inside their WAF recovery delegate.

## Standard source matrix

`YamiboForumClientBuilder.buildStandardClient()` installs the source choices
currently verified by Y300:

| Capability | Source |
| --- | --- |
| Forum home document, directory, forum display, thread detail | HTML-first |
| Tag directory, public profile, user blogs, user topics/replies | HTML |
| Favorites, current-user profile, notifications, private messages, stickers | Discuz API |
| Comic catalog, discovery, replies, ingestion detail | Discuz v4 API |
| Full post ratings | Discuz AJAX CDATA |
| Post location | Discuz HTML redirect plus identity proof |
| Author-filtered post pages | Discuz `viewthread version=1` |
| Search | HTML with package-owned `profile`/`forumindex` formhash discovery |
| Password login, session resolution, standard logout | Discuz v4 API |
| Forum and thread favorite target-state commands | Discuz v4 API plus favorite-directory read-back |
| Post rating/comment preparation and commands | Discuz HTML forms plus JSON/AJAX callback proof |
| Thread creation and reply preparation/commands | Mobile HTML creation preparation, desktop HTML post-reply preparation, Discuz v4 commands |
| Thread poll-vote command | Discuz `pollvote version=2` API |

The HTML home adapter keeps the explicit swiper slides first, then appends
standalone campaign image links in DOM order. Candidates are direct `#forum`
children before the forum directory, using the legacy `wp cl` wrapper or an
explicit `home-campaign-banner` class. Only direct image-only links qualify;
page chrome, elements with a `hidden` attribute, nested content, homepage self-links, navigation
and fragment-only targets are excluded. Recognition does not depend on image
upload directories, campaign names or probed dimensions. Existing HTTP(S)
resolution and external-target behavior remain unchanged. Entries are
deduplicated by their resolved image and target pair, preserving the original
first slide and Host aspect-ratio behavior.

`ForumReferenceResolver.resolveBlogDetailReference` locally identifies supported
same-site blog articles without requesting data or resolving the viewer. It
delegates to the existing blog read-reference parser and returns a
`UserBlogDetailReference`, preserving comment page, comment ID, last-page and
comment-focus intent. Incomplete identities, directory or author links,
commands, unsupported parameters and ambiguous anchors return null. An explicit
page above one cannot also select a comment ID or the last comment page; these
combinations are not representable by the native read query. Hosts keep their
existing browser fallback instead of discarding URL fields to infer an article
destination.

Authentication contracts are deliberately independent. A future source may
implement session resolution without implementing password login or logout.
Login is considered applied only after a subsequent profile response proves a
stable non-zero user ID. Logout uses only
`action=logout&formhash=...`; no `mlogout/hash` fallback is attempted.

Forum-display and user-topic/reply summaries expose ordered `badges` with a
source-neutral kind and original `sourceLabel`. Hosts localize recognized kinds
and preserve unknown source wording. Forum summaries retain `badgeLabel` and
`isLocked` for compatibility through `effectiveBadges`. Forum-display snapshots
use codec/parser version 2; older snapshots are reparsed from the cached HTML
document when available, rather than retaining an incomplete single marker.

Thread polls retain the original `summary` and expose optional
`participantCount` and `rulesText` metadata. The Discuz adapters extract the
recognized voters-count clause independently of option vote totals; multiple
choices must never be summed to infer participation. `rulesText` omits that
clause, while null preserves the original summary as a fallback for unknown
formats. These additive fields round-trip through detail snapshots; older
snapshots derive them from the same source summary without invalidation.

Command callers must distinguish five outcomes:

- `DataCommandApplied`: the postcondition was proved;
- `DataCommandRejected`: the server explicitly refused the command;
- `DataCommandNotSent`: validation/session preparation failed before sending;
- `DataCommandOutcomeUnknown`: a request was sent but its effect is unknown;
- `DataCommandUnsupported`: the selected source does not implement it.

No ordinary command request is retried automatically. A verified same-site
HTTP 405 may still be replayed once by the shared WAF boundary before response
bytes are exposed.

Favorite changes use target-state commands rather than exposing Discuz
mutation endpoints. Forum favorite creation uses stable `fid`; forum removal
resolves and verifies the remote `favid` from the favorite directory. Thread
favorite and removal both use stable `tid`. A mutation is `applied` only after
the corresponding directory proves the requested final state. If submission
succeeds but read-back fails or disagrees, the result is `outcomeUnknown` and
the caller must not automatically submit the mutation again.

Post ratings and comments use separate preparation and command contracts. The
prepared form carries an opaque token containing protocol state; applications
render only the source-neutral fields and return the token unchanged when
submitting. Rating forms preserve every server score dimension, while Y300's
current UI intentionally edits its primary dimension. A command is applied
only when a stable JSON message code or matching Discuz AJAX success callback
proves success. Server text and raw response payloads never enter receipts.

Journal comment preparations expose optional `smilies` and `replyTo` metadata.
The standard Discuz adapter derives the home comment catalog from the validated
form's `STATICURL`: thirty `UserBlogCommentSmiley` entries with exact
`[em:N:]` source codes and resource URIs, separate from forum stickers and the
journal HTML editor's image catalog. Missing or ambiguous resource roots leave
the catalog empty without blocking text or issuing another request. Custom
preparations keep empty/null defaults. For replies, `replyTo` preserves the
already-read server comment for an editor preview; the adapter submits its
validated `cid` and unchanged message, letting Discuz build the quote. Existing
edit source, quotes, formatting and smiley codes are never regenerated by the
package. Preparation metadata and form tokens are transient and must not be
persisted as draft or cache state.

Thread creation and replies follow the same preparation/command boundary.
Creation preparation GETs `forum.php?mod=post&action=newthread&fid={fid}&mobile=2`;
`ThreadCreationPreparationRequest.kind=poll` also adds `special=1&cedit=yes`.
The opaque token binds both forum and kind and retains validated formhash and
posttime. Preparation never supplements missing HTML metadata using
`forumdisplay`. Undeclared classification requirements and content limits are
null (unknown), not inferred from absent JSON fields. Poll option limits come
from the numeric `maxoptions` assignment emitted by the template; no JavaScript
is executed and no fixed twenty-option truncation is applied. Unsupported
captcha, structured-category and special forms fail with structured results.
Creation POST remains `newthread version=4` and supports tags, attachment IDs,
signature/notification/parsing switches, and permitted minimum read access.

`ThreadReadAccess` is shared by creation and editing: `canModify`, nullable
`currentValue` (null means unknown), and numeric threshold options with original
server group names. Empty permission is zero; duplicate groups sharing a value
merge into one choice. Only topic-level `readperm` is parsed; attachment
permissions are separate. Multiple selected thresholds with different values
are rejected. An editable edit selector without a selected value triggers an
identity-checked `viewthread version=4` read; failed confirmation blocks native
preparation. An obsolete current threshold may be retained even when absent
from current options. Missing/disabled controls are not made editable and do
not cause an injected `readperm=0`.

Edit submission uses ordered HTML multipart. Its nullable `minimumReadAccess`
means preserve when null and explicitly clear when zero. Permissions participate
in revision fingerprints and ambiguous-result readback alongside content and
attachments. Explicit changes (including clearing) are verified after a proven
success; adjusted or unavailable permission evidence stays attached to an
`applied` receipt, never changes it to a retryable failure. Poll first-post
editing and other complex forms remain unsupported for native editing.

Post replies preserve dynamic hidden fields in an opaque preparation token;
ordinary thread replies obtain formhash when submitted. Only positive, matching
`tid`/`pid` values and an exact success code produce an applied creation/reply
receipt. A non-zero creation read-access request is read back without weakening
already-proved creation success. Hosts should display adjusted/unverified access
evidence explicitly and must never resend an outcome-unknown command.

Thread poll voting is an independent command rather than a field on the HTML
thread adapter. Callers submit stable `fid`, `tid`, and ordered option IDs; the
adapter obtains current formhash internally and preserves duplicate
`pollanswers[]` fields. It accepts only an API v2 envelope with the exact
`thread_poll_succeed` code. Explicit Discuz business codes are rejected, while
unrecognized, malformed, or transport-indeterminate sent results are outcome
unknown and are never automatically resubmitted.

Image attachments use a separate preparation/upload boundary. Preparation
proves the forum identity, current image-extension limits, and remaining
quota, while keeping Discuz uid/upload-hash state opaque. Upload content is a
replay-safe stream factory: the Host may open it again only for the one WAF
replay permitted after a verified HTTP 405. Positive attachment identities are
applied; Discuz statuses `-1..-13` are stable structured rejections; empty,
zero, malformed, or transport-indeterminate responses are outcome unknown.
Unused-image deletion requires proof from the current authenticated directory
and performs one read-back when the direct count cannot prove deletion.

Hosts with an existing authenticated session stack may override the standard
formhash provider. A single source can be replaced without rebuilding or
switching the rest of the matrix:

```dart
final client = builder.buildStandardClient(
  sourceOverrides: ForumClientSourcePlan(
    threadDetail: newApiThreadRepository,
  ),
);
```

Non-null override slots replace the corresponding standard source; every null
slot retains the verified default. Advanced hosts can import the adapters
barrel to construct those replacements. This API is experimental and there is
deliberately no global HTML/API switch.

The standard client exposes the source-neutral author-post page used by Y300's
novel synchronization and permanently fixes that adapter to `version=1`.
Novel chapter construction, title parsing, synchronization, body projection,
and reader state remain application business logic and are not package models.

## Host responsibilities

A standalone production application needs to implement only these persistence
and platform boundaries:

- `ForumCookieStore`, persisted and protected according to the platform
  security model;
- `ForumDocumentStore`, `ForumSnapshotStore`, and
  `ForumStickerCatalogStore`, conveniently grouped by `ForumClientCachePorts`;
- `ForumWafRecoveryDelegate` when the forum enables its WAF challenge.

The package-owned session projection is reproducible and remains in memory.
The standard formhash provider checks that projection, then requests `profile`
and falls back to `forumindex`; password login deliberately requests
`forumindex` first, then `profile`. Formhash freshness has its own 30-minute
timestamp, so unrelated profile updates cannot extend an old token.
Authentication remains rooted in the Cookie store. Memory store
implementations are suitable for tests and short-lived tools only, not
production persistence.

The core recognizes HTTP 405 and the supported exact rate-limit header from a
managed forum origin as possible WAF challenges. Explicit access-denied headers
take precedence over the status. Recovery is single-flight, enforces cooldown,
and permits at most one replay after verification. Response bodies are never
inspected for WAF signatures. The core never mounts a WebView. Flutter
applications can implement `ForumWafRecoveryDelegate` in a Host integration
that owns the WebView and application lifecycle, then pass it to
`DioForumClientNetwork`.
The package intentionally does not depend on Flutter or a WebView plugin.

Y300 uses the same package through Host Adapters backed by its process-wide
`YamiboHttpGateway`, Cookie/session/formhash stores, WAF coordinator, and
document/snapshot cache. Reads, commands, and resources therefore share one
authenticated transport path.

The daily sign-in status request supplies optional `ForumWafReadVerification`
evidence to its Host. For this recovery, Y300 allows the background browser to
open the canonical read-only status URL and verifies a fresh native response for
the expected account using the daily sign-in parser. The generic home-page
probe cannot satisfy this request. The sign-in command does not opt into recovery.

## Protected image resources

The standard Dio runtime also implements `ForumResourceClient`. Image reads
share its Cookie store and WAF delegate, but expose a single-subscription byte
stream instead of buffering the full file:

```dart
final resolver = ForumResourceReferenceResolver(
  siteOrigin: config.siteOrigin,
);
final reference = resolver.resolve(
  '/data/attachment/forum/example.jpg',
  referer: config.siteOrigin.resolve('/forum.php?mod=viewthread&tid=1'),
);
if (reference != null) {
  final result = await client.resources.open(
    ForumResourceRequest(reference: reference),
  );
  switch (result) {
    case ForumResourceSuccess(:final content, :final contentType):
      // Consume the stream exactly once, or cancel the subscription. A host
      // may write it atomically into its own cache before decoding it.
    case ForumResourceError(:final failure):
      // Map the stable failure kind; never inspect transport payloads.
  }
}
```

Same-site resources receive the forum Cookie and invoke WAF recovery only for
HTTP 405. Connection/receive timeout, a pending request, and script-shaped HTTP
200 content are not WAF evidence. Verified recovery permits one replay before
any bytes are exposed. Third-party images never receive the Yamibo Cookie and
never invoke Yamibo WAF recovery; redirects are bounded and HTTPS downgrade is
rejected. Referer query data is retained for same-site images and stripped
before third-party requests.

The package validates image content and returns metadata such as ETag, expiry,
content length, and extension. It intentionally does not own a disk cache,
Flutter `ImageProvider`, decode sizing, preloading, retention policy, CBZ, or
reader retry workflows. Those remain host responsibilities. A custom host can
provide its own `ForumResourceClient` to `YamiboForumClientBuilder`; if neither
the explicit client nor the network implements that contract, resource reads
fail closed as `unsupported`.

## Current capability boundary

The package currently covers basic password authentication, authoritative
session/logout handling, forum/thread favorite target-state commands,
post-rating/comment, thread-creation/reply, thread poll voting, thread editing, and
image-attachment preparation and commands, the forum home document, forum/thread directories
and details, Tag, search, remote favorite directories, profiles/blogs,
notifications, private-message directories and conversations, private-message
sending, notification author/type filters, stickers, full rating details, post location,
author-filtered post pages, comic episode discovery, reply-page reads, and
protected image transport. Login UI and remaining write operations—including
complex post-edit WebView fallback—remain application-owned.

`userThreadDirectory` / `loadUserThreads` share one mobile HTML source for
self-account and other-user topic or reply directories. Positive `userId`
identifies the target directory owner; optional `viewerUserId` identifies the
expected authenticated viewer. Omission keeps strict self-account behavior.
Queries also select directory `type` and one-based `page`. Reading another
user's directory still requires login and follows the source server's privacy
and forum permissions. The adapter validates viewer identity separately from
target directory context through the shared transport. Reads are network-only
and are not stored in document/snapshot caches. Hosts must isolate retained
pages and pending reads by target, account, and session generation.

Reply pages group several post previews under one topic; the original topic
author may differ from the reply owner. Pagination follows validated server
links, independently of the number of visible topic groups. Requests and
pager links retain `view=me`; other-user response and tab links may omit it
because Discuz forces this context for another user's space. Self links must
keep it explicit. When combining pages, hosts merge topics by `threadId` and
replies by `postId`; each reply retains its own find-post destination. Missing
dates, counts, or author metadata remain unknown instead of being inferred
from the account.

`UserThreadSummary.title` remains plain text, with independently advertised
status markers in `badges`. `titleStyle` retains source title color (normalized
`#RRGGBB`), bold, italic, and underline metadata from the touch template's
highlight attribute. Unsupported declarations are ignored rather than passed
to hosts as HTML or CSS. Hosts apply these values to their native title text,
use theme defaults when no emphasis is advertised, and retain the latest
style when merging repeated topic groups across pages.

## Y300 parity and unmigrated APIs

This package is a forum client core, not a complete Discuz SDK. The following
forum protocol operations still live in Y300 and are not part of the package:

- special-thread, thread-sort, plugin-field, HTML-mode, and other complex
  post-edit forms that require WebView fallback;
- non-image file attachments, attachment descriptions/read permissions/prices,
  attachment replacement, and batch deletion;
- private-message deletion, group creation/member management, and notification
  deletion or a separate mark-read command. Reading messages or notifications
  can itself update read state on the source.

`privateMessages` accepts directory pages or a direct/group conversation target.
A conversation page of zero opens the latest page; older history counts down.
`sendPrivateMessage` accepts a single user ID, a username, or an existing group
with its reply anchor. `ignoreNotifications` filters future notifications by
type and author (or all authors), without deleting existing rows. These commands
use the shared formhash/transport boundary and return structured outcomes; an
unknown result must never be automatically resubmitted. Reads are not stored in
the document/snapshot cache. See the message contract Dartdoc for all fields.

`friendDirectory` / `loadFriends` read the current account's friends with a
one-based page and optional username prefix. The desktop friend selector uses
a fixed page size of 20; it is not a global user search. Its single-quoted data
literal is parsed with a bounded object/string/integer parser, never evaluated
as JavaScript. Pages include exact usernames, positive user IDs, validated
optional avatar references and the server's total count. The endpoint omits
the account UID, so `currentUserId` is nullable; Hosts must isolate loads by
their account generation. Friend data is not persisted in package caches.

`friendFeed` / `loadFriendFeed` expose the authenticated touch friend page's
friends, online members, recent visitors, and visited spaces as independent
member lists. Each query requires an account UID; the response must prove the
same authenticated header identity, active list, and page context. Anonymous
visitors retain an empty, non-actionable identity. Member rows retain the
source-proven profile link in `profileUrl`, resolved against the site origin
with its query preserved; Hosts pass that link to their shared URL router.
Avatars, recent notes, presence, and pagination are returned only when the
source proves them; the stock touch template does not supply visit times. These private lists use no
document/snapshot cache and do not replace the private-message friend selector.

`removeFriend` obtains a fresh desktop confirmation form, validates its actor,
target and formhash, and submits once. Only the exact friend-removal success
callback and requested target produce `applied`. Hosts refresh relationships
only after `applied`; an ambiguous result is `outcomeUnknown` and must never
be automatically resubmitted. Profile navigation and private-message compose
remain Host concerns. Requests, acceptance, search, and group management are
outside this friend-page contract.

`preparePrivateMessageBatch` exposes a validated desktop compose capability
and opaque preparation token without raw form fields. `sendPrivateMessageBatch`
always obtains a fresh form itself and accepts no reused caller token. It
trims and exact-case deduplicates 1–20 usernames, rejects comma/control-character
names, then submits the message once with repeated `users[]` fields and
`type=0`. This creates separate direct conversations, never a group. Both new
operations use the desktop request profile and no `mobile` parameter, including
in their Referer. The existing single-recipient/group-reply API is unchanged.

The batch receipt deliberately reports **aggregate evidence**. A validated
positive JSON result proves at least one UCenter write, while
`serverReportedAcceptedCount` is Discuz's count before UCenter applies its own
recipient blacklist. `excludedUsernames` lists only exclusions explicitly
reported by Discuz. Even an empty exclusion list cannot prove delivery to every
recipient. Only `confirmsSingleRecipient` proves the sole requested recipient's
write. No per-recipient success or message ID is fabricated. Hosts should clear
input or invalidate message reads only on `applied`, and must not mark every
recipient delivered or automatically resend excluded/unconfirmed recipients.

An invalid preparation or pre-dispatch cancellation returns `notSent` with no
POST. Exact known server rejections return `rejected`. A timeout, cancellation
after dispatch, unexpected redirect, malformed response, inconsistent count,
or unfamiliar response returns `outcomeUnknown`; it must never trigger automatic
resubmission. Raw server payloads and session fields do not enter failure
diagnostics. The adapter does not perform N-way conversation readback, which
would alter read state without reliably correlating identical message bodies.

The following responsibilities are intentionally application-owned even when
their network references are produced by the package:

- WebView login/browsing/fallback, platform Cookie synchronization, and
  lifecycle management;
- the Flutter WebView implementation of `ForumWafRecoveryDelegate`;
- image disk caching, decoding, preloading, presentation, and reader recovery;
- SQLite data, shelves, favorite ingestion, comic/novel synchronization, and
  reading progress;
- download queues, CBZ files, notifications, and page generation ownership;
- Quill, BBCode, localization, routing, and all user interface state.

See [MIGRATION.md](MIGRATION.md) before changing integration style and
[CHANGELOG.md](CHANGELOG.md) before upgrading.

A future optional `yamibo_forum_client_flutter` package may provide reusable
WebView WAF and lifecycle integration. It will depend on this package rather
than moving Flutter into the protocol core.
