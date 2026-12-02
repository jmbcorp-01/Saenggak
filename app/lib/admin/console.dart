import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/backend.dart';
import '../l10n/l10n.dart';
import '../models/admin.dart';
import '../screens/admin_growth.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'connect_return.dart';
import 'outreach.dart';
import 'pages.dart';
import 'user_detail.dart';
import 'videos.dart';

/// The pages of the console, in sidebar order.
enum AdminPage {
  home,
  review,
  reports,
  posts,
  users,
  goals,
  targets,
  dashboard,
  promo,
  videos,
  questions,
  links,
  audit,
}

/// What every page of the console can reach: the server, the counts on the
/// sidebar, and the panel for one person.
class AdminScope extends InheritedWidget {
  const AdminScope({super.key, required this.console, required super.child});

  final AdminConsoleState console;

  static AdminConsoleState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdminScope>()!.console;

  @override
  bool updateShouldNotify(AdminScope old) => false;
}

/// The admin console at /admin: a sidebar of pages on the left, the page on
/// the right. Made for a PC browser; on a narrow window the sidebar folds
/// into a menu.
class AdminConsole extends StatefulWidget {
  const AdminConsole({
    super.key,
    required this.backend,
    required this.adminHandle,
    required this.onSignOut,
    this.connect,
  });

  final Backend backend;
  final String adminHandle;
  final VoidCallback onSignOut;

  /// Back from signing in as a video account: opens on 홍보 영상 to finish it.
  final ConnectReturn? connect;

  @override
  State<AdminConsole> createState() => AdminConsoleState();
}

class AdminConsoleState extends State<AdminConsole> {
  late AdminPage page = widget.connect == null ? AdminPage.home : AdminPage.videos;
  late ConnectReturn? _connect = widget.connect;

  /// The video account sign-in to finish, once; the videos page takes it.
  ConnectReturn? takeConnectReturn() {
    final c = _connect;
    _connect = null;
    return c;
  }

  AdminStats? stats;
  Timer? _tick;

  Backend get backend => widget.backend;

  @override
  void initState() {
    super.initState();
    refreshCounts();
    // The waiting counts stay current while the console is left open.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => refreshCounts());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> refreshCounts() async {
    try {
      final s = await backend.adminStats();
      if (mounted) setState(() => stats = s);
    } catch (_) {
      // The sidebar keeps its last counts.
    }
  }

  void go(AdminPage p) => setState(() => page = p);

