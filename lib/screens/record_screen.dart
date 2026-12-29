import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/recorder.dart';
import '../services/text.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'recording_screen.dart';

class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key});

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  final rec = RecorderService.instance;
  bool denied = false;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (rec.state != RecState.idle) return;
    if (!await rec.permission()) {
      setState(() => denied = true);
      return;
    }
    try {
      await rec.start();
      HapticFeedback.mediumImpact();
    } catch (e) {
      setState(() => error = '$e');
    }
  }

  Future<void> _stop() async {
    HapticFeedback.heavyImpact();
    final r = await rec.stop();
    if (!mounted || r == null) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RecordingScreen(rec: r)));
  }

  Future<bool> _confirmLeave() async {
    if (rec.state == RecState.idle) return true;
    final stop = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t.leaveRecording),
        content: Text(t.leaveRecordingBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t.stopSave)),
        ],
      ),
    );
    if (stop == true) await _stop();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.pop(context);
      },
      child: ListenableBuilder(
        listenable: rec,
        builder: (context, _) {
          final paused = rec.state == RecState.paused;
          final saving = rec.state == RecState.saving;
          final markers = rec.current?.markers ?? const [];
          return Scaffold(
            appBar: AppBar(
              leading: IconButton(
                key: const Key('record_close'),
                icon: const Icon(Icons.close_rounded),
                onPressed: () async {
                  if (await _confirmLeave() && context.mounted) Navigator.pop(context);
                },
              ),
              title: Text(paused ? t.pausedNow : t.recordingNow),
            ),
            body: denied
                ? _denied()
                : SafeArea(
                    child: Column(
                      children: [
                        if (rec.interrupted) _interruptBanner(),
                        const SizedBox(height: 18),
                        _RecDot(active: rec.state == RecState.recording),
                        const SizedBox(height: 8),
                        Text(
                          clock(rec.ms, tenths: true),
                          key: const Key('record_time'),
                          style: context.text.displayMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(height: 90, child: _Meter(levels: rec.levels)),
                        const SizedBox(height: 10),
                        Text(
                          t.lockNote,
                          textAlign: TextAlign.center,
                          style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            children: [
                              for (var i = markers.length - 1; i >= 0; i--)
                                ListTile(
                                  dense: true,
                                  leading: const Icon(Icons.flag_rounded, color: AppColors.brand),
                                  title: Text(t.markerN(i + 1)),
                                  trailing: Text(clock(markers[i].ms), style: context.text.labelLarge),
                                ),
                            ],
                          ),
                        ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(error!, style: const TextStyle(color: AppColors.danger)),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                          child: Row(
                            children: [
                              Expanded(
                                child: _RoundAction(
                                  key: const Key('record_marker'),
                                  icon: Icons.flag_outlined,
                                  label: t.addMarker,
                                  onTap: rec.current == null || saving
                                      ? null
                                      : () {
                                          HapticFeedback.selectionClick();
                                          rec.mark();
                                        },
                                ),
                              ),
                              Expanded(
                                child: _RoundAction(
                                  key: const Key('record_pause'),
                                  big: true,
                                  icon: paused ? Icons.mic_rounded : Icons.pause_rounded,
                                  label: paused ? t.resume : t.pause,
                                  color: AppColors.record,
                                  onTap: rec.current == null || saving
                                      ? null
                                      : () {
                                          HapticFeedback.mediumImpact();
                                          paused ? rec.resume() : rec.pause();
                                        },
                                ),
                              ),
                              Expanded(
                                child: _RoundAction(
                                  key: const Key('record_stop'),
                                  icon: saving ? Icons.hourglass_top_rounded : Icons.stop_rounded,
                                  label: saving ? t.saving : t.stopSave,
                                  onTap: rec.current == null || saving ? null : _stop,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }

  Widget _interruptBanner() => Container(
    key: const Key('record_interrupted'),
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.warning.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.phone_in_talk_rounded, color: Color(0xFFB36B00)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.interruptedTitle, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(t.interruptedBody, style: context.text.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _denied() => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.mic_off_rounded, size: 56, color: AppColors.danger),
        const SizedBox(height: 16),
        Text(t.micDenied, textAlign: TextAlign.center, style: context.text.titleMedium),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => const MethodChannel('voxlace/media').invokeMethod('openSettings'),
          child: Text(t.openSettings),
        ),
      ],
    ),
  );
}

class _RecDot extends StatefulWidget {
  const _RecDot({required this.active});
  final bool active;

  @override
  State<_RecDot> createState() => _RecDotState();
}

class _RecDotState extends State<_RecDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: widget.active ? Tween(begin: 0.35, end: 1.0).animate(_c) : const AlwaysStoppedAnimation(0.35),
    child: Container(
      width: 14,
      height: 14,
      decoration: const BoxDecoration(color: AppColors.record, shape: BoxShape.circle),
    ),
  );
}

class _Meter extends StatelessWidget {
  const _Meter({required this.levels});
  final List<double> levels;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.infinite, painter: _MeterPainter(List.of(levels), context.colors.primary));
}

class _MeterPainter extends CustomPainter {
  _MeterPainter(this.levels, this.color);
  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 60;
    final w = size.width / n;
    final p = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w * 0.55;
    final data = levels.length > n ? levels.sublist(levels.length - n) : levels;
    for (var i = 0; i < n; i++) {
      final idx = i - (n - data.length);
      final v = idx >= 0 ? data[idx] : 0.03;
      final h = (size.height * v).clamp(3.0, size.height);
      final x = w * i + w / 2;
      p.color = color.withValues(alpha: idx >= 0 ? 0.85 : 0.2);
      canvas.drawLine(Offset(x, size.height / 2 - h / 2), Offset(x, size.height / 2 + h / 2), p);
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) => true;
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({super.key, required this.icon, required this.label, this.onTap, this.big = false, this.color});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool big;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final size = big ? 84.0 : 64.0;
    final c = color ?? context.colors.primary;
    return Pressable(
      onTap: onTap,
      haptic: false,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Column(
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: big ? c : c.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                boxShadow: big ? [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 18)] : null,
              ),
              child: Icon(icon, size: big ? 40 : 30, color: big ? Colors.white : c),
            ),
            const SizedBox(height: 8),
            Text(label, textAlign: TextAlign.center, style: context.text.labelLarge, maxLines: 2),
          ],
        ),
      ),
    );
  }
}
