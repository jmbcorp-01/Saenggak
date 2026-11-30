import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';
import '../models/video.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'console.dart';
import 'pages.dart' show PageList;

/// Promo videos: the hand-drawn scenes rendered each morning, with the
/// review's score. An admin approves, skips or posts them by hand; with
/// auto-posting turned on, a video that passes goes out on its own.

const _site = String.fromEnvironment('SITE_URL', defaultValue: 'https://saenggak.app');

String videoChannelName(String c) => switch (c) {
  'youtube' => t('유튜브 쇼츠'),
  'instagram' => t('인스타그램 릴스'),
  'tiktok' => t('틱톡'),
  'threads' => t('스레드'),
  _ => c,
};

String templateName(String s) => switch (s) {
  'dawn-window' => t('새벽 창가'),
  'rain-window' => t('비 오는 버스 창'),
  'paper-boats' => t('종이배'),
  'night-lights' => t('밤의 불빛'),
  _ => s,
};

String _partName(String p) => switch (p) {
  'hook' => t('첫인상'),
  'warmth' => t('따뜻함'),
  'clarity' => t('읽기 쉬움'),
  'brand' => t('생각다움'),
  'safety' => t('안전'),
  _ => p,
};

String _blockerName(String b) => switch (b) {
  'length' => t('길이'),
  'size' => t('화면 크기'),
  'audio' => t('소리 없음'),
  'file_size' => t('파일 크기'),
  'layout' => t('글자가 화면 밖'),
  'review' => t('검토 실패'),
  'safety' => t('안전 점수 낮음'),
  'readability' => t('읽기 어려움'),
  _ => b,
};

String _statusName(String s) => switch (s) {
  'rendered' => t('검토 대기'),
  'approved' => t('예약됨'),
  'failed' => t('올리지 못함'),
  'posted' => t('올라감'),
  'skipped' => t('건너뜀'),
  'expired' => t('기한 지남'),
  _ => s,
};

class VideosPage extends StatefulWidget {
  const VideosPage({super.key});

