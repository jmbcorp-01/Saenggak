import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/backend.dart';
import '../l10n/l10n.dart';
import '../models/outreach.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'console.dart';
import 'pages.dart' show PageList;

/// The console's outreach pages: how far along the user-count goals are and
/// what to do at each stage, and who to reach and where they gather.

String _n(int v) {
  final s = '$v';
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

String _date(DateTime d) {
  final l = d.toLocal();
  return '${l.year}.${l.month.toString().padLeft(2, '0')}.${l.day.toString().padLeft(2, '0')}';
}

Widget _heading(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Text(
    text,
    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SgColors.ink),
  ),
);

// ---------------------------------------------------------------------------
// Goals

/// What to do while working toward each goal.
List<String> _playbook(int? goal) => switch (goal) {
  10 => [
    t('아는 사람 10명에게 초대 링크를 직접 보내고, 첫 주에 매일 써 달라고 부탁하기'),
    t('피드가 비어 보이지 않게 운영진이 매일 오늘의 질문에 답하기'),
    t('써 본 사람에게 불편한 점을 직접 묻고 고치기'),
  ],
  100 => [
    t('홍보 대상에서 묶음 2~3개를 골라 활성으로 바꾸기'),
    t('카페와 커뮤니티의 홍보 게시판에 소개 글 올리기 (하루 2~3곳)'),
    t('오늘의 질문을 미리 승인해서 쓸 거리 만들기'),
    t('공감 많은 글을 홍보 탭에서 승인해 공식 계정에 올리기'),
  ],
  1000 => [
    t('홍보 영상을 매일 한 편씩 올리기'),
    t('글쓰기, 필사 크리에이터에게 협업 제안 보내기 (주 5곳)'),
    t('가입이 많은 묶음에 집중하고, 반응 없는 묶음은 보관하기'),
    t('앱스토어 검색어와 설명 다듬기'),
  ],
  10000 => [t('반응 좋은 영상 형식을 더 만들기'), t('언론과 뉴스레터에 소개 제안하기'), t('친구 초대가 잘 되는 흐름 다듬기'), t('가입하고 일주일 뒤에도 쓰는 비율 지키기')],
  _ => [t('10,000명을 넘었어요. 다음 목표를 정해 주세요.')],
};

class GoalsPage extends StatefulWidget {
  const GoalsPage({super.key});

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  GoalProgress? _goals;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_goals == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final g = await AdminScope.of(context).backend.adminGoals();
      if (mounted) setState(() => (_goals = g, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _goals;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: t('성장 목표'),
          subtitle: t('10명에서 10,000명까지, 지금 어디쯤인지와 다음에 할 일'),
          actions: [IconButton(tooltip: t('새로 고침'), onPressed: _load, icon: const Icon(Icons.refresh))],
        ),
        Expanded(
          child: g == null
              ? LoadState(error: _error, onRetry: _load)
              : PageList(
                  onRefresh: _load,
                  children: [
                    _Progress(goals: g),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final (k, goal) in g.goals.indexed)
                          _Milestone(
                            goal: goal,
                            reached: k < g.reached.length ? g.reached[k] : null,
                            current: goal == g.next,
                          ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    _heading(g.next == null ? t('다음 단계') : t('{0}명까지 할 일', [_n(g.next!)])),
                    Panel(
                      key: const Key('goal-playbook'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final line in _playbook(g.next))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.check_circle_outline, size: 18, color: SgColors.muted),
                                  const SizedBox(width: 10),
                                  Expanded(child: Text(line, style: SgText.body)),
                                ],
                              ),
                            ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.icon(
                              key: const Key('goal-to-targets'),
                              onPressed: () => AdminScope.of(context).go(AdminPage.targets),
                              icon: const Icon(Icons.travel_explore),
                              label: Text(t('홍보 대상 보기')),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.goals});

  final GoalProgress goals;

  @override
  Widget build(BuildContext context) {
    final g = goals;
    final next = g.next;
    final prev = next == null ? g.goals.last : g.goals.lastWhere((x) => x < next, orElse: () => 0);
    final share = next == null ? 1.0 : ((g.users - prev) / (next - prev)).clamp(0.0, 1.0);
    final days = g.daysToNext;
    return Panel(
      key: const Key('goal-progress'),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('지금 함께하는 사람'), style: SgText.small),
          const SizedBox(height: 4),
          Text(
            t('{0}명', [_n(g.users)]),
            style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: SgColors.ink),
          ),
          const SizedBox(height: 4),
          Text(
            next == null ? t('모든 목표를 이뤘어요.') : t('다음 목표 {0}명까지 {1}명 남았어요.', [_n(next), _n(next - g.users)]),
            style: SgText.body,
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(SgRadius.pill),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 10,
              backgroundColor: SgColors.band,
              color: SgColors.accent,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            [
              t('최근 2주 하루 평균 {0}명 가입', [g.pace.toStringAsFixed(1)]),
              if (days != null) t('이대로면 약 {0}일 뒤 도달', [_n(days)]),
              t('일주일 안에 활동한 사람 {0}명', [_n(g.active7)]),
            ].join(' · '),
            style: SgText.small,
          ),
        ],
      ),
    );
  }
}

