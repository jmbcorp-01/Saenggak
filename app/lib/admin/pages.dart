import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../models/admin.dart';
import '../models/growth.dart';
import '../models/social.dart' show reportReasons;
import '../theme/tokens.dart';
import 'app_version.dart';
import 'common.dart';
import 'console.dart';

/// Runs [step] on each of [ids] and says how many went through.
Future<void> runOnEach(
  BuildContext context,
  Iterable<String> ids,
  Future<void> Function(String id) step,
  String done,
) async {
  var ok = 0, failed = 0;
  for (final id in ids) {
    try {
      await step(id);
      ok++;
    } catch (_) {
      failed++;
    }
  }
  if (!context.mounted) return;
  toast(context, failed == 0 ? t('{0}건 {1}', [ok, done]) : t('{0}건 {1}, {2}건 실패', [ok, done, failed]));
}

/// A person's name that opens their panel.
class PersonLink extends StatelessWidget {
  const PersonLink({super.key, required this.userId, required this.name, required this.handle});

  final String userId;
  final String name;
  final String handle;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: userId.isEmpty ? null : () => AdminScope.of(context).openUser(userId),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: name,
            style: TextStyle(fontWeight: FontWeight.w600, color: SgColors.ink),
          ),
          TextSpan(
            text: ' @$handle',
            style: TextStyle(color: SgColors.muted),
          ),
        ],
      ),
      style: const TextStyle(fontSize: 14),
    ),
  );
}

/// The body of a page: scrolls, with room at the sides.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.onRefresh});

  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = ListView(padding: const EdgeInsets.fromLTRB(32, 0, 32, 48), children: children);
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

// ---------------------------------------------------------------------------
// Home

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AdminStats? _stats;
  Dashboard? _dash;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stats == null && _error == null) _load();
  }

  Future<void> _load() async {
    final console = AdminScope.of(context);
    try {
      final (s, d) = await (console.backend.adminStats(), console.backend.adminDashboard(days: 14)).wait;
      if (mounted) setState(() => (_stats = s, _dash = d, _error = null));
      console.refreshCounts();
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    final console = AdminScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: t('운영 현황'),
          subtitle: t('오늘 들어온 것과 처리할 것'),
          actions: [
            OutlinedButton.icon(
              key: const Key('app-version'),
              onPressed: () => showAppVersionDialog(context, console.backend),
              icon: const Icon(Icons.system_update_outlined, size: 18),
              label: Text(t('앱 버전')),
            ),
            IconButton(tooltip: t('새로 고침'), onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
        ),
        Expanded(
          child: s == null
              ? LoadState(error: _error, onRetry: _load)
              : PageList(
                  onRefresh: _load,
                  children: [
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        _Stat(
                          t('검토 대기'),
                          s.pendingReview,
                          t('필터가 멈춘 글'),
                          urgent: s.pendingReview > 0,
                          onTap: () => console.go(AdminPage.review),
                        ),
                        _Stat(
                          t('처리할 신고'),
                          s.openReports,
                          t('아직 열린 신고'),
                          urgent: s.openReports > 0,
                          onTap: () => console.go(AdminPage.reports),
                        ),
                        _Stat(
                          t('오늘 가입'),
                          s.usersToday,
                          t('전체 {0}명', [s.users]),
                          onTap: () => console.go(AdminPage.users),
                        ),
                        _Stat(
                          t('오늘 올라온 글'),
                          s.postsToday,
                          t('전체 {0}개', [s.posts]),
                          onTap: () => console.go(AdminPage.posts),
                        ),
                        _Stat(t('정지된 사람'), s.suspended, '', onTap: () => console.go(AdminPage.users)),
                      ],
                    ),
                    const SizedBox(height: 32),
                    Text(
                      t('최근 14일'),
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SgColors.ink),
                    ),
                    const SizedBox(height: 12),
                    if (_dash case final d?) _DaysTable(days: d.days.reversed.toList()),
                  ],
                ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.note, {this.urgent = false, this.onTap});

  final String label;
  final int value;
  final String note;
  final bool urgent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 200,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SgRadius.md),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: SgText.small),
            const SizedBox(height: 8),
            Text(
              '$value',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: urgent ? SgColors.accentText : SgColors.ink,
              ),
            ),
            if (note.isNotEmpty) Text(note, style: SgText.meta),
          ],
        ),
      ),
    ),
  );
}