  @override
  State<VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends State<VideosPage> {
  String _tab = 'review';
  VideoPage? _page;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_page == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final p = await AdminScope.of(context).backend.promoVideos(_tab);
      if (mounted) setState(() => (_page = p, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  void _switch(String tab) {
    setState(() => (_tab = tab, _page = null, _error = null));
    _load();
  }

  Future<void> _settings(VideoPage page) async {
    final saved = await showDialog<VideoAutoSettings>(
      context: context,
      builder: (_) => _SettingsDialog(settings: page.settings, connected: page.channels),
    );
    if (saved == null || !mounted) return;
    try {
      await AdminScope.of(context).backend.saveVideoSettings(saved);
      if (!mounted) return;
      toast(context, saved.enabled ? t('자동 게시를 켰어요.') : t('자동 게시 설정을 저장했어요.'));
      _load();
    } catch (e) {
      if (mounted) toast(context, failure(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: t('홍보 영상'),
          subtitle: t('매일 아침 손그림 장면으로 만든 영상을 보고, 승인하거나 직접 올려요'),
          actions: [IconButton(tooltip: t('새로 고침'), onPressed: _load, icon: const Icon(Icons.refresh))],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 12),
          child: Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
                key: const Key('video-tabs'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'review', label: Text(t('검토 대기'))),
                  ButtonSegment(value: 'scheduled', label: Text(t('예약'))),
                  ButtonSegment(value: 'done', label: Text(t('지난 것'))),
                ],
                selected: {_tab},
                onSelectionChanged: (v) => _switch(v.first),
              ),
              if (page != null) _AutoSummary(page: page, onEdit: () => _settings(page)),
            ],
          ),
        ),
        Expanded(
          child: page == null
              ? LoadState(error: _error, onRetry: _load)
              : PageList(
                  onRefresh: _load,
                  children: [
                    if (page.items.isEmpty)
                      LoadState(empty: _tab == 'review' ? t('검토할 영상이 없어요. 매일 새벽 4시 30분에 새로 만들어요.') : t('여기에는 아직 없어요.')),
                    for (final v in page.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _VideoCard(key: ValueKey(v.id), video: v, onChanged: _load),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _AutoSummary extends StatelessWidget {
  const _AutoSummary({required this.page, required this.onEdit});

  final VideoPage page;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final s = page.settings;
    final connected = page.channels.isEmpty
        ? t('연결된 영상 계정 없음')
        : t('연결: {0}', [page.channels.map(videoChannelName).join(', ')]);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tag(s.enabled ? t('자동 게시 켜짐') : t('자동 게시 꺼짐'), strong: s.enabled),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            s.enabled ? '${t('{0}점 이상, 하루 {1}개', [s.threshold, s.perDay])} · $connected' : connected,
            style: SgText.small,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 4),
        TextButton(key: const Key('video-settings'), onPressed: onEdit, child: Text(t('설정'))),
      ],
    );
  }
}

class _VideoCard extends StatefulWidget {
  const _VideoCard({super.key, required this.video, required this.onChanged});

  final PromoVideo video;
  final Future<void> Function() onChanged;

  @override
  State<_VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<_VideoCard> {
  late final _caption = TextEditingController(text: widget.video.caption);
  bool _busy = false;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() step, String done) async {
    setState(() => _busy = true);
    try {
      await step();
      if (!mounted) return;
      toast(context, done);
      await widget.onChanged();
    } catch (e) {
      if (mounted) toast(context, failure(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _captionText => _caption.text.trim();

  Future<void> _approve({DateTime? at}) => _run(
    () => AdminScope.of(context).backend.decideVideo(widget.video.id, approve: true, caption: _captionText, at: at),
    at == null ? t('승인했어요. 오늘 밤 9시에 올라가요.') : t('승인했어요. {0}에 올라가요.', [stamp(at)]),
  );

  Future<void> _approveAt() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 14)),
      initialDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 21, minute: 0));
    if (time == null || !mounted) return;
    await _approve(at: DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _skip() =>
      _run(() => AdminScope.of(context).backend.decideVideo(widget.video.id, approve: false), t('건너뛰었어요.'));

  Future<void> _mark(String status) => _run(
    () => AdminScope.of(context).backend.markVideo(widget.video.id, status),
    status == 'posted' ? t('올린 것으로 표시했어요.') : t('검토 대기로 되돌렸어요.'),
  );

  Future<void> _copyCaption() async {
    await Clipboard.setData(ClipboardData(text: '$_captionText\n\n$_site/i/${widget.video.linkCode}'));
    if (mounted) toast(context, t('캡션과 링크를 복사했어요.'));
  }

  Future<void> _open() async {
    final url = widget.video.videoUrl;
    if (url != null) await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.video;
    final review = v.status == 'rendered';
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              templateName(v.template),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SgColors.ink),
            ),
            Tag(_statusName(v.status), strong: v.status == 'failed'),
            if (v.auto) Tag(t('점수로 자동 승인')),
            if (v.personaName != null) Text(t('대상: {0}', [v.personaName!]), style: SgText.small),
            Text(v.day, style: SgText.small),
          ],
        ),
        const SizedBox(height: 12),
        _Score(video: v),
        const SizedBox(height: 12),
        Text(t('영상 속 문장'), style: SgText.meta),
        const SizedBox(height: 4),
        for (final line in v.lines) Text(line, style: SgText.body),
        const SizedBox(height: 4),
        Text(t('오늘의 질문: {0}', [v.question]), style: SgText.small),
        const SizedBox(height: 12),
        if (review)
          TextField(
            key: const Key('video-caption'),
            controller: _caption,
            minLines: 2,
            maxLines: 5,
            maxLength: 600,
            decoration: InputDecoration(labelText: t('캡션'), helperText: t('올릴 때 이 영상만의 초대 링크가 끝에 붙어요.')),
          )
        else ...[
          Text(v.caption, style: SgText.small),
          const SizedBox(height: 6),
          if (v.scheduledFor != null) Text(t('예약 시각 {0}', [stamp(v.scheduledFor!)]), style: SgText.small),
          if (v.posted.isNotEmpty)
            Text(t('올린 곳: {0}', [v.posted.keys.map(videoChannelName).join(', ')]), style: SgText.small),
          if (v.error != null) Text(v.error!, style: TextStyle(fontSize: 13, color: SgColors.accentText)),
        ],
        Text(t('링크 {0} · 클릭 {1} · 가입 {2}', [v.linkCode, v.clicks, v.signups]), style: SgText.small),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.end,
          children: [
            if (v.videoUrl != null)
              TextButton.icon(onPressed: _open, icon: const Icon(Icons.play_circle_outline), label: Text(t('영상 열기'))),
            TextButton(onPressed: _copyCaption, child: Text(t('캡션 복사'))),
            if (review) ...[
              TextButton(key: const Key('video-skip'), onPressed: _busy ? null : _skip, child: Text(t('건너뛰기'))),
              TextButton(onPressed: _busy ? null : () => _mark('posted'), child: Text(t('직접 올렸어요'))),
              OutlinedButton(onPressed: _busy ? null : _approveAt, child: Text(t('시간 정해 승인'))),
              FilledButton(
                key: const Key('video-approve'),
                onPressed: _busy ? null : _approve,
                style: FilledButton.styleFrom(backgroundColor: SgColors.ink, foregroundColor: SgColors.onInk),
                child: Text(t('승인 (오늘 밤 9시)')),
              ),
            ],
            if (v.status == 'approved' || v.status == 'failed')
              TextButton(onPressed: _busy ? null : () => _mark('posted'), child: Text(t('직접 올렸어요'))),
            if (v.status == 'approved' || v.status == 'failed' || v.status == 'skipped')
              TextButton(
                key: const Key('video-back'),
                onPressed: _busy ? null : () => _mark('rendered'),
                child: Text(t('검토로 되돌리기')),
              ),
          ],
        ),
      ],
    );
    return Panel(
      child: LayoutBuilder(
        builder: (context, box) {
          final poster = _Poster(video: v);
          if (box.maxWidth < 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: poster),
                const SizedBox(height: 16),
                details,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              poster,
              const SizedBox(width: 20),
              Expanded(child: details),
            ],
          );
        },
      ),
    );
  }
}

