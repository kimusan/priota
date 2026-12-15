// The frame every group page shares (upstream GroupLayoutClient, GroupFrame,
// GroupHeader): loads the group from the slug, shows "not found" / "could not
// load", marks it visited, and gives each tab page the header (cover, name,
// buttons, faces, tabs) to put at the top of its scroll view.

import 'dart:ui' show PointerDeviceKind;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:priota/app/nav.dart';
import 'package:priota/core/api/api_client.dart';
import 'package:priota/core/api/models.dart';
import 'package:priota/core/api/upload.dart';
import 'package:priota/core/auth/auth_controller.dart';
import 'package:priota/core/config.dart';
import 'package:priota/core/util/desktop.dart';
import 'package:priota/features/groups/group_actions.dart';
import 'package:priota/features/groups/groups_api.dart';
import 'package:priota/features/groups/models.dart';
import 'package:priota/features/groups/widgets.dart';
import 'package:priota/l10n/app/groups.dart';
import 'package:priota/l10n/theta/c_post.dart';
import 'package:priota/l10n/theta/c_group.dart';
import 'package:priota/l10n/theta/c_group_header.dart';
import 'package:priota/l10n/theta/c_favourite.dart';
import 'package:priota/l10n/theta/common.dart';
import 'package:priota/l10n/theta/group_follow.dart';
import 'package:priota/l10n/theta/group_report.dart';
import 'package:priota/l10n/theta/groups.dart';
import 'package:priota/l10n/theta/groups_admin2.dart';
import 'package:priota/l10n/theta/suspension.dart';
import 'package:priota/l10n/theta/verification.dart';
import 'package:priota/ui/dialogs.dart';
import 'package:priota/ui/net_image.dart';
import 'package:priota/ui/rich_content.dart' show openLink;
import 'package:priota/ui/states.dart';
import 'package:priota/theme/skin_widgets.dart';
import 'package:priota/ui/skin_parts.dart';

/// The group's pages, in upstream's order. [path] is the segment after
/// `/grupper/{slug}`, and the key `hiddenTabs` uses.
enum GroupTab {
  discussion(''),
  about('om'),
  events('begivenheder'),
  members('medlemmer'),
  gallery('medier'),
  documents('dokumenter'),
  subgroups('undergrupper'),
  emojis('emojis');

  const GroupTab(this.path);

  final String path;

  String label(BuildContext context) {
    final m = CGroupHeaderMessages.of(context);
    return switch (this) {
      GroupTab.discussion => m.tabDiscussion,
      GroupTab.about => m.tabAbout,
      GroupTab.events => m.tabEvents,
      GroupTab.members => m.tabMembers,
      GroupTab.gallery => m.tabGallery,
      GroupTab.documents => m.tabDocuments,
      GroupTab.subgroups => m.tabSubgroups,
      GroupTab.emojis => m.tabEmojis,
    };
  }

  String location(String slug) =>
      path.isEmpty ? '/grupper/$slug' : '/grupper/$slug/$path';
}

/// Whether the viewer may add custom emojis (upstream `emojiPermissions`).
bool canAddEmojis(Group g) =>
    g.customEmojisEnabled &&
    (g.canAdminister ||
        (g.customEmojisWhoCanAdd == 'members' &&
            g.membershipStatus == 'active'));

/// The tabs the group shows (upstream `groupTabs`): without `readContent`
/// only Om; `hiddenTabs` removes any but Opslag.
List<GroupTab> groupTabs(Group g) {
  if (!g.canReadContent) return const [GroupTab.about];
  final tabs = <GroupTab>[
    GroupTab.discussion,
    GroupTab.about,
    GroupTab.events,
    GroupTab.members,
    GroupTab.gallery,
    if (g.documentCount > 0 || g.canModerate || g.can['createPost'] == true)
      GroupTab.documents,
    if (g.subGroupCount > 0 || g.can['createSubGroup'] == true)
      GroupTab.subgroups,
    if (g.customEmojisEnabled &&
        ((g.canModerate ||
                (g.customEmojisWhoCanAdd == 'members' &&
                    g.membershipStatus == 'active')) ||
            g.customEmojiCount > 0))
      GroupTab.emojis,
  ];
  final hidden = g.hiddenTabs;
  return [
    for (final t in tabs)
      if (t == GroupTab.discussion || !hidden.contains(t.path)) t,
  ];
}

typedef GroupBodyBuilder = Widget Function(
  BuildContext context,
  Group group,
  Widget header,
);