  /// Everything about one person, in a panel over the page.
  Future<void> openUser(String userId) async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: t('닫기'),
      barrierColor: SgColors.scrim,
      transitionDuration: SgMotion.medium,
      pageBuilder: (context, _, _) => Align(
        alignment: Alignment.centerRight,
        child: AdminScope(
          console: this,
          child: Material(
            color: SgColors.surface,
            elevation: 8,
            child: SizedBox(
              width: (MediaQuery.sizeOf(context).width * 0.9).clamp(320, 760),
              height: double.infinity,
              child: UserDetailPanel(userId: userId),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, a, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: a, curve: SgMotion.ease)),
        child: child,
      ),
    );
    refreshCounts();
  }

  static const _groups = <(String, List<AdminPage>)>[
    ('', [AdminPage.home]),
    ('콘텐츠', [AdminPage.review, AdminPage.reports, AdminPage.posts]),
    ('회원', [AdminPage.users]),
    (
      '성장',
      [
        AdminPage.goals,
        AdminPage.targets,
        AdminPage.dashboard,
        AdminPage.promo,
        AdminPage.videos,
        AdminPage.questions,
        AdminPage.links,
      ],
    ),
    ('기록', [AdminPage.audit]),
  ];

  static (String, IconData) _label(AdminPage p) => switch (p) {
    AdminPage.home => (t('운영 현황'), Icons.space_dashboard_outlined),
    AdminPage.review => (t('검토 대기'), Icons.fact_check_outlined),
    AdminPage.reports => (t('신고 목록'), Icons.flag_outlined),
    AdminPage.posts => (t('전체 글'), Icons.article_outlined),
    AdminPage.users => (t('회원'), Icons.people_outline),
    AdminPage.goals => (t('성장 목표'), Icons.flag_outlined),
    AdminPage.targets => (t('홍보 대상'), Icons.travel_explore),
    AdminPage.dashboard => (t('대시보드'), Icons.insights_outlined),
    AdminPage.promo => (t('홍보'), Icons.campaign_outlined),
    AdminPage.videos => (t('홍보 영상'), Icons.movie_outlined),
    AdminPage.questions => (t('오늘의 질문'), Icons.help_outline),
    AdminPage.links => (t('유입 링크'), Icons.link),
    AdminPage.audit => (t('운영 기록'), Icons.history),
  };

  int? _badge(AdminPage p) => switch (p) {
    AdminPage.review => stats?.pendingReview,
    AdminPage.reports => stats?.openReports,
    _ => null,
  };

  Widget _body() => switch (page) {
    AdminPage.home => const HomePage(),
    AdminPage.review => const ReviewPage(),
    AdminPage.reports => const ReportsPage(),
    AdminPage.posts => const PostsPage(),
    AdminPage.users => const UsersPage(),
    AdminPage.goals => const GoalsPage(),
    AdminPage.targets => const TargetsPage(),
    AdminPage.dashboard => _Wrapped(t('대시보드'), AdminDashboardTab(backend: backend)),
    AdminPage.promo => _Wrapped(t('홍보'), AdminPromoTab(backend: backend, onAccounts: showVideoAccounts)),
    AdminPage.videos => const VideosPage(),
    AdminPage.questions => _Wrapped(t('오늘의 질문'), AdminQuestionsTab(backend: backend)),
    AdminPage.links => _Wrapped(t('유입 링크'), AdminLinksTab(backend: backend)),
    AdminPage.audit => _Wrapped(t('운영 기록'), AdminAuditTab(backend: backend)),
  };

  Widget _sidebar({bool inDrawer = false}) => Material(
    color: SgColors.band,
    child: SizedBox(
      width: 232,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
              child: Text(
                t('생각 관리자'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: SgColors.ink),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final (group, pages) in _groups) ...[
                    if (group.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                        child: Text(t(group), style: SgText.meta),
                      ),
                    for (final p in pages) _navItem(p, inDrawer: inDrawer),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: SgColors.line),
            ListTile(
              dense: true,
              title: Text('@${widget.adminHandle}', style: SgText.small),
              trailing: TextButton(onPressed: widget.onSignOut, child: Text(t('로그아웃'))),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _navItem(AdminPage p, {required bool inDrawer}) {
    final (label, icon) = _label(p);
    final badge = _badge(p);
    final selected = p == page;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: ListTile(
        key: Key('nav-${p.name}'),
        dense: true,
        selected: selected,
        selectedTileColor: SgColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SgRadius.sm)),
        leading: Icon(icon, size: 20, color: selected ? SgColors.ink : SgColors.muted),
        title: Text(
          label,
          style: TextStyle(color: SgColors.ink, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
        ),
        trailing: badge == null || badge == 0
            ? null
            : Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                decoration: BoxDecoration(color: SgColors.accent, borderRadius: BorderRadius.circular(SgRadius.pill)),
                child: Text(
                  '$badge',
                  style: const TextStyle(color: SgColors.onAccent, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
        onTap: () {
          go(p);
          if (inDrawer) Navigator.of(context).pop();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final body = AdminScope(
      console: this,
      child: KeyedSubtree(key: ValueKey(page), child: _body()),
    );
    if (wide) {
      return Scaffold(
        backgroundColor: SgColors.surface,
        body: Row(
          children: [
            _sidebar(),
            VerticalDivider(width: 1, color: SgColors.line),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: SgColors.surface,
      appBar: AppBar(title: Text(_label(page).$1)),
      drawer: Drawer(child: _sidebar(inDrawer: true)),
      body: body,
    );
  }
}

/// A page from the earlier admin tabs, under a console title.
class _Wrapped extends StatelessWidget {
  const _Wrapped(this.title, this.child);

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageHeader(title: title),
      Expanded(
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: SgBreakpoints.wide),
            child: child,
          ),
        ),
      ),
    ],
  );
}