/// The poster frame, 9:16; the words on a quiet card until there is one.
class _Poster extends StatelessWidget {
  const _Poster({required this.video});

  final PromoVideo video;

  @override
  Widget build(BuildContext context) {
    final url = video.posterUrl;
    final fallback = Container(
      color: SgColors.band,
      padding: const EdgeInsets.all(16),
      alignment: Alignment.center,
      child: Text(
        video.lines.join('\n'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, height: 1.6, color: SgColors.ink),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(SgRadius.md),
      child: SizedBox(
        width: 180,
        height: 320,
        child: url == null ? fallback : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}

class _Score extends StatelessWidget {
  const _Score({required this.video});

  final PromoVideo video;

  @override
  Widget build(BuildContext context) {
    final score = video.score;
    if (score == null) return Text(t('아직 점수가 없어요.'), style: SgText.small);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              t('{0}점', [score]),
              key: const Key('video-score'),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: SgColors.ink),
            ),
            const SizedBox(width: 8),
            Text(t('100점 만점'), style: SgText.small),
            const SizedBox(width: 12),
            for (final b in video.blockers) ...[Tag(_blockerName(b), strong: true), const SizedBox(width: 6)],
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (final e in video.parts.entries)
              SizedBox(
                width: 120,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_partName(e.key)} ${e.value}/10', style: SgText.small),
                    const SizedBox(height: 2),
                    LinearProgressIndicator(
                      value: e.value / 10,
                      minHeight: 4,
                      color: e.value >= 7 ? SgColors.ink : SgColors.accent,
                      backgroundColor: SgColors.band,
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (video.notes.isNotEmpty) ...[const SizedBox(height: 8), Text(video.notes, style: SgText.small)],
      ],
    );
  }
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({required this.settings, required this.connected});

  final VideoAutoSettings settings;
  final List<String> connected;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late var _s = widget.settings;

  Future<void> _save() async {
    if (_s.enabled && !widget.settings.enabled) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(t('자동 게시를 켤까요?')),
          content: Text(t('{0}점 이상이고 막는 문제가 없는 영상은 관리자가 보지 않아도 공식 계정에 올라가요. 하루 {1}개까지예요.', [_s.threshold, _s.perDay])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('취소'))),
            FilledButton(
              key: const Key('video-auto-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(t('켜기')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    if (mounted) Navigator.pop(context, _s);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(t('자동 게시')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              key: const Key('video-auto-switch'),
              contentPadding: EdgeInsets.zero,
              value: _s.enabled,
              onChanged: (v) => setState(() => _s = _s.copyWith(enabled: v)),
              title: Text(t('점수를 넘은 영상은 자동으로 올리기')),
              subtitle: Text(t('끄면 승인한 영상만 올라가요.'), style: SgText.small),
            ),
            const SizedBox(height: 8),
            Text(t('기준 점수 {0}점', [_s.threshold]), style: SgText.meta),
            Slider(
              value: _s.threshold.toDouble(),
              min: 50,
              max: 100,
              divisions: 50,
              label: '${_s.threshold}',
              onChanged: (v) => setState(() => _s = _s.copyWith(threshold: v.round())),
            ),
            Row(
              children: [
                Expanded(child: Text(t('하루 최대'), style: SgText.meta)),
                DropdownButton<int>(
                  value: _s.perDay,
                  items: [
                    for (var n = 1; n <= 5; n++) DropdownMenuItem(value: n, child: Text(t('{0}개', [n]))),
                  ],
                  onChanged: (v) => setState(() => _s = _s.copyWith(perDay: v)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(t('올릴 곳'), style: SgText.meta),
            for (final c in videoChannels)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _s.channels.contains(c),
                onChanged: (on) => setState(
                  () => _s = _s.copyWith(
                    channels: videoChannels.where((x) => x == c ? on == true : _s.channels.contains(x)).toList(),
                  ),
                ),
                title: Text(videoChannelName(c)),
                subtitle: widget.connected.contains(c) ? null : Text(t('아직 연결 안 됨'), style: SgText.small),
              ),
            if (_s.channels.contains('tiktok'))
              Text(t('틱톡은 앱 심사 전까지 초안으로만 들어가요. 틱톡 앱에서 마저 올려 주세요.'), style: SgText.small),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('취소'))),
        FilledButton(key: const Key('video-settings-save'), onPressed: _save, child: Text(t('저장'))),
      ],
    );
  }
}