class _DaysTable extends StatelessWidget {
  const _DaysTable({required this.days});

  final List<DashboardDay> days;

  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingTextStyle: SgText.small.copyWith(fontWeight: FontWeight.w700),
        columns: [
          DataColumn(label: Text(t('날짜'))),
          DataColumn(label: Text(t('가입')), numeric: true),
          DataColumn(label: Text(t('글')), numeric: true),
          DataColumn(label: Text(t('공감')), numeric: true),
          DataColumn(label: Text(t('활동한 사람')), numeric: true),
        ],
        rows: [
          for (final d in days)
            DataRow(
              cells: [
                DataCell(Text(d.day)),
                DataCell(Text('${d.signups}')),
                DataCell(Text('${d.posts}')),
                DataCell(Text('${d.empathies}')),
                DataCell(Text('${d.activePeople}')),
              ],
            ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Review

class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  List<ReviewItem>? _items;
  String? _error;
  final _picked = <String>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final items = await AdminScope.of(context).backend.reviewQueue();
      if (!mounted) return;
      setState(() {
        _items = items;
        _error = null;
        _picked.retainAll(items.map((i) => i.id));
      });
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  Future<void> _decide(Iterable<String> ids, bool publish) async {
    final console = AdminScope.of(context);
    await runOnEach(
      context,
      ids.toList(),
      (id) => console.backend.reviewPost(id, publish: publish),
      publish ? t('피드에 올렸어요') : t('차단을 유지했어요'),
    );
    _picked.clear();
    await _load();
    console.refreshCounts();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: t('검토 대기'),
          subtitle: t('필터가 막았거나 판단을 보류한 글이에요. 올리거나 차단을 유지해요.'),
          actions: [IconButton(tooltip: t('새로 고침'), onPressed: _load, icon: const Icon(Icons.refresh))],
        ),
        SelectionBar(
          count: _picked.length,
          onClear: () => setState(_picked.clear),
          actions: [
            OutlinedButton(onPressed: () => _decide(_picked, false), child: Text(t('차단 유지'))),
            FilledButton(
              key: const Key('bulk-publish'),
              onPressed: () => _decide(_picked, true),
              child: Text(t('피드에 올리기')),
            ),
          ],
        ),
        Expanded(
          child: items == null
              ? LoadState(error: _error, onRetry: _load)
              : items.isEmpty
              ? LoadState(empty: t('검토할 글이 없어요.'))
              : PageList(
                  onRefresh: _load,
                  children: [
                    CheckboxListTile(
                      key: const Key('pick-all'),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      value: _picked.length == items.length,
                      onChanged: (on) => setState(() {
                        _picked.clear();
                        if (on!) _picked.addAll(items.map((i) => i.id));
                      }),
                      title: Text(t('전체 선택 ({0})', [items.length]), style: SgText.small),
                    ),
                    for (final item in items)
                      _Row(
                        key: ValueKey(item.id),
                        picked: _picked.contains(item.id),
                        onPick: (on) => setState(() => on ? _picked.add(item.id) : _picked.remove(item.id)),
                        head: [
                          PersonLink(userId: item.authorId, name: item.authorName, handle: item.authorHandle),
                          Text(stamp(item.createdAt), style: SgText.meta),
                          Tag(blockedReasonName(item.blockedReason), strong: true),
                          for (final issue in item.issues) Tag(t('입력: {0}', [issue])),
                        ],
                        body: item.body,
                        actions: [
                          OutlinedButton(onPressed: () => _decide([item.id], false), child: Text(t('차단 유지'))),
                          FilledButton(onPressed: () => _decide([item.id], true), child: Text(t('피드에 올리기'))),
                        ],
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// One row of a list with a tick box: who and what on top, the words, then actions.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.head,
    required this.body,
    required this.actions,
    this.picked,
    this.onPick,
    this.below,
  });

  final List<Widget> head;
  final String? body;
  final List<Widget> actions;
  final bool? picked;
  final ValueChanged<bool>? onPick;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Panel(
      padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (picked != null)
            Checkbox(value: picked, onChanged: (v) => onPick?.call(v ?? false))
          else
            const SizedBox(width: 8),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: head),
                if (body != null) ...[
                  const SizedBox(height: 8),
                  SelectableText(body!, style: TextStyle(fontSize: 15, height: 1.55, color: SgColors.ink)),
                ],
                ?below,
              ],
            ),
          ),
          if (actions.isNotEmpty) ...[const SizedBox(width: 16), Wrap(spacing: 8, runSpacing: 8, children: actions)],
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Reports

/// Open reports about one post, or about a person when no post is named.
class _ReportGroup {
  _ReportGroup(this.key, this.first);

  final String key;
  final OpenReport first;
  final reports = <OpenReport>[];

  String get userId => first.userId;
  String? get postId => first.postId;
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  List<OpenReport>? _items;
  String? _error;
  String _reason = 'all';
  final _picked = <String>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final items = await AdminScope.of(context).backend.openReports();
      if (mounted) setState(() => (_items = items, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  List<_ReportGroup> _groups(List<OpenReport> items) {
    final out = <String, _ReportGroup>{};
    for (final r in items) {
      if (_reason != 'all' && r.reason != _reason) continue;
      final key = r.postId ?? 'user:${r.userId}';
      (out[key] ??= _ReportGroup(key, r)).reports.add(r);
    }
    return out.values.toList();
  }

  /// Takes the action on each group, then closes its reports.
  Future<void> _handle(List<_ReportGroup> groups, String action) async {
    final console = AdminScope.of(context);
    final b = console.backend;
    String note = 'no action';
    if (action == 'remove') {
      final n = await askNote(
        context,
        title: t('글 {0}개를 내릴까요?', [groups.where((g) => g.postId != null).length]),
        action: t('내리기'),
      );
      if (n == null) return;
      note = 'removed: $n';
      for (final g in groups) {
        if (g.postId != null) await b.removePost(g.postId!, note: n).catchError((Object _) {});
      }
    } else if (action == 'suspend') {
      final handles = {for (final g in groups) g.first.userHandle};
      final s = await askSuspension(context, handles.join(', @'));
      if (s == null || !mounted) return;
      note = 'suspended: ${s.reason}';
      for (final id in {for (final g in groups) g.userId}) {
        await b.setSuspended(id, suspended: true, reason: s.reason, days: s.days).catchError((Object _) {});
      }
    }
    if (!mounted) return;
    await runOnEach(
      context,
      [
        for (final g in groups)
          for (final r in g.reports) r.id,
      ],
      (id) => b.resolveReport(id, note: note),
      t('처리했어요'),
    );
    _picked.clear();
    await _load();
    console.refreshCounts();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final groups = items == null ? const <_ReportGroup>[] : _groups(items);
    final picked = groups.where((g) => _picked.contains(g.key)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: t('신고 목록'),
          subtitle: t('같은 글이나 사람에 대한 신고는 한 줄로 묶어 보여줘요.'),
          actions: [
            DropdownButton<String>(
              key: const Key('report-reason'),
              value: _reason,
              underline: const SizedBox.shrink(),
              items: [
                DropdownMenuItem(value: 'all', child: Text(t('모든 사유'))),
                for (final e in reportReasons.entries) DropdownMenuItem(value: e.key, child: Text(t(e.value))),
              ],
              onChanged: (v) => setState(() {
                _reason = v ?? 'all';
                _picked.clear();
              }),
            ),
            IconButton(tooltip: t('새로 고침'), onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
        ),
        SelectionBar(
          count: picked.length,
          onClear: () => setState(_picked.clear),
          actions: [
            OutlinedButton(
              key: const Key('bulk-dismiss'),
              onPressed: () => _handle(picked, 'dismiss'),
              child: Text(t('문제 없음')),
            ),
            if (picked.any((g) => g.postId != null))
              OutlinedButton(onPressed: () => _handle(picked, 'remove'), child: Text(t('글 내리기'))),
            FilledButton(onPressed: () => _handle(picked, 'suspend'), child: Text(t('정지'))),
          ],
        ),
        Expanded(
          child: items == null
              ? LoadState(error: _error, onRetry: _load)
              : groups.isEmpty
              ? LoadState(empty: t('처리할 신고가 없어요.'))
              : PageList(
                  onRefresh: _load,
                  children: [
                    for (final g in groups)
                      _Row(
                        key: ValueKey(g.key),
                        picked: _picked.contains(g.key),
                        onPick: (on) => setState(() => on ? _picked.add(g.key) : _picked.remove(g.key)),
                        head: [
                          PersonLink(userId: g.userId, name: g.first.userName, handle: g.first.userHandle),
                          Tag(t('신고 {0}건', [g.reports.length]), strong: g.reports.length > 1),
                          for (final reason in {for (final r in g.reports) r.reason})
                            Tag(t(reportReasons[reason] ?? reason)),
                          if (g.first.reportsOnUser > g.reports.length) Tag(t('이 사람 신고 {0}건', [g.first.reportsOnUser])),
                          Text(stamp(g.reports.first.createdAt), style: SgText.meta),
                        ],
                        body: g.first.postBody ?? t('(사람 자체에 대한 신고)'),
                        below: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final r in g.reports)
                                Text(
                                  '@${r.reporterHandle} · ${t(reportReasons[r.reason] ?? r.reason)}${r.note.isEmpty ? '' : ' · ${r.note}'}',
                                  style: SgText.meta,
                                ),
                            ],
                          ),
                        ),
                        actions: [
                          OutlinedButton(onPressed: () => _handle([g], 'dismiss'), child: Text(t('문제 없음'))),
                          if (g.postId != null)
                            OutlinedButton(onPressed: () => _handle([g], 'remove'), child: Text(t('글 내리기'))),
                          FilledButton(onPressed: () => _handle([g], 'suspend'), child: Text(t('정지'))),
                        ],
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// All posts

class PostsPage extends StatefulWidget {
  const PostsPage({super.key});

  @override
  State<PostsPage> createState() => _PostsPageState();
}

class _PostsPageState extends State<PostsPage> {
  final _query = TextEditingController();
  String _status = 'all';
  List<AdminPost>? _items;
  String? _next;
  String? _error;
  bool _more = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items == null && _error == null) _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final b = AdminScope.of(context).backend;
    if (more) setState(() => _more = true);
    try {
      final page = await b.adminPosts(query: _query.text.trim(), status: _status, before: more ? _next : null);
      if (!mounted) return;
      setState(() {
        _items = more ? [...?_items, ...page.items] : page.items;
        _next = page.next;
        _error = null;
        _more = false;
      });
    } catch (e) {
      if (mounted) setState(() => (_error = failure(e), _more = false));
    }
  }

  Future<void> _remove(AdminPost p) async {
    final note = await askNote(context, title: t('이 글을 내릴까요?'), action: t('내리기'));
    if (note == null || !mounted) return;
    await runOnEach(context, [p.id], (id) => AdminScope.of(context).backend.removePost(id, note: note), t('내렸어요'));
    await _load();
  }

  Future<void> _restore(AdminPost p) async {
    final note = await askNote(context, title: t('이 글을 되살릴까요?'), action: t('되살리기'));
    if (note == null || !mounted) return;
    await runOnEach(context, [p.id], (id) => AdminScope.of(context).backend.restorePost(id, note: note), t('되살렸어요'));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: t('전체 글'), subtitle: t('공개, 차단, 내린 글을 모두 찾아요. 관리자가 내린 글은 되살릴 수 있어요.')),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
          child: Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 360,
                child: TextField(
                  key: const Key('posts-query'),
                  controller: _query,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _load(),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: t('글 내용이나 아이디로 찾기'),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(tooltip: t('찾기'), icon: const Icon(Icons.search), onPressed: _load),
                  ),
                ),
              ),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'all', label: Text(t('전체'))),
                  ButtonSegment(value: 'published', label: Text(t('공개'))),
                  ButtonSegment(value: 'blocked', label: Text(t('차단'))),
                  ButtonSegment(value: 'deleted', label: Text(t('내림·지움'))),
                ],
                selected: {_status},
                onSelectionChanged: (s) {
                  setState(() => _status = s.first);
                  _load();
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: items == null
              ? LoadState(error: _error, onRetry: _load)
              : items.isEmpty
              ? LoadState(empty: t('찾는 글이 없어요.'))
              : PageList(
                  onRefresh: _load,
                  children: [
                    for (final p in items)
                      _Row(
                        key: ValueKey(p.id),
                        head: [
                          Tag(postStatusName(p), strong: p.status != 'published'),
                          PersonLink(userId: p.authorId, name: p.authorName, handle: p.authorHandle),
                          Text(stamp(p.createdAt), style: SgText.meta),
                          Text(t('공감 {0}', [p.empathies]), style: SgText.meta),
                          if (p.reports > 0) Tag(t('신고 {0}', [p.reports]), strong: true),
                        ],
                        body: p.body,
                        actions: [
                          if (p.status == 'published')
                            OutlinedButton(onPressed: () => _remove(p), child: Text(t('내리기'))),
                          if (p.status == 'deleted' && p.removedByAdmin)
                            OutlinedButton(
                              key: Key('restore-${p.id}'),
                              onPressed: () => _restore(p),
                              child: Text(t('되살리기')),
                            ),
                        ],
                      ),
                    if (_next != null)
                      Center(
                        child: _more
                            ? const CircularProgressIndicator()
                            : TextButton(onPressed: () => _load(more: true), child: Text(t('더 보기'))),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// People

class UsersPage extends StatefulWidget {
  const UsersPage({super.key});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  final _query = TextEditingController();
  List<AdminUser>? _users;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_users == null && _error == null) _search();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    try {
      final users = await AdminScope.of(context).backend.searchUsers(_query.text.trim());
      if (mounted) setState(() => (_users = users, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  Future<void> _open(AdminUser u) async {
    await AdminScope.of(context).openUser(u.id);
    await _search();
  }

  @override
  Widget build(BuildContext context) {
    final users = _users;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: t('회원'), subtitle: t('줄을 누르면 글, 신고, 제재 이력과 메모를 볼 수 있어요.')),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 360,
              child: TextField(
                key: const Key('users-query'),
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: t('아이디나 이름으로 찾기'),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(tooltip: t('찾기'), icon: const Icon(Icons.search), onPressed: _search),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: users == null
              ? LoadState(error: _error, onRetry: _search)
              : users.isEmpty
              ? LoadState(empty: t('찾는 사람이 없어요.'))
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(32, 0, 32, 48),
                  child: Panel(
                    padding: EdgeInsets.zero,
                    child: SizedBox(
                      width: double.infinity,
                      child: DataTable(
                        showCheckboxColumn: false,
                        headingTextStyle: SgText.small.copyWith(fontWeight: FontWeight.w700),
                        columns: [
                          DataColumn(label: Text(t('이름'))),
                          DataColumn(label: Text(t('가입일'))),
                          DataColumn(label: Text(t('글')), numeric: true),
                          DataColumn(label: Text(t('30일 차단')), numeric: true),
                          DataColumn(label: Text(t('상태'))),
                        ],
                        rows: [
                          for (final u in users)
                            DataRow(
                              key: ValueKey(u.id),
                              onSelectChanged: (_) => _open(u),
                              cells: [
                                DataCell(Text('${u.displayName} @${u.handle}')),
                                DataCell(Text(u.createdAt == null ? '' : stamp(u.createdAt!).substring(0, 10))),
                                DataCell(Text('${u.posts}')),
                                DataCell(Text('${u.recentBlocks}')),
                                DataCell(
                                  u.suspended
                                      ? Tag(suspensionLabel(u), strong: true)
                                      : Text(t('정상'), style: SgText.small),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// "정지됨", with when it ends if it ends by itself.
String suspensionLabel(AdminUser u) =>
    u.suspendedUntil == null ? t('정지됨') : t('정지 ~{0}', [stamp(u.suspendedUntil!).substring(5)]);