class _Milestone extends StatelessWidget {
  const _Milestone({required this.goal, required this.reached, required this.current});

  final int goal;
  final DateTime? reached;
  final bool current;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 200,
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                reached != null ? Icons.flag : (current ? Icons.directions_run : Icons.outlined_flag),
                size: 18,
                color: reached != null || current ? SgColors.accentText : SgColors.muted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  t('{0}명', [_n(goal)]),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: SgColors.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (reached != null)
            Text(t('{0} 달성', [_date(reached!)]), style: SgText.meta)
          else
            Tag(current ? t('진행 중') : t('대기'), strong: current),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Targets

String genderName(String g) => switch (g) {
  'female' => t('여성'),
  'male' => t('남성'),
  _ => t('성별 무관'),
};

String placeKindName(String k) => switch (k) {
  'hashtag' => t('해시태그'),
  'youtube' => t('유튜브'),
  'instagram' => t('인스타그램'),
  'tiktok' => t('틱톡'),
  'cafe' => t('네이버 카페'),
  'community' => t('커뮤니티'),
  'blog' => t('블로그'),
  'media' => t('매체'),
  _ => t('기타'),
};

String placeStatusName(String s) => switch (s) {
  'new' => t('새로 찾음'),
  'drafted' => t('초안 있음'),
  'contacted' => t('연락함'),
  'replied' => t('답장 옴'),
  'joined' => t('함께하기로 함'),
  'declined' => t('거절'),
  'skipped' => t('건너뜀'),
  _ => s,
};

String _sourceName(String s) => switch (s) {
  'youtube' => t('YouTube 검색'),
  'naver' => t('네이버 검색'),
  'admin' => t('직접 추가'),
  _ => t('Claude 제안'),
};

class TargetsPage extends StatefulWidget {
  const TargetsPage({super.key});

  @override
  State<TargetsPage> createState() => _TargetsPageState();
}

class _TargetsPageState extends State<TargetsPage> {
  List<Persona>? _personas;
  String? _error;
  String? _selected;
  bool _archived = false;
  bool _suggesting = false;

  /// Bumped when the search keys change, so the open persona reloads.
  int _keysVersion = 0;

  Backend get _backend => AdminScope.of(context).backend;

