import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/backend.dart' show ApiException;
import '../core/replace_url.dart';
import '../l10n/l10n.dart';
import '../models/video.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'connect_return.dart';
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
  'first-snow' => t('첫눈 오는 골목'),
  'desk-lamp' => t('책상 위 스탠드'),
  'dusk-sea' => t('노을 지는 바다'),
  'forest-light' => t('숲길 햇살'),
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
    final back = AdminScope.of(context).takeConnectReturn();
    if (back != null) {
      _finishConnect(back);
    } else if (_page == null && _error == null) {
      _load();
    }
  }

  /// Back from Google or TikTok: keeps the sign-in, then shows the accounts.
  Future<void> _finishConnect(ConnectReturn back) async {
    // A reload must not send the used code again.
    replaceUrl('/admin/');
    final name = videoChannelName(back.channel);
    String message;
    if (back.code == null || back.state == null) {
      message = t('{0} 연결을 취소했어요.', [name]);
    } else {
      try {
        final a = await AdminScope.of(context).backend
            .finishVideoConnect(back.channel, code: back.code!, state: back.state!);
        message = a.account == null ? t('{0} 계정을 연결했어요.', [name]) : t('{0} 계정을 연결했어요: {1}', [name, a.account!]);
      } catch (e) {
        message = connectFailure(e);
      }
    }
    if (!mounted) return;
    toast(context, message);
    await _load();
    if (mounted) _accounts();
  }

  Future<void> _accounts() async {
    await showVideoAccounts(context);
    if (mounted) _load();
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
              if (page != null) _AutoSummary(page: page, onEdit: () => _settings(page), onAccounts: _accounts),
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
  const _AutoSummary({required this.page, required this.onEdit, required this.onAccounts});

  final VideoPage page;
  final VoidCallback onEdit;
  final VoidCallback onAccounts;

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
        TextButton(key: const Key('video-accounts'), onPressed: onAccounts, child: Text(t('계정 연결'))),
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

  /// Approves for this moment; the server starts posting at once.
  Future<void> _publishNow() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('지금 올릴까요?')),
        content: Text(t('설정의 올릴 곳 중 연결된 계정에 바로 올려요. 몇 분 안에 올라가요.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('취소'))),
          FilledButton(
            key: const Key('video-publish-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('지금 올리기')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final channels = await AdminScope.of(context).backend.publishVideoNow(widget.video.id, caption: _captionText);
      if (!mounted) return;
      toast(context, t('올리는 중이에요: {0}. 몇 분 뒤 예약 탭에서 확인해 주세요.', [channels.map(videoChannelName).join(', ')]));
      await widget.onChanged();
    } catch (e) {
      if (mounted) {
        toast(
          context,
          e is ApiException && e.code == 'no_channel' ? t('올릴 곳에 연결된 계정이 없어요. 설정과 계정 연결을 확인해 주세요.') : failure(e),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _tiktokStatus() async {
    setState(() => _busy = true);
    try {
      final s = await AdminScope.of(context).backend.tiktokVideoStatus(widget.video.id);
      if (!mounted) return;
      toast(context, switch (s.status) {
        'SEND_TO_USER_INBOX' => t('틱톡: 알림을 보냈어요. 틱톡 앱 알림에서 눌러 게시해 주세요.'),
        'PUBLISH_COMPLETE' => t('틱톡: 게시까지 끝났어요.'),
        'FAILED' => t('틱톡: 처리에 실패했어요 ({0}).', [s.failReason ?? '이유 없음']),
        'PROCESSING_UPLOAD' || 'PROCESSING_DOWNLOAD' => t('틱톡: 아직 처리 중이에요. 잠시 뒤 다시 확인해 주세요.'),
        _ => t('틱톡 상태: {0}', [s.status]),
      });
    } catch (e) {
      if (mounted) toast(context, failure(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
            if (v.posted.containsKey('tiktok'))
              TextButton(
                key: const Key('video-tiktok-status'),
                onPressed: _busy ? null : _tiktokStatus,
                child: Text(t('틱톡 상태 확인')),
              ),
            if (review) ...[
              TextButton(key: const Key('video-skip'), onPressed: _busy ? null : _skip, child: Text(t('건너뛰기'))),
              TextButton(onPressed: _busy ? null : () => _mark('posted'), child: Text(t('직접 올렸어요'))),
              OutlinedButton(
                key: const Key('video-publish-now'),
                onPressed: _busy ? null : _publishNow,
                child: Text(t('지금 올리기')),
              ),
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
            if (v.status == 'approved' || v.status == 'failed')
              OutlinedButton(onPressed: _busy ? null : _publishNow, child: Text(t('지금 올리기'))),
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

/// Why a video account did not connect, in words an admin can act on.
String connectFailure(Object e) => switch (e is ApiException ? e.code : '') {
  'bad_state' => t('연결 요청이 만료됐어요. 15분 안에 마쳐 주세요. 다시 연결해 주세요.'),
  'no_refresh_token' => t('계정이 오래 쓸 수 있는 허가를 주지 않았어요. 다시 연결해 주세요.'),
  'exchange_failed' => t('구글이나 틱톡이 연결을 거절했어요. 앱 정보와 등록한 주소가 맞는지 확인해 주세요.'),
  'no_app' => t('먼저 앱 정보를 저장해 주세요.'),
  'bad_token' => t('이 토큰으로 올릴 수 있는 인스타그램 계정을 찾지 못했어요. 토큰을 다시 복사해 주세요.'),
  _ => failure(e),
};

/// YouTube and TikTok: save the app made in Google Cloud or TikTok for
/// Developers, then sign in as the account once. Nothing to copy by hand.
/// The account panel, from any console page (the card promo page opens it too).
Future<void> showVideoAccounts(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => AdminScope(console: AdminScope.of(context), child: const _AccountsDialog()),
);

class _AccountsDialog extends StatefulWidget {
  const _AccountsDialog();

  @override
  State<_AccountsDialog> createState() => _AccountsDialogState();
}

class _AccountsDialogState extends State<_AccountsDialog> {
  List<VideoAccount>? _list;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_list == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final l = await AdminScope.of(context).backend.videoAccounts();
      if (mounted) setState(() => (_list = l, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = failure(e));
    }
  }

  void _replace(VideoAccount a) =>
      setState(() => _list = [for (final x in _list ?? const <VideoAccount>[]) x.channel == a.channel ? a : x]);

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return AlertDialog(
      title: Text(t('SNS 계정 연결')),
      content: SizedBox(
        width: 520,
        child: list == null
            ? LoadState(error: _error, onRetry: _load)
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(t('앱 정보를 넣고 한 번 로그인하면 끝이에요. 스레드와 인스타그램은 글 카드와 영상 둘 다 여기 연결한 계정으로 올라가요.'), style: SgText.small),
                    for (final a in list) ...[
                      const SizedBox(height: 20),
                      _AccountBlock(key: ValueKey(a.channel), account: a, onChanged: _replace),
                    ],
                  ],
                ),
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(t('닫기')))],
    );
  }
}

class _AccountBlock extends StatefulWidget {
  const _AccountBlock({super.key, required this.account, required this.onChanged});

  final VideoAccount account;
  final ValueChanged<VideoAccount> onChanged;

  @override
  State<_AccountBlock> createState() => _AccountBlockState();
}

class _AccountBlockState extends State<_AccountBlock> {
  late final _id = TextEditingController(text: widget.account.clientId ?? '');
  final _secret = TextEditingController();
  final _token = TextEditingController();
  late bool _editing = !widget.account.hasApp;
  bool _busy = false;

  VideoAccount get a => widget.account;

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) toast(context, connectFailure(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveApp() => _run(() async {
    final id = _id.text.trim();
    final secret = _secret.text.trim();
    if (id.length < 8 || secret.length < 8) {
      toast(context, t('ID와 비밀 값을 둘 다 넣어 주세요.'));
      return;
    }
    final next = await AdminScope.of(context).backend.saveVideoApp(a.channel, clientId: id, clientSecret: secret);
    if (!mounted) return;
    _secret.clear();
    setState(() => _editing = false);
    widget.onChanged(next);
    toast(context, t('앱 정보를 저장했어요. 이제 연결하기를 눌러 주세요.'));
  });

  Future<void> _saveToken() => _run(() async {
    final token = _token.text.trim();
    if (token.length < 20) {
      toast(context, t('메타 앱 대시보드에서 만든 토큰을 붙여 넣어 주세요.'));
      return;
    }
    final next = await AdminScope.of(context).backend.saveInstagramToken(token);
    if (!mounted) return;
    _token.clear();
    widget.onChanged(next);
    toast(context, t('{0} 연결됨', [videoChannelName(a.channel)]));
  });

  Future<void> _connect() => _run(() async {
    final url = await AdminScope.of(context).backend.startVideoConnect(a.channel);
    // The same tab: Google, TikTok or Meta sends it back to /admin/connect/….
    await launchUrl(url, webOnlyWindowName: '_self');
  });

  Future<void> _disconnect() => _run(() async {
    final next = await AdminScope.of(context).backend.disconnectVideoAccount(a.channel);
    if (!mounted) return;
    widget.onChanged(next);
    toast(context, t('{0} 연결을 끊었어요.', [videoChannelName(a.channel)]));
  });

  @override
  Widget build(BuildContext context) {
    final status = a.connected
        ? t('연결됨')
        : a.hasApp
        ? t('로그인 필요')
        : t('앱 정보 필요');
    return Container(
      key: Key('video-account-${a.channel}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: SgColors.line),
        borderRadius: BorderRadius.circular(SgRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                videoChannelName(a.channel),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SgColors.ink),
              ),
              const SizedBox(width: 8),
              Tag(status, strong: a.connected),
            ],
          ),
          if (a.connected) ...[
            const SizedBox(height: 6),
            Text(a.account == null ? t('계정 이름은 읽지 못했어요.') : t('계정: {0}', [a.account!]), style: SgText.meta),
          ],
          const SizedBox(height: 10),
          Text(switch (a.channel) {
            'youtube' => t('구글 클라우드의 OAuth 클라이언트에 아래 주소를 "승인된 리디렉션 URI"로 넣어 주세요.'),
            'tiktok' => t('틱톡 개발자 앱의 Login Kit에 아래 주소를 Redirect URI로 넣어 주세요.'),
            'threads' => t('메타 앱의 Threads API 설정에 아래 주소를 "Redirect Callback URL"로 넣어 주세요.'),
            _ => t('메타 앱의 "Instagram 로그인으로 API 설정"에 아래 주소를 "OAuth 리디렉션 URI"로 넣어 주세요.'),
          }, style: SgText.small),
          Row(
            children: [
              Expanded(child: SelectableText(a.redirectUri, style: SgText.meta)),
              IconButton(
                tooltip: t('복사'),
                icon: const Icon(Icons.copy, size: 18),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: a.redirectUri));
                  if (context.mounted) toast(context, t('주소를 복사했어요.'));
                },
              ),
            ],
          ),
          if (_editing) ...[
            const SizedBox(height: 8),
            TextField(
              key: Key('video-app-id-${a.channel}'),
              controller: _id,
              decoration: InputDecoration(
                labelText: switch (a.channel) {
                  'youtube' => t('클라이언트 ID'),
                  'tiktok' => t('Client key'),
                  'threads' => t('Threads 앱 ID'),
                  _ => t('Instagram 앱 ID'),
                },
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: Key('video-app-secret-${a.channel}'),
              controller: _secret,
              obscureText: true,
              decoration: InputDecoration(
                labelText: switch (a.channel) {
                  'youtube' => t('클라이언트 보안 비밀번호'),
                  'tiktok' => t('Client secret'),
                  'threads' => t('Threads 앱 시크릿 코드'),
                  _ => t('Instagram 앱 시크릿 코드'),
                },
              ),
            ),
          ] else ...[
            const SizedBox(height: 4),
            Text(
              a.clientId == null ? t('앱: 없음 (서버 비밀 값으로 직접 연결됨)') : t('앱: {0}', [a.clientId!]),
              style: SgText.small,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 8),
          Text(switch (a.channel) {
            'youtube' => t('구글 감사를 받기 전에는 올린 영상이 비공개로 잠겨요.'),
            'tiktok' => t('틱톡 앱 심사 전에는 틱톡 앱의 초안함으로 들어가요. 거기서 게시를 눌러 주세요.'),
            _ => t('메타 앱에 역할(관리자·테스터)이 있는 우리 계정이면 앱 검수 없이 바로 올라가요. 토큰은 60일짜리이고 매주 자동으로 새로 받아요.'),
          }, style: SgText.small),
          if (a.channel == 'instagram') ...[
            const SizedBox(height: 12),
            Text(
              t(
                '새 메타 앱이라 "통합 로그인(Unified login)"만 보이면: 앱 대시보드의 Instagram API → "2. 액세스 토큰 생성"에서 만든 토큰을 아래에 붙여 넣으세요. 이 토큰은 만료되지 않아요.',
              ),
              style: SgText.small,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('video-token-instagram'),
                    controller: _token,
                    obscureText: true,
                    decoration: InputDecoration(labelText: t('액세스 토큰')),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const Key('video-token-save-instagram'),
                  onPressed: _busy ? null : _saveToken,
                  child: Text(t('토큰으로 연결')),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              if (_editing) ...[
                if (a.hasApp)
                  TextButton(onPressed: _busy ? null : () => setState(() => _editing = false), child: Text(t('취소'))),
                FilledButton(
                  key: Key('video-app-save-${a.channel}'),
                  onPressed: _busy ? null : _saveApp,
                  child: Text(t('앱 정보 저장')),
                ),
              ] else ...[
                TextButton(onPressed: _busy ? null : () => setState(() => _editing = true), child: Text(t('앱 정보 바꾸기'))),
                if (a.connected)
                  OutlinedButton(
                    key: Key('video-disconnect-${a.channel}'),
                    onPressed: _busy ? null : _disconnect,
                    child: Text(t('연결 끊기')),
                  ),
                FilledButton(
                  key: Key('video-connect-${a.channel}'),
                  onPressed: _busy ? null : _connect,
                  child: Text(a.connected ? t('다시 연결') : t('연결하기')),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