/// Loads the group and builds a tab page around it. The body puts `header`
/// first in its own scroll view, so the header scrolls away with the content
/// as on the web.
class GroupFrame extends StatefulWidget {
  const GroupFrame({
    super.key,
    required this.slug,
    required this.tab,
    required this.builder,
    this.initial,
    this.showHeader = true,
  });

  final String slug;
  final GroupTab tab;
  final GroupBodyBuilder builder;
  final Group? initial;
  final bool showHeader;

  @override
  State<GroupFrame> createState() => GroupFrameState();
}

class GroupFrameState extends State<GroupFrame> {
  late Group? _group = widget.initial;
  Object? _error;
  int _generation = 0;
  bool _visitMarked = false;
  int? _chatId;

  Group? get group => _group;

  ApiClient get _api => AppScope.api(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => reload());
  }

  /// Re-reads the group (after a join, a leave, a setting).
  Future<void> reload() async {
    try {
      final g = await _api.fetchGroup(widget.slug);
      if (!mounted) return;
      setState(() {
        _group = g;
        _error = null;
      });
      _markVisited(g);
      _loadChat(g);
    } on ApiException catch (e) {
      // A failed background refetch keeps the group on screen.
      if (mounted && _group == null) setState(() => _error = e);
    }
  }

  /// The pull-down / refresh button: the group and the page's content.
  Future<void> refreshAll() async {
    setState(() => _generation++);
    await reload();
  }

  void _markVisited(Group g) {
    if (_visitMarked || g.unreadCount <= 0) return;
    _visitMarked = true;
    if (g.isDirectMember) {
      _api.markGroupVisited(g.slug).ignore();
    }
    if (g.isFollowing) {
      _api.markFollowVisited(g.slug).ignore();
    }
  }

  Future<void> _loadChat(Group g) async {
    if (g.membershipStatus != 'active' || _chatId != null) return;
    try {
      final id = await _api.fetchGroupChatId(g.slug);
      if (mounted && id != null) setState(() => _chatId = id);
    } on ApiException {
      // No chat, or not allowed: no tab.
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _group;
    final m = GroupsMessages.of(context);
    Widget body;
    if (g == null && _error != null) {
      final e = _error;
      body = e is ApiException && e.code == 'notFound'
          ? EmptyView(
              icon: Icons.search_off,
              text: '${m.groupNotFound}\n${m.linkOutdated}',
            )
          : EmptyView(
              icon: Icons.cloud_off,
              text: '${m.groupLoadFailed}\n${m.checkConnection}',
              action: TextButton(
                onPressed: () {
                  setState(() => _error = null);
                  reload();
                },
                child: Text(m.tryAgain),
              ),
            );
    } else if (g == null) {
      body = const LoadingView();
    } else {
      final header = widget.showHeader
          ? GroupHeader(
              group: g,
              tab: widget.tab,
              chatId: _chatId,
              onChanged: reload,
            )
          : const SizedBox.shrink();
      body = KeyedSubtree(
        key: ValueKey(_generation),
        child: widget.builder(context, g, header),
      );
    }
    return Scaffold(
      appBar: AppBar(
        leading: routeBackButton(context, '/grupper'),
        title: Text(
          g?.name ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [DesktopRefreshButton(onPressed: refreshAll)],
      ),
      body: body,
    );
  }
}

/// Cover, name, parent, meta line, buttons, faces and tabs.
class GroupHeader extends StatefulWidget {
  const GroupHeader({
    super.key,
    required this.group,
    required this.tab,
    required this.onChanged,
    this.chatId,
  });

  final Group group;
  final GroupTab tab;
  final Future<void> Function() onChanged;
  final int? chatId;

  @override
  State<GroupHeader> createState() => _GroupHeaderState();
}

class _GroupHeaderState extends State<GroupHeader> {
  bool _busy = false;
  bool _uploadingCover = false;
  List<UserSummary>? _faces;

  Group get g => widget.group;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadFaces());
  }

  Future<void> _loadFaces() async {
    if (!g.canReadContent) return;
    final api = AppScope.api(context);
    try {
      Paged<MemberRow> page;
      try {
        page = await api.fetchMembers(
          g.slug,
          status: 'active',
          limit: 8,
          sort: 'avatarFirst',
        );
      } on ApiException catch (e) {
        if (e.status != 400) rethrow;
        page = await api.fetchMembers(g.slug, status: 'active', limit: 8);
      }
      if (!mounted) return;
      setState(() => _faces = [for (final r in page.items) r.user]);
    } on ApiException {
      // The faces are decoration; the count is in the meta line.
    }
  }

  Future<void> _run(Future<bool> Function() action) async {
    setState(() => _busy = true);
    try {
      if (await action()) await widget.onChanged();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeCover() async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null || !mounted) return;
    final api = AppScope.api(context);
    setState(() => _uploadingCover = true);
    try {
      final upload = await api.uploadBytes(
        await file.readAsBytes(),
        filename: file.name,
        scope: RawUploadScope({'type': 'cover', 'id': g.id}),
      );
      await api.patch(
        '/groups/${Uri.encodeComponent(g.slug)}',
        body: {'coverImageUploadId': upload.id},
      );
      await widget.onChanged();
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = CGroupHeaderMessages.of(context);
    final cg = CGroupMessages.of(context);
    final follow = GroupFollowMessages.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final suspended = g.suspendedUntil;
    final nearest = g.ancestors.isEmpty ? null : g.ancestors.last;
    final path = ancestorPath(g);

    Widget cover = GroupCover(group: g);
    if (g.canAdminister) {
      cover = Tooltip(
        message: m.changeCover,
        child: InkWell(
          onTap: _uploadingCover ? null : _changeCover,
          child: Stack(
            children: [
              cover,
              Positioned(
                right: 8,
                bottom: 8,
                child: Chip(
                  avatar: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: Text(
                    _uploadingCover ? m.uploadingDots : m.changeCover,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final studio = !context.skin.isClassic;
    final admin = g.canModerate
        ? Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Semantics(
                label: g.pendingTotal > 0 ? m.waiting(g.pendingTotal) : null,
                child: TextButton.icon(
                  icon: Badge(
                    isLabelVisible: g.pendingTotal > 0,
                    label: Text(
                      g.pendingTotal > 99 ? '99+' : '${g.pendingTotal}',
                    ),
                    child: const Icon(Icons.admin_panel_settings_outlined),
                  ),
                  label: Text(m.administration),
                  onPressed: () => context.push('/grupper/${g.slug}/admin'),
                ),
              ),
            ),
          )
        : null;
    final info = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            g.name,
            style: studio
                ? skinSectionStyle(
                    context,
                    size: 28,
                  ).copyWith(letterSpacing: -1)
                : theme.textTheme.headlineSmall,
          ),
          if (nearest != null)
            InkWell(
              onTap: () => context.push('/grupper/${nearest.slug}'),
              child: Text(
                cg.subGroupOf(path),
                style: muted?.copyWith(decoration: TextDecoration.underline),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            [
              privacyLabel(context, g.privacyLevel),
              memberCountLabel(context, g.memberCount),
              if (g.isFollowing) follow.youFollow,
            ].join(' · '),
            style: muted,
          ),
          if (suspended != null) ...[
            const SizedBox(height: 8),
            _Banner(
              text:
                  '${SuspensionMessages.of(context).suspendedUntil(shortDateTime(context, suspended))} '
                  '${SuspensionMessages.of(context).canStillRead}',
            ),
          ],
          const SizedBox(height: 12),
          _buttons(context),
          if (_needsVerification) ...[
            const SizedBox(height: 8),
            _verificationBanner(context),
          ],
          if (g.canReadContent && (_faces?.isNotEmpty ?? false)) ...[
            const SizedBox(height: 12),
            _facepile(context),
          ],
        ],
      ),
    );
    final tabs = _GroupSectionStrip(
      key: ValueKey(g.slug),
      group: g,
      selected: widget.tab,
      chatId: widget.chatId,
    );
    if (studio) {
      // The studio skins: cover and details on one panel, the tabs under
      // it, no divider.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?admin,
          Padding(
            padding: skinListInset(context).copyWith(top: 8, bottom: 12),
            child: SkinPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [cover, info, const SizedBox(height: 16)],
              ),
            ),
          ),
          tabs,
          const SizedBox(height: 8),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?admin,
        cover,
        info,
        const SizedBox(height: 8),
        tabs,
        const Divider(height: 1),
      ],
    );
  }

  bool get _needsVerification {
    final req = g.joinRequirement;
    return !g.isDirectMember &&
        !g.isPending &&
        !g.isInvited &&
        req != null &&
        !req.satisfied;
  }

  Widget _buttons(BuildContext context) {
    final m = CGroupHeaderMessages.of(context);
    final app = GroupsAppMessages.of(context);
    final fav = CFavouriteMessages.of(context);
    final children = <Widget>[];
    if (g.isDirectMember) {
      if (g.can['invite'] == true) {
        children.add(
          OutlinedButton.icon(
            icon: const Icon(Icons.person_add_alt),
            label: Text(GroupsAdmin2Messages.of(context).inviteButton),
            onPressed: () => showInviteDialog(context, g),
          ),
        );
      }
      children.add(
        IconButton(
          tooltip: app.notifications,
          icon: const Icon(Icons.notifications_outlined),
          onPressed: () => showGroupNotificationsSheet(context, g),
        ),
      );
      children.add(
        IconButton(
          tooltip: g.isFavourite ? fav.remove : fav.add,
          icon: Icon(g.isFavourite ? Icons.star : Icons.star_border),
          onPressed: _busy
              ? null
              : () => _run(() => toggleFavourite(context, g)),
        ),
      );
    } else if (!_needsVerification) {
      if (g.isPending) {
        children.add(
          OutlinedButton(
            onPressed: g.canWithdraw && !_busy
                ? () => _run(() => withdrawFlow(context, g))
                : null,
            child: Text(m.requestSent),
          ),
        );
      } else if (g.canJoin) {
        final joinsDirectly = g.isInvited || g.isInheritedMember;
        final asks = g.isPrivate && !joinsDirectly;
        if (g.isInvited) {
          children.add(Chip(label: Text(m.invited)));
        }
        children.add(
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(() => joinGroupFlow(context, g)),
            child: Text(
              _busy
                  ? (asks ? m.sendingRequest : m.joining)
                  : (asks ? m.requestToJoin : m.join),
            ),
          ),
        );
      }
    }
    children.add(_moreMenu(context));
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }

  Widget _moreMenu(BuildContext context) {
    final m = CGroupHeaderMessages.of(context);
    final follow = GroupFollowMessages.of(context);
    final report = GroupReportMessages.of(context);
    return PopupMenuButton<String>(
      tooltip: report.moreFor(g.name),
      icon: const Icon(Icons.more_horiz),
      onSelected: (v) {
        switch (v) {
          case 'follow':
            _run(() => toggleFollow(context, g));
          case 'share':
            shareGroupLink(context, g);
          case 'message':
            context.push(
              '/beskeder/send?del=${Uri.encodeQueryComponent('/grupper/${g.slug}')}',
            );
          case 'leave':
            _run(() => leaveGroupFlow(context, g));
          case 'report':
            showReportGroupDialog(context, g);
        }
      },
      itemBuilder: (_) => [
        if (g.isFollowable || g.isFollowing)
          PopupMenuItem(
            value: 'follow',
            enabled: !_busy,
            child: Text(g.isFollowing ? follow.unfollow : follow.follow),
          ),
        PopupMenuItem(value: 'share', child: Text(report.shareGroup)),
        PopupMenuItem(
          value: 'message',
          child: Text(CPostMessages.of(context).sendAsMessage),
        ),
        if (g.isDirectMember && g.canLeave)
          PopupMenuItem(value: 'leave', child: Text(m.leaveGroup)),
        PopupMenuItem(value: 'report', child: Text(report.reportGroup)),
      ],
    );
  }

  Widget _verificationBanner(BuildContext context) {
    final req = g.joinRequirement!;
    final v = VerificationMessages.of(context);
    final start =
        '$kThetaUrl/api/v1/me/verifications/${Uri.encodeComponent(req.slug)}'
        '/start?returnTo=${Uri.encodeComponent('/grupper/${g.slug}')}';
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              v.requiresTitle(req.shortName),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(v.requiresBody(req.name)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: () => openLink(start),
                  child: Text(req.verifyLabel),
                ),
                OutlinedButton(
                  onPressed: () => openLink('$start&signup=1'),
                  child: Text(req.signupLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _facepile(BuildContext context) {
    final m = CGroupHeaderMessages.of(context);
    final faces = _faces!;
    final more = g.memberCount - faces.length;
    return InkWell(
      onTap: () => context.replace(GroupTab.members.location(g.slug)),
      child: Row(
        children: [
          for (final u in faces)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Tooltip(
                message: u.displayName,
                child: UserAvatar(
                  avatar: u.avatar,
                  name: u.name ?? '',
                  size: 28,
                ),
              ),
            ),
          if (more > 0) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                m.seeAllMembers(formatCount(context, more)),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GroupSectionStrip extends StatefulWidget {
  const _GroupSectionStrip({
    super.key,
    required this.group,
    required this.selected,
    required this.chatId,
  });

  final Group group;
  final GroupTab selected;
  final int? chatId;

  @override
  State<_GroupSectionStrip> createState() => _GroupSectionStripState();
}

class _GroupSectionStripState extends State<_GroupSectionStrip> {
  static const _edgeTolerance = 0.5;

  final _scroll = ScrollController(keepScrollOffset: false);
  final _selectedKey = GlobalKey();
  bool _hasOverflow = false;

  @override
  void didUpdateWidget(_GroupSectionStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) _revealSelection();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _revealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final selected = _selectedKey.currentContext?.findRenderObject();
      if (mounted && _scroll.hasClients && selected != null) {
        _scroll.position.ensureVisible(selected, alignment: 0.5);
      }
    });
  }

  void _updateOverflow(ScrollMetrics metrics, double stripWidth) {
    // Measure against the full strip so the buttons disappear once the chips
    // can fit without them.
    final contentWidth = metrics.viewportDimension + metrics.maxScrollExtent;
    final hasOverflow = contentWidth > stripWidth + _edgeTolerance;
    final startedOverflowing = hasOverflow && !_hasOverflow;
    if (_hasOverflow || hasOverflow) {
      setState(() => _hasOverflow = hasOverflow);
    }
    if (startedOverflowing) _revealSelection();
  }

  void _scrollSections(bool forward) {
    final position = _scroll.position;
    final step = position.viewportDimension * 0.8;
    final target = (position.pixels + (forward ? step : -step)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _scrollButton({required bool forward, required String tooltip}) {
    final style = IconButton.styleFrom(
      shape: Theme.of(context).chipTheme.shape,
    );
    return ListenableBuilder(
      listenable: _scroll,
      builder: (context, child) {
        final position = _scroll.hasClients ? _scroll.position : null;
        final remaining = forward
            ? position?.extentAfter
            : position?.extentBefore;
        return IconButton.filledTonal(
          tooltip: tooltip,
          style: style,
          onPressed: (remaining ?? 0) > _edgeTolerance
              ? () => _scrollSections(forward)
              : null,
          icon: child!,
        );
      },
      child: Icon(forward ? Icons.navigate_next : Icons.navigate_before),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = CGroupHeaderMessages.of(context);
    final app = GroupsAppMessages.of(context);
    final group = widget.group;
    final behavior = ScrollConfiguration.of(context);
    final sections = ScrollConfiguration(
      behavior: behavior.copyWith(
        scrollbars: false,
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
      ),
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final tab in groupTabs(group))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  key: tab == widget.selected ? _selectedKey : null,
                  label: Text(tab.label(context)),
                  selected: tab == widget.selected,
                  // Keep the selected chip lit in studio skins.
                  onSelected: tab == widget.selected
                      ? (context.skin.isClassic ? null : (_) {})
                      : (_) => context.replace(
                          tab.location(group.slug),
                          extra: group,
                        ),
                ),
              ),
            if (widget.chatId != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ActionChip(
                  avatar: const Icon(Icons.forum_outlined, size: 18),
                  label: Text(m.tabGroupChat),
                  onPressed: () => context.push('/beskeder/${widget.chatId}'),
                ),
              ),
          ],
        ),
      ),
    );
    return Semantics(
      label: m.groupPages,
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              if (_hasOverflow)
                _scrollButton(forward: false, tooltip: app.previousSections),
              Expanded(
                key: const ValueKey('group-sections'),
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (notification) {
                    if (notification.depth == 0) {
                      _updateOverflow(
                        notification.metrics,
                        constraints.maxWidth,
                      );
                    }
                    return false;
                  },
                  child: sections,
                ),
              ),
              if (_hasOverflow)
                _scrollButton(forward: true, tooltip: app.nextSections),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(color: scheme.onErrorContainer)),
    );
  }
}

/// A body for a tab page that is a plain list: the header, then [children],
/// centred at a readable width, with pull-to-refresh reloading the frame.
class GroupTabListView extends StatelessWidget {
  const GroupTabListView({
    super.key,
    required this.header,
    required this.children,
  });

  final Widget header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => RefreshIndicator(
        onRefresh: () async =>
            context.findAncestorStateOfType<GroupFrameState>()?.refreshAll(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: readablePadding(c.maxWidth, vertical: 0),
          children: [
            header,
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The common states, for a tab body that loads something.
Widget groupCommonLoading() => const LoadingView();

/// `common.showMore` / `groups.loadingMore` as a button under a list.
class ShowMoreButton extends StatelessWidget {
  const ShowMoreButton({
    super.key,
    required this.loading,
    required this.onPressed,
    this.label,
  });

  final bool loading;
  final VoidCallback onPressed;
  final String? label;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: OutlinedButton(
        onPressed: loading ? null : onPressed,
        child: Text(
          loading
              ? GroupsMessages.of(context).loadingMore
              : (label ?? CommonMessages.of(context).showMore),
        ),
      ),
    ),
  );
}