  Future<void> _keys() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => SearchKeysDialog(backend: _backend),
    );
    if (changed == true && mounted) setState(() => _keysVersion++);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_personas == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final list = await _backend.personas(status: _archived ? 'archived' : null);
      if (!mounted) return;
      setState(() {
        _personas = list;
        _error = null;
        if (!list.any((p) => p.id == _selected)) {
          _selected = list.where((p) => p.status == 'active').firstOrNull?.id ?? list.firstOrNull?.id;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  Future<void> _suggest() async {
    setState(() => _suggesting = true);
    try {
      final n = await _backend.suggestPersonas();
      if (mounted) toast(context, t('추천 묶음 {0}개를 받았어요. 살펴보고 쓸 것만 활성으로 바꾸세요.', [n]));
      await _load();
    } catch (e) {
      if (mounted) toast(context, failure(e));
    } finally {
      if (mounted) setState(() => _suggesting = false);
    }
  }

  Future<void> _edit([Persona? p]) async {
    final form = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _PersonaForm(persona: p),
    );
    if (form == null || !mounted) return;
    try {
      final id = await _backend.savePersona(form, id: p?.id);
      if (mounted) setState(() => _selected = id);
      await _load();
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
  }

  Future<void> _setStatus(Persona p, String status) async {
    try {
      await _backend.setPersonaStatus(p.id, status);
      await _load();
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _personas;
    final selected = list?.where((p) => p.id == _selected).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: t('홍보 대상'),
          subtitle: t('생각을 쓸 만한 사람들의 묶음과, 그들이 모이는 곳'),
          actions: [
            OutlinedButton.icon(
              key: const Key('outreach-sender'),
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => SenderDialog(backend: _backend),
              ),
              icon: const Icon(Icons.badge_outlined),
              label: Text(t('보내는 사람')),
            ),
            OutlinedButton.icon(
              key: const Key('search-keys'),
              onPressed: _keys,
              icon: const Icon(Icons.key_outlined),
              label: Text(t('검색 키')),
            ),
            OutlinedButton.icon(
              key: const Key('persona-new'),
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: Text(t('새 묶음')),
            ),
            FilledButton.icon(
              key: const Key('persona-suggest'),
              onPressed: _suggesting ? null : _suggest,
              icon: _suggesting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome),
              label: Text(t('Claude에게 추천받기')),
            ),
          ],
        ),
        Expanded(
          child: list == null
              ? LoadState(error: _error, onRetry: _load)
              : LayoutBuilder(
                  builder: (context, box) {
                    final side = _PersonaList(
                      personas: list,
                      selected: _selected,
                      archived: _archived,
                      onPick: (id) => setState(() => _selected = id),
                      onArchived: (v) {
                        setState(() => (_archived = v, _personas = null));
                        _load();
                      },
                      onUse: (p) => _setStatus(p, 'active'),
                    );
                    final detail = selected == null
                        ? LoadState(empty: t('왼쪽에서 묶음을 고르거나 Claude에게 추천받으세요.'))
                        : _PersonaDetail(
                            key: ValueKey('${selected.id}/$_keysVersion'),
                            persona: selected,
                            onEdit: () => _edit(selected),
                            onStatus: (s) => _setStatus(selected, s),
                            onChanged: _load,
                          );
                    if (box.maxWidth >= 900) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 320, child: side),
                          VerticalDivider(width: 1, color: SgColors.line),
                          Expanded(child: detail),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        SizedBox(height: (box.maxHeight * 0.35).clamp(160, 320), child: side),
                        Divider(height: 1, color: SgColors.line),
                        Expanded(child: detail),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _PersonaList extends StatelessWidget {
  const _PersonaList({
    required this.personas,
    required this.selected,
    required this.archived,
    required this.onPick,
    required this.onArchived,
    required this.onUse,
  });

  final List<Persona> personas;
  final String? selected;
  final bool archived;
  final ValueChanged<String> onPick;
  final ValueChanged<bool> onArchived;
  final ValueChanged<Persona> onUse;

  @override
  Widget build(BuildContext context) {
    final active = personas.where((p) => p.status == 'active').toList();
    final suggested = personas.where((p) => p.status == 'suggested').toList();
    final stored = personas.where((p) => p.status == 'archived').toList();
    Widget tile(Persona p) => ListTile(
      key: Key('persona-${p.id}'),
      selected: p.id == selected,
      selectedTileColor: SgColors.band,
      title: Text(
        p.name,
        style: TextStyle(fontWeight: FontWeight.w600, color: SgColors.ink),
      ),
      subtitle: Text(
        [
          [p.ageBand, genderName(p.gender)].where((s) => s.isNotEmpty).join(' · '),
          t('장소 {0} · 연락 {1} · 가입 {2}', [p.places, p.contacted, p.signups]),
        ].join('\n'),
        style: SgText.meta,
      ),
      isThreeLine: true,
      trailing: p.status == 'suggested'
          ? TextButton(key: Key('persona-use-${p.id}'), onPressed: () => onUse(p), child: Text(t('사용')))
          : null,
      onTap: () => onPick(p.id),
    );
    Widget group(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(label, style: SgText.meta),
    );
    return ListView(
      children: [
        if (!archived) ...[
          group(t('활성 {0}', [active.length])),
          if (active.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(t('아직 없어요. 추천받은 묶음에서 "사용"을 누르세요.'), style: SgText.small),
            ),
          for (final p in active) tile(p),
          if (suggested.isNotEmpty) ...[
            group(t('추천 (검토 필요) {0}', [suggested.length])),
            for (final p in suggested) tile(p),
          ],
        ] else ...[
          group(t('보관함 {0}', [stored.length])),
          for (final p in stored) tile(p),
        ],
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextButton.icon(
            key: const Key('persona-archived'),
            onPressed: () => onArchived(!archived),
            icon: Icon(archived ? Icons.arrow_back : Icons.inventory_2_outlined, size: 18),
            label: Text(archived ? t('활성 묶음으로') : t('보관함 보기')),
          ),
        ),
      ],
    );
  }
}

class _PersonaDetail extends StatefulWidget {
  const _PersonaDetail({
    super.key,
    required this.persona,
    required this.onEdit,
    required this.onStatus,
    required this.onChanged,
  });

  final Persona persona;
  final VoidCallback onEdit;
  final ValueChanged<String> onStatus;

  /// The places changed, so the counts on the list should too.
  final Future<void> Function() onChanged;

  @override
  State<_PersonaDetail> createState() => _PersonaDetailState();
}

class _PersonaDetailState extends State<_PersonaDetail> {
  PersonaPlaces? _data;
  String? _error;
  bool _finding = false;
  String _filter = 'open';

  Backend get _backend => AdminScope.of(context).backend;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_data == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final d = await _backend.personaPlaces(widget.persona.id);
      if (mounted) setState(() => (_data = d, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  Future<void> _find() async {
    setState(() => _finding = true);
    try {
      final r = await _backend.findPlaces(widget.persona.id);
      if (!mounted) return;
      final failed = r.failed.map(_sourceName).join(', ');
      toast(
        context,
        failed.isEmpty
            ? t('새로운 곳 {0}개를 찾았어요.', [r.added])
            : t('새로운 곳 {0}개를 찾았어요. {1}은(는) 이번에 실패했어요.', [r.added, failed]),
      );
      await _load();
      await widget.onChanged();
    } catch (e) {
      if (mounted) toast(context, failure(e));
    } finally {
      if (mounted) setState(() => _finding = false);
    }
  }

  Future<void> _add() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => _PlaceForm(backend: _backend, personaId: widget.persona.id),
    );
    if (added == true) {
      await _load();
      await widget.onChanged();
    }
  }

  Future<void> _status(OutreachPlace p, String status) async {
    try {
      await _backend.updatePlace(p.id, status: status);
      await _load();
      await widget.onChanged();
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
  }

  Future<void> _draft(OutreachPlace p) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _DraftDialog(backend: _backend, place: p),
    );
    await _load();
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.persona;
    final d = _data;
    final places = (d?.places ?? const <OutreachPlace>[])
        .where((x) => _filter == 'all' || !['declined', 'skipped'].contains(x.status))
        .toList();
    return PageList(
      onRefresh: _load,
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                p.name,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: SgColors.ink),
              ),
            ),
            IconButton(tooltip: t('편집'), onPressed: widget.onEdit, icon: const Icon(Icons.edit_outlined)),
            if (p.status == 'archived')
              TextButton(onPressed: () => widget.onStatus('active'), child: Text(t('다시 사용')))
            else
              TextButton(
                key: const Key('persona-archive'),
                onPressed: () => widget.onStatus('archived'),
                child: Text(t('보관')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (p.ageBand.isNotEmpty) Tag(p.ageBand, strong: true),
            Tag(genderName(p.gender), strong: true),
            for (final i in p.interests) Tag(i),
          ],
        ),
        if (p.description.isNotEmpty) ...[const SizedBox(height: 12), Text(p.description, style: SgText.body)],
        if (p.why.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(t('생각이 맞는 이유: {0}', [p.why]), style: SgText.small),
        ],
        if (p.keywords.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(t('찾는 말: {0}', [p.keywords.join(', ')]), style: SgText.small),
        ],
        const SizedBox(height: 12),
        Text(t('클릭 {0} · 가입 {1} · 일주일 뒤에도 쓰는 사람 {2}', [p.clicks, p.signups, p.active7]), style: SgText.meta),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(child: _heading(t('모이는 곳 {0}', [d?.places.length ?? p.places]))),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'open', label: Text(t('진행 중'))),
                ButtonSegment(value: 'all', label: Text(t('전체'))),
              ],
              selected: {_filter},
              onSelectionChanged: (s) => setState(() => _filter = s.first),
              showSelectedIcon: false,
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const Key('places-find'),
              onPressed: _finding ? null : _find,
              icon: _finding
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.travel_explore),
              label: Text(_finding ? t('찾는 중… (30초쯤 걸려요)') : t('모이는 곳 찾기')),
            ),
            OutlinedButton.icon(
              key: const Key('places-add'),
              onPressed: _add,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: Text(t('직접 추가')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (d != null)
          Text(
            d.finders.isEmpty
                ? t('지금은 Claude 제안만 나와요. 위의 [검색 키]에 YouTube나 네이버 키를 넣으면 실제 채널과 카페를 숫자와 함께 찾아요.')
                : t('Claude 제안과 함께 {0}으로 찾아요.', [d.finders.map(_sourceName).join(', ')]),
            style: SgText.meta,
          ),
        const SizedBox(height: 12),
        if (d == null)
          LoadState(error: _error, onRetry: _load)
        else if (places.isEmpty)
          LoadState(empty: t('아직 찾은 곳이 없어요. "모이는 곳 찾기"를 눌러 보세요.'))
        else
          for (final x in places) _PlaceRow(place: x, onStatus: (s) => _status(x, s), onDraft: () => _draft(x)),
      ],
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({required this.place, required this.onStatus, required this.onDraft});

  final OutreachPlace place;
  final ValueChanged<String> onStatus;
  final VoidCallback onDraft;

  @override
  Widget build(BuildContext context) {
    final p = place;
    final uri = p.url.isEmpty ? null : Uri.tryParse(p.url);
    return Padding(
      key: Key('place-${p.id}'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Tag(placeKindName(p.kind), strong: true),
                      InkWell(
                        onTap: uri == null ? null : () => launchUrl(uri, mode: LaunchMode.externalApplication),
                        child: Text(
                          p.kind == 'hashtag' ? '#${p.name}' : p.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: SgColors.ink,
                            decoration: uri == null ? null : TextDecoration.underline,
                          ),
                        ),
                      ),
                      if (p.audience.isNotEmpty) Text(p.audience, style: SgText.small),
                      Tag(p.verified ? _sourceName(p.source) : t('Claude 제안 · 직접 확인 필요')),
                    ],
                  ),
                  if (p.note.isNotEmpty) ...[const SizedBox(height: 6), Text(p.note, style: SgText.small)],
                  if (p.linkCode != null) ...[
                    const SizedBox(height: 6),
                    Text(t('전용 링크 {0} · 클릭 {1} · 가입 {2}', [p.linkCode, p.clicks, p.signups]), style: SgText.meta),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                DropdownButton<String>(
                  key: Key('place-status-${p.id}'),
                  value: p.status,
                  underline: const SizedBox.shrink(),
                  isDense: true,
                  items: [for (final s in placeStatuses) DropdownMenuItem(value: s, child: Text(placeStatusName(s)))],
                  onChanged: (s) {
                    if (s != null && s != p.status) onStatus(s);
                  },
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: Key('place-draft-${p.id}'),
                  onPressed: onDraft,
                  icon: const Icon(Icons.edit_note, size: 18),
                  label: Text(p.draft.isEmpty ? t('홍보글 쓰기') : t('홍보글 보기')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The message for one place: Claude's draft with the place's own link,
/// edited, copied and sent by hand.
class _DraftDialog extends StatefulWidget {
  const _DraftDialog({required this.backend, required this.place});

  final Backend backend;
  final OutreachPlace place;

  @override
  State<_DraftDialog> createState() => _DraftDialogState();
}

class _DraftDialogState extends State<_DraftDialog> {
  late final _text = TextEditingController(text: widget.place.draft);
  bool _busy = false;

  /// False once we know no sender is set, so the draft would be signed only by "the team".
  bool _hasSender = true;

  @override
  void initState() {
    super.initState();
    _checkSender();
    if (widget.place.draft.isEmpty) _redraft();
  }

  Future<void> _checkSender() async {
    try {
      final s = await widget.backend.outreachSender();
      if (mounted) setState(() => _hasSender = s != null);
    } catch (_) {
      // Only a hint; the draft works without it.
    }
  }

  Future<void> _setSender() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => SenderDialog(backend: widget.backend),
    );
    if (saved == true && mounted) {
      setState(() => _hasSender = true);
      _redraft();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _redraft() async {
    setState(() => _busy = true);
    try {
      final d = await widget.backend.draftOutreach(widget.place.id);
      if (mounted) _text.text = d.draft;
    } catch (e) {
      if (mounted) toast(context, failure(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({bool sent = false}) async {
    setState(() => _busy = true);
    try {
      await widget.backend.updatePlace(widget.place.id, draft: _text.text, status: sent ? 'contacted' : null);
      if (mounted) {
        toast(context, sent ? t('연락함으로 표시했어요.') : t('저장했어요.'));
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        toast(context, failure(e));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.place;
    return AlertDialog(
      title: Text(t('{0}에 보낼 홍보글', [p.kind == 'hashtag' ? '#${p.name}' : p.name])),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_hasSender)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        t('보내는 사람이 아직 없어서 "생각 팀" 이름으로만 서명돼요. 이름과 직함, 회신받을 이메일이 있으면 스팸으로 덜 보여요.'),
                        style: SgText.meta,
                      ),
                    ),
                    TextButton(
                      key: const Key('draft-set-sender'),
                      onPressed: _busy ? null : _setSender,
                      child: Text(t('보내는 사람 정하기')),
                    ),
                  ],
                ),
              ),
            if (_busy && _text.text.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              TextField(
                key: const Key('draft-text'),
                controller: _text,
                minLines: 8,
                maxLines: 14,
                maxLength: 2000,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            const SizedBox(height: 8),
            Text(
              t('보내는 건 직접 해 주세요. 동의 없이 광고성 메시지를 보내는 것은 법으로 금지되어 있고, 카페와 커뮤니티는 홍보 게시판 규칙을 지켜야 해요.'),
              style: SgText.meta,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : _redraft, child: Text(t('다시 쓰기'))),
        TextButton(
          key: const Key('draft-copy'),
          onPressed: _text.text.isEmpty
              ? null
              : () async {
                  await Clipboard.setData(ClipboardData(text: _text.text));
                  if (context.mounted) toast(context, t('복사했어요.'));
                },
          child: Text(t('복사')),
        ),
        TextButton(onPressed: _busy ? null : () => _save(), child: Text(t('저장'))),
        FilledButton(
          key: const Key('draft-sent'),
          onPressed: _busy || _text.text.isEmpty ? null : () => _save(sent: true),
          child: Text(t('보냈어요')),
        ),
      ],
    );
  }
}

List<String> _split(String s) => s.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

class _PersonaForm extends StatefulWidget {
  const _PersonaForm({this.persona});

  final Persona? persona;

  @override
  State<_PersonaForm> createState() => _PersonaFormState();
}

class _PersonaFormState extends State<_PersonaForm> {
  late final p = widget.persona;
  late final _name = TextEditingController(text: p?.name);
  late final _age = TextEditingController(text: p?.ageBand);
  late final _interests = TextEditingController(text: p?.interests.join(', '));
  late final _description = TextEditingController(text: p?.description);
  late final _why = TextEditingController(text: p?.why);
  late final _keywords = TextEditingController(text: p?.keywords.join(', '));
  late String _gender = p?.gender ?? 'any';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(p == null ? t('새 묶음') : t('묶음 편집')),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('persona-name'),
              controller: _name,
              maxLength: 60,
              decoration: InputDecoration(labelText: t('이름 (예: 20대 필사러)')),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _age,
                    maxLength: 30,
                    decoration: InputDecoration(labelText: t('나이대')),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _gender,
                    decoration: InputDecoration(labelText: t('성별')),
                    items: [for (final g in personaGenders) DropdownMenuItem(value: g, child: Text(genderName(g)))],
                    onChanged: (v) => setState(() => _gender = v ?? _gender),
                  ),
                ),
              ],
            ),
            TextField(
              controller: _interests,
              decoration: InputDecoration(labelText: t('관심사 (쉼표로 나눠요)')),
            ),
            TextField(
              controller: _description,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(labelText: t('어떤 사람들인지')),
            ),
            TextField(
              controller: _why,
              maxLines: 2,
              maxLength: 500,
              decoration: InputDecoration(labelText: t('생각이 맞는 이유')),
            ),
            TextField(
              controller: _keywords,
              decoration: InputDecoration(labelText: t('찾는 말 (쉼표로 나눠요, 앞의 3개로 검색해요)')),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(t('취소'))),
      FilledButton(
        key: const Key('persona-save'),
        onPressed: () {
          if (_name.text.trim().isEmpty) return;
          Navigator.pop(context, {
            'name': _name.text.trim(),
            'ageBand': _age.text.trim(),
            'gender': _gender,
            'interests': _split(_interests.text),
            'description': _description.text.trim(),
            'why': _why.text.trim(),
            'keywords': _split(_keywords.text),
          });
        },
        child: Text(t('저장')),
      ),
    ],
  );
}

