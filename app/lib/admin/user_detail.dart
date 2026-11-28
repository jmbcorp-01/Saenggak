import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../models/admin.dart';
import '../models/post.dart' show avatarPalette;
import '../models/social.dart' show reportReasons;
import '../theme/tokens.dart';
import '../widgets/post_tile.dart' show Avatar;
import 'common.dart';
import 'console.dart';
import 'pages.dart';

/// One person in full: who they are, what they wrote, what was reported,
/// what admins did, and the notes admins keep. Opens over the page.
class UserDetailPanel extends StatefulWidget {
  const UserDetailPanel({super.key, required this.userId});

  final String userId;

  @override
  State<UserDetailPanel> createState() => _UserDetailPanelState();
}

class _UserDetailPanelState extends State<UserDetailPanel> {
  AdminUserDetail? _d;
  String? _error;
  final _note = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_d == null && _error == null) _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await AdminScope.of(context).backend.adminUser(widget.userId);
      if (mounted) setState(() => (_d = d, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  Future<void> _act(Future<void> Function() step, String done) async {
    try {
      await step();
      if (mounted) toast(context, done);
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
    await _load();
  }

  Future<void> _suspend(AdminUser u) async {
    final b = AdminScope.of(context).backend;
    if (u.suspended) {
      await _act(() => b.setSuspended(u.id, suspended: false), t('정지를 풀었어요.'));
      return;
    }
    final s = await askSuspension(context, u.handle);
    if (s == null) return;
    await _act(
      () => b.setSuspended(u.id, suspended: true, reason: s.reason, days: s.days),
      s.days == null ? t('정지했어요. 풀 때까지 이어져요.') : t('{0}일 정지했어요. 기간이 끝나면 저절로 풀려요.', [s.days!]),
    );
  }

  Future<void> _addNote() async {
    final body = _note.text.trim();
    if (body.isEmpty) return;
    final b = AdminScope.of(context).backend;
    await _act(() => b.addAdminNote(widget.userId, body), t('메모를 남겼어요.'));
    _note.clear();
  }

  Future<void> _post(AdminPost p) async {
    final b = AdminScope.of(context).backend;
    final restore = p.status == 'deleted';
    final note = await askNote(
      context,
      title: restore ? t('이 글을 되살릴까요?') : t('이 글을 내릴까요?'),
      action: restore ? t('되살리기') : t('내리기'),
    );
    if (note == null) return;
    await _act(
      () => restore ? b.restorePost(p.id, note: note) : b.removePost(p.id, note: note),
      restore ? t('되살렸어요') : t('내렸어요'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 8, 0),
          child: Row(
            children: [
              Text(t('회원 상세'), style: SgText.small),
              const Spacer(),
              IconButton(tooltip: t('닫기'), onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
            ],
          ),
        ),
        Expanded(
          child: d == null ? LoadState(error: _error, onRetry: _load) : _body(d),
        ),
      ],
    );
  }

  Widget _section(String title, List<Widget> children, {String? empty}) => Padding(
    padding: const EdgeInsets.only(top: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: SgColors.ink),
        ),
        const SizedBox(height: 10),
        if (children.isEmpty && empty != null) Text(empty, style: SgText.small) else ...children,
      ],
    ),
  );

  Widget _body(AdminUserDetail d) {
    final u = d.user;
    final facts = [
      if (u.createdAt != null) t('가입 {0}', [stamp(u.createdAt!).substring(0, 10)]),
      t('유입 {0}', [d.source ?? t('직접')]),
      t('공개 글 {0}', [u.posts]),
      t('받은 공감 {0}', [d.empathiesReceived]),
      t('팔로워 {0}', [d.followers]),
      t('팔로잉 {0}', [d.following]),
      t('30일 차단 {0}', [u.recentBlocks]),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
      children: [
        Row(
          children: [
            Avatar(
              initial: u.displayName.isEmpty ? '?' : u.displayName.substring(0, 1),
              color: avatarPalette[u.id.hashCode.abs() % avatarPalette.length],
              photoUrl: u.photoUrl,
              size: 56,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    u.displayName,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: SgColors.ink),
                  ),
                  Text('@${u.handle}', style: SgText.small),
                ],
              ),
            ),
            if (u.suspended) Tag(suspensionLabel(u), strong: true),
          ],
        ),
        if (u.suspended && (u.suspendedReason ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(t('정지 사유: {0}', [u.suspendedReason!]), style: SgText.small),
        ],
        if (u.bio.isNotEmpty) ...[const SizedBox(height: 12), Text(u.bio)],
        const SizedBox(height: 12),
        Wrap(spacing: 14, runSpacing: 4, children: [for (final f in facts) Text(f, style: SgText.meta)]),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              key: const Key('detail-suspend'),
              onPressed: () => _suspend(u),
              child: Text(u.suspended ? t('정지 풀기') : t('정지')),
            ),
            if (u.photoUrl != null)
              OutlinedButton(
                onPressed: () => _act(() => AdminScope.of(context).backend.removePhoto(u.id), t('사진을 내렸어요.')),
                child: Text(t('사진 내리기')),
              ),
          ],
        ),
        _section(t('관리자 메모'), [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('note-field'),
                  controller: _note,
                  maxLength: 1000,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    isDense: true,
                    counterText: '',
                    hintText: t('다른 관리자도 볼 수 있는 메모'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(key: const Key('note-save'), onPressed: _addNote, child: Text(t('남기기'))),
            ],
          ),
          const SizedBox(height: 8),
          for (final n in d.notes) _line(n.text, '@${n.adminHandle ?? '?'} · ${stamp(n.at)}'),
        ]),
        _section(t('최근 글'), [
          for (final p in d.posts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            children: [
                              Tag(postStatusName(p), strong: p.status != 'published'),
                              Text(stamp(p.createdAt), style: SgText.meta),
                              Text(t('공감 {0}', [p.empathies]), style: SgText.meta),
                              if (p.reports > 0) Text(t('신고 {0}', [p.reports]), style: SgText.meta),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(p.body, maxLines: 6, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    if (p.status == 'published' || (p.status == 'deleted' && p.removedByAdmin))
                      TextButton(
                        onPressed: () => _post(p),
                        child: Text(p.status == 'published' ? t('내리기') : t('되살리기')),
                      ),
                  ],
                ),
              ),
            ),
        ], empty: t('쓴 글이 없어요.')),
        _section(t('받은 신고'), [
          for (final r in d.reports)
            _line(
              r.postBody ?? t('(사람 자체에 대한 신고)'),
              [
                t(reportReasons[r.reason] ?? r.reason),
                '@${r.reporterHandle}',
                stamp(r.createdAt),
                if (r.resolvedAt == null) t('처리 전') else t('처리됨'),
                if (r.note.isNotEmpty) r.note,
              ].join(' · '),
            ),
        ], empty: t('받은 신고가 없어요.')),
        _section(t('처리 이력'), [
          for (final h in d.history)
            _line(
              auditActionName(h.text),
              ['@${h.adminHandle ?? t('자동')}', stamp(h.at), if (h.note.isNotEmpty) h.note].join(' · '),
            ),
        ], empty: t('관리자가 처리한 일이 없어요.')),
      ],
    );
  }

  Widget _line(String text, String meta) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
        Text(meta, style: SgText.meta),
      ],
    ),
  );
}
