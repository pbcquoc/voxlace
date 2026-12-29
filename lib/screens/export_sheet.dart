import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n.dart';
import '../models/recording.dart';
import '../services/export.dart';
import '../services/library.dart';
import '../services/purchase_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'paywall_screen.dart';

/// Export choices for one recording. Text and clips need Pro unless it's a sample or the free recording.
class ExportSheet extends StatelessWidget {
  const ExportSheet({super.key, required this.rec, required this.onSelectRange});
  final Recording rec;
  final VoidCallback onSelectRange;

  /// UI tests: files are written here instead of opening the share sheet.
  static String? testOutDir;

  /// Last files produced (tests check them).
  static List<File> lastFiles = [];

  static Future<void> show(BuildContext context, Recording rec, {required VoidCallback onSelectRange}) =>
      showModalBottomSheet(
        context: context,
        showDragHandle: true,
        builder: (_) => ExportSheet(rec: rec, onSelectRange: onSelectRange),
      );

  static bool _allowed(Recording r) => PurchaseService.instance.isPro || r.source == Source.sample || r.free;

  static Future<bool> _gate(BuildContext context, Recording r) async {
    if (_allowed(r)) return true;
    await PaywallScreen.show(context, reason: t.freeExportLocked);
    return PurchaseService.instance.isPro;
  }

  static Future<void> share(BuildContext context, List<File> files, {String? subject}) async {
    lastFiles = files;
    HapticFeedback.mediumImpact();
    if (testOutDir != null) {
      for (final f in files) {
        await f.copy('$testOutDir/${f.uri.pathSegments.last}');
      }
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final f in files) XFile(f.path)],
        subject: subject,
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  static Future<void> shareClip(BuildContext context, Recording rec, int from, int to) async {
    final files = await _busy(context, () => Exporter.clip(rec, from, to));
    if (files != null && context.mounted) await share(context, files, subject: rec.title);
  }

  static Future<T?> _busy<T>(BuildContext context, Future<T> Function() job) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 18),
              Expanded(child: Text(t.preparing)),
            ],
          ),
        ),
      ),
    );
    try {
      return await job();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${t.somethingWrong}: $e')));
      }
      return null;
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = rec.txState == TxState.done;
    final locked = !_allowed(rec);
    Future<void> text(ExportKind k) async {
      final nav = Navigator.of(context);
      final outer = nav.context;
      nav.pop();
      if (!await _gate(outer, rec) || !outer.mounted) return;
      final f = await _busy(outer, () => Exporter.transcript(rec, k));
      if (f != null && outer.mounted) await share(outer, [f], subject: rec.title);
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.exportTitle, style: context.text.titleLarge, textAlign: TextAlign.center),
            if (!done) ...[
              const SizedBox(height: 6),
              Text(
                t.needTranscript,
                textAlign: TextAlign.center,
                style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 12),
            _Option(
              key: const Key('export_txt'),
              icon: Icons.description_outlined,
              title: t.exportTxt,
              note: t.exportTxtNote,
              locked: locked,
              onTap: done ? () => text(ExportKind.txt) : null,
            ),
            _Option(
              key: const Key('export_srt'),
              icon: Icons.subtitles_outlined,
              title: t.exportSrt,
              note: t.exportSrtNote,
              locked: locked,
              onTap: done ? () => text(ExportKind.srt) : null,
            ),
            _Option(
              key: const Key('export_clip'),
              icon: Icons.content_cut_rounded,
              title: t.exportClip,
              note: t.exportClipNote,
              locked: locked,
              onTap: done
                  ? () {
                      Navigator.pop(context);
                      onSelectRange();
                    }
                  : null,
            ),
            _Option(
              key: const Key('export_audio'),
              icon: Icons.audio_file_outlined,
              title: t.exportAudio,
              note: t.exportAudioNote,
              onTap: () {
                final outer = Navigator.of(context).context;
                Navigator.pop(context);
                share(outer, [File(Library.instance.audioPath(rec))], subject: rec.title);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.icon,
    required this.title,
    required this.note,
    this.onTap,
    this.locked = false,
  });
  final IconData icon;
  final String title;
  final String note;
  final VoidCallback? onTap;
  final bool locked;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: AppColors.brand, size: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  Text(note, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
                ],
              ),
            ),
            if (locked) const ProBadge(),
          ],
        ),
      ),
    ),
  );
}