class _PlaceForm extends StatefulWidget {
  const _PlaceForm({required this.backend, required this.personaId});

  final Backend backend;
  final String personaId;

  @override
  State<_PlaceForm> createState() => _PlaceFormState();
}

class _PlaceFormState extends State<_PlaceForm> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _audience = TextEditingController();
  final _note = TextEditingController();
  String _kind = 'cafe';

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    try {
      await widget.backend.addPlace(
        widget.personaId,
        kind: _kind,
        name: _name.text.trim(),
        url: _url.text.trim(),
        audience: _audience.text.trim(),
        note: _note.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.code == 'taken' ? t('이미 있는 곳이에요.') : failure(e));
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('모이는 곳 직접 추가')),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _kind,
            decoration: InputDecoration(labelText: t('종류')),
            items: [for (final k in placeKinds) DropdownMenuItem(value: k, child: Text(placeKindName(k)))],
            onChanged: (v) => setState(() => _kind = v ?? _kind),
          ),
          TextField(
            key: const Key('place-name'),
            controller: _name,
            maxLength: 100,
            decoration: InputDecoration(labelText: t('이름')),
          ),
          TextField(
            controller: _url,
            decoration: InputDecoration(labelText: t('주소 (선택)')),
          ),
          TextField(
            controller: _audience,
            maxLength: 60,
            decoration: InputDecoration(labelText: t('규모 (선택, 예: 회원 3만명)')),
          ),
          TextField(
            controller: _note,
            maxLength: 300,
            decoration: InputDecoration(labelText: t('메모 (선택)')),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('취소'))),
      FilledButton(key: const Key('place-save'), onPressed: _save, child: Text(t('추가'))),
    ],
  );
}

