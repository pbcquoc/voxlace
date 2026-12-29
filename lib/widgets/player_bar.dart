import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models/recording.dart';
import '../services/player.dart';
import '../services/text.dart';
import '../theme.dart';

/// Scrubber + transport for the open recording. Markers show as ticks on the track.
class PlayerBar extends StatefulWidget {
  const PlayerBar({super.key, this.markers = const []});
  final List<Marker> markers;

  @override
  State<PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends State<PlayerBar> {
  final p = PlayerService.instance;
  double? _drag;

  @override
  Widget build(BuildContext context) {
    // Media controls and the timeline never mirror, even in right-to-left languages (Material/HIG guidance);
    // the marker ticks are also placed from the left.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ListenableBuilder(
        listenable: p,
        builder: (context, _) {
          final dur = p.duration <= 0 ? 1 : p.duration;
          final pos = _drag ?? p.ms.toDouble();
          return Container(
            decoration: BoxDecoration(
              color: context.cardColor,
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, -4)),
              ],
            ),
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 34,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          left: 24,
                          right: 24,
                          child: LayoutBuilder(
                            builder: (context, c) => Stack(
                              children: [
                                for (final m in widget.markers)
                                  Positioned(
                                    left: c.maxWidth * (m.ms / dur).clamp(0.0, 1.0) - 1,
                                    top: 6,
                                    bottom: 6,
                                    child: Container(width: 2, color: AppColors.brand.withValues(alpha: 0.5)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Slider(
                          key: const Key('player_slider'),
                          value: pos.clamp(0, dur.toDouble()),
                          max: dur.toDouble(),
                          onChanged: (v) => setState(() => _drag = v),
                          onChangeEnd: (v) {
                            setState(() => _drag = null);
                            p.seek(v.round());
                          },
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        Text(clock(pos.round()), key: const Key('player_pos'), style: _mono(context)),
                        const Spacer(),
                        Text(clock(p.duration), style: _mono(context)),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        SizedBox(
                          width: 72,
                          child: TextButton(
                            key: const Key('player_speed'),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              final i = PlayerService.rates.indexOf(p.rate);
                              p.setRate(PlayerService.rates[(i + 1) % PlayerService.rates.length]);
                            },
                            child: Text(
                              '${p.rate.toString().replaceAll(RegExp(r'\.0$'), '')}×',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                              semanticsLabel: '${t.speed} ${p.rate}',
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('player_back'),
                          tooltip: t.back10,
                          iconSize: 32,
                          onPressed: () => p.skip(-10000),
                          icon: const Icon(Icons.replay_10_rounded),
                        ),
                        SizedBox(
                          width: 64,
                          height: 64,
                          child: IconButton.filled(
                            key: const Key('player_play'),
                            tooltip: p.playing ? t.pausePlay : t.play,
                            iconSize: 38,
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              p.toggle();
                            },
                            icon: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                          ),
                        ),
                        IconButton(
                          key: const Key('player_fwd'),
                          tooltip: t.fwd10,
                          iconSize: 32,
                          onPressed: () => p.skip(10000),
                          icon: const Icon(Icons.forward_10_rounded),
                        ),
                        const SizedBox(width: 72),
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

  TextStyle? _mono(BuildContext c) => c.text.labelMedium?.copyWith(
    fontFeatures: const [FontFeature.tabularFigures()],
    color: c.colors.onSurfaceVariant,
  );
}