/// The YouTube and Naver search keys that let "모이는 곳 찾기" find real
/// channels and cafes. Keys go in, but only whether each is on comes back.
/// Who signs outreach drafts. The server adds the signature and the opt-out
/// line to every draft, so they are always exact. Pops true when saved.
class SenderDialog extends StatefulWidget {
  const SenderDialog({super.key, required this.backend});

  final Backend backend;

  @override
  State<SenderDialog> createState() => _SenderDialogState();
}

class _SenderDialogState extends State<SenderDialog> {
  final _name = TextEditingController();
  final _role = TextEditingController();
  final _company = TextEditingController(text: 'JMB Corporation');
  final _email = TextEditingController(text: 'support@saenggak.app');
  bool _loaded = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    _company.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await widget.backend.outreachSender();
      if (!mounted) return;
      if (s != null) {
        _name.text = s.name;
        _role.text = s.role;
        _company.text = s.company;
        _email.text = s.email;
      }
      setState(() => (_loaded = true, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _role.text.trim().isEmpty || !_email.text.contains('@')) {
      toast(context, t('이름, 직함, 이메일을 모두 넣어 주세요.'));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.backend.saveOutreachSender(
        OutreachSender(
          name: _name.text.trim(),
          role: _role.text.trim(),
          company: _company.text.trim(),
          email: _email.text.trim(),
        ),
      );
      if (!mounted) return;
      toast(context, t('저장했어요.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        toast(context, failure(e));
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('보내는 사람')),
    content: SizedBox(
      width: 460,
      child: !_loaded
          ? LoadState(error: _error, onRetry: _load)
          : SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    t('홍보글 끝에 이 서명과 수신 거부 안내가 그대로 붙어요. 실제 사람 이름과 회신받을 수 있는 앱 도메인 주소가 있으면 스팸으로 덜 보여요.'),
                    style: SgText.meta,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('sender-name'),
                    controller: _name,
                    decoration: InputDecoration(labelText: t('이름')),
                  ),
                  TextField(
                    key: const Key('sender-role'),
                    controller: _role,
                    decoration: InputDecoration(labelText: t('직함'), hintText: t('예: 대표')),
                  ),
                  TextField(
                    key: const Key('sender-company'),
                    controller: _company,
                    decoration: InputDecoration(labelText: t('회사')),
                  ),
                  TextField(
                    key: const Key('sender-email'),
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(labelText: t('회신받을 이메일')),
                  ),
                ],
              ),
            ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(t('닫기'))),
      FilledButton(key: const Key('sender-save'), onPressed: _saving || !_loaded ? null : _save, child: Text(t('저장'))),
    ],
  );
}

class SearchKeysDialog extends StatefulWidget {
  const SearchKeysDialog({super.key, required this.backend});

  final Backend backend;

  @override
  State<SearchKeysDialog> createState() => _SearchKeysDialogState();
}

class _SearchKeysDialogState extends State<SearchKeysDialog> {
  final _youtube = TextEditingController();
  final _naverId = TextEditingController();
  final _naverSecret = TextEditingController();
  SearchKeys? _keys;
  String? _error;
  bool _saving = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _youtube.dispose();
    _naverId.dispose();
    _naverSecret.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final k = await widget.backend.searchKeys();
      if (mounted) setState(() => (_keys = k, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  Future<void> _save({String? youtube, String? naverId, String? naverSecret}) async {
    setState(() => _saving = true);
    try {
      final k = await widget.backend.saveSearchKeys(
        youtubeApiKey: youtube,
        naverClientId: naverId,
        naverClientSecret: naverSecret,
      );
      if (!mounted) return;
      _youtube.clear();
      _naverId.clear();
      _naverSecret.clear();
      setState(() => (_keys = k, _changed = true));
      toast(context, t('저장했어요.'));
    } catch (e) {
      if (mounted) toast(context, failure(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _badge(bool on) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: on ? SgColors.accent.withValues(alpha: 0.12) : SgColors.line,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(on ? t('켜짐') : t('꺼짐'), style: SgText.meta),
  );

  Widget _section({
    required String title,
    required bool on,
    required String how,
    required List<Widget> fields,
    required VoidCallback onSave,
    required VoidCallback onClear,
    required Key saveKey,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              title,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: SgColors.ink),
            ),
            const SizedBox(width: 8),
            _badge(on),
          ],
        ),
        const SizedBox(height: 6),
        Text(how, style: SgText.meta),
        ...fields,
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (on) TextButton(onPressed: _saving ? null : onClear, child: Text(t('끄기'))),
            const SizedBox(width: 8),
            FilledButton(key: saveKey, onPressed: _saving ? null : onSave, child: Text(t('저장'))),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final k = _keys;
    return AlertDialog(
      title: Text(t('검색 키')),
      content: SizedBox(
        width: 520,
        child: k == null
            ? LoadState(error: _error, onRetry: _load)
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      t('키를 넣으면 "모이는 곳 찾기"가 실제 유튜브 채널과 네이버 카페를 구독자·글 수와 함께 찾아요. 저장한 키는 다시 보이지 않아요.'),
                      style: SgText.meta,
                    ),
                    const SizedBox(height: 16),
                    _section(
                      title: 'YouTube',
                      on: k.youtube,
                      how: t(
                        'Google Cloud 콘솔 → API 및 서비스 → 라이브러리에서 YouTube Data API v3를 사용 설정하고, 사용자 인증 정보 → 사용자 인증 정보 만들기 → API 키를 만들어 붙여 넣으세요.',
                      ),
                      fields: [
                        TextField(
                          key: const Key('search-youtube'),
                          controller: _youtube,
                          decoration: InputDecoration(labelText: t('YouTube API 키')),
                        ),
                      ],
                      saveKey: const Key('search-youtube-save'),
                      onSave: () {
                        if (_youtube.text.trim().isEmpty) return;
                        _save(youtube: _youtube.text.trim());
                      },
                      onClear: () => _save(youtube: ''),
                    ),
                    _section(
                      title: t('네이버'),
                      on: k.naver,
                      how: t(
                        '네이버 클라우드 플랫폼 콘솔 → NAVER API HUB → Application 등록에서 NAVER 검색의 "카페"를 고르세요. 만든 뒤 [인증 정보]의 Client ID와 Client Secret을 붙여 넣으세요. (네이버 개발자센터 검색 키는 2026년 7월부터 새로 받을 수 없어요.)',
                      ),
                      fields: [
                        TextField(
                          key: const Key('search-naver-id'),
                          controller: _naverId,
                          decoration: InputDecoration(labelText: 'Client ID'),
                        ),
                        TextField(
                          key: const Key('search-naver-secret'),
                          controller: _naverSecret,
                          decoration: InputDecoration(labelText: 'Client Secret'),
                        ),
                      ],
                      saveKey: const Key('search-naver-save'),
                      onSave: () {
                        if (_naverId.text.trim().isEmpty || _naverSecret.text.trim().isEmpty) {
                          toast(context, t('Client ID와 Client Secret을 둘 다 넣어 주세요.'));
                          return;
                        }
                        _save(naverId: _naverId.text.trim(), naverSecret: _naverSecret.text.trim());
                      },
                      onClear: () => _save(naverId: '', naverSecret: ''),
                    ),
                  ],
                ),
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context, _changed), child: Text(t('닫기')))],
    );
  }
}
