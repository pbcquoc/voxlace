import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models/recording.dart';
import '../services/languages.dart';
import '../services/packs.dart';
import 'language_sheet.dart';
import '../services/export.dart';
import '../services/library.dart';
import '../services/media.dart';
import '../services/purchase_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'export_sheet.dart';
import 'paywall_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool busy = false;

  Future<void> _backup() async {
    setState(() => busy = true);
    try {
      final f = await Exporter.backup();
      if (!mounted) return;
      if (ExportSheet.testOutDir != null) {
        await f.copy('${ExportSheet.testOutDir}/${f.uri.pathSegments.last}');
        ExportSheet.lastFiles = [f];
      } else if (await Media.saveToFiles(f.path) && mounted) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.backupSaved)));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${t.somethingWrong}: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _restore() async {
    final f = await Media.pickFile(['zip']);
    if (f == null) return;
    await restoreFrom(f.path);
  }

  Future<void> restoreFrom(String path) async {
    setState(() => busy = true);
    try {
      final n = await Exporter.restore(path);
      HapticFeedback.mediumImpact();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.restored(n))));
    } on FormatException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.notBackup)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${t.somethingWrong}: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final iap = PurchaseService.instance;
    return ListenableBuilder(
      listenable: iap,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(t.settings)),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            if (!iap.isPro)
              AppCard(
                key: const Key('settings_pro'),
                onTap: () => PaywallScreen.show(context),
                child: Row(
                  children: [
                    const ProBadge(),
                    const SizedBox(width: 12),
                    Expanded(child: Text(t.freeTrialNote, style: context.text.bodyMedium)),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
              )
            else
              AppCard(
                child: Row(
                  children: [
                    const Icon(Icons.verified_rounded, color: AppColors.success),
                    const SizedBox(width: 12),
                    Expanded(child: Text(t.proActive, style: context.text.titleSmall)),
                  ],
                ),
              ),
            _header(t.modelSection),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.memory_rounded, color: AppColors.brand),
                      const SizedBox(width: 10),
                      Expanded(child: Text(t.modelName, style: context.text.titleSmall)),
                      const Icon(Icons.airplanemode_active_rounded, size: 18, color: AppColors.success),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(t.modelInfo, key: const Key('settings_model'), style: context.text.bodySmall),
                  const SizedBox(height: 2),
                  Text(t.modelLangs, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                key: const Key('settings_langs'),
                leading: const Icon(Icons.language_rounded),
                title: Text(t.langsDownloaded),
                subtitle: ListenableBuilder(
                  listenable: Packs.instance,
                  builder: (context, _) {
                    final packs = Packs.instance;
                    final d = packs.downloaded();
                    final busy = [
                      for (final id in packs.progress.keys)
                        if (packs.downloading(id)) id,
                    ];
                    final bytes = d.fold<int>(0, (a, b) => a + b.bytes);
                    final base = d.isEmpty ? t.noneDownloaded : '${d.length} · ${fmtBytes(bytes)}';
                    if (busy.isEmpty) return Text(base);
                    final pct = ((packs.progress[busy.first] ?? 0) * 100).floor();
                    return Text('$base · ${t.downloadingLang(pct)}');
                  },
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  builder: (_) => const _DownloadedLangs(),
                ),
              ),
            ),
            _header(t.backupSection),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    key: const Key('settings_backup'),
                    leading: const Icon(Icons.save_alt_rounded),
                    title: Text(t.backup),
                    subtitle: Text(t.backupNote),
                    trailing: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator()) : null,
                    onTap: busy ? null : _backup,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('settings_restore'),
                    leading: const Icon(Icons.settings_backup_restore_rounded),
                    title: Text(t.restoreBackup),
                    subtitle: Text(t.restoreBackupNote),
                    onTap: busy ? null : _restore,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.auto_awesome_outlined),
                    title: Text(t.restoreSamples),
                    onTap: () => Library.instance.reinstallSamples(),
                  ),
                ],
              ),
            ),
            _header(t.purchaseSection),
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                key: const Key('settings_restore_purchase'),
                leading: const Icon(Icons.restore_rounded),
                title: Text(t.restorePurchases),
                trailing: iap.busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator()) : null,
                onTap: iap.busy ? null : iap.restore,
              ),
            ),
            _header(t.aboutSection),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.privacy_tip_outlined),
                    title: Text(t.privacy),
                    subtitle: const Text('pbcquoc.github.io/voxlace/privacy.html'),
                    onTap: () => _open('https://pbcquoc.github.io/voxlace/privacy.html'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('settings_support'),
                    leading: const Icon(Icons.help_outline_rounded),
                    title: Text(t.support),
                    subtitle: const Text('pbcquoc.github.io/voxlace'),
                    onTap: () => _open('https://pbcquoc.github.io/voxlace/'),
                  ),
                  const Divider(height: 1),
                  // Where to get the source and licence (GPL-3.0, required by the speech engine). Same text in every language.
                  ListTile(
                    key: const Key('settings_source'),
                    leading: const Icon(Icons.code_rounded),
                    title: const Text('GPL-3.0'),
                    subtitle: const Text('github.com/pbcquoc/voxlace'),
                    onTap: () => _open('https://github.com/pbcquoc/voxlace'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _open(String url) => const MethodChannel('voxlace/media').invokeMethod('openUrl', {'url': url});

  Widget _header(String s) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
    child: Text(s.toUpperCase(), style: context.text.labelMedium?.copyWith(letterSpacing: 0.8)),
  );
}

class _DownloadedLangs extends StatelessWidget {
  const _DownloadedLangs();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Packs.instance,
    builder: (context, _) {
      final packs = Packs.instance;
      final d = packs.downloaded();
      final busy = [
        for (final id in packs.progress.keys)
          if (packs.downloading(id)) id,
      ];
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(t.langsDownloaded, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              ),
              for (final id in busy)
                ListTile(
                  key: Key('langpack_busy_$id'),
                  title: Text(
                    (packsLangs[id] ?? []).map((c) => langLabel(TxLang(c))).join(', '),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(value: packs.progress[id], minHeight: 6),
                    ),
                  ),
                  trailing: TextButton(onPressed: () => packs.cancel(id), child: Text(t.cancel)),
                ),
              if (d.isEmpty && busy.isEmpty)
                Padding(padding: const EdgeInsets.all(12), child: Text(t.noLangsDownloaded))
              else
                for (final p in d)
                  ListTile(
                    key: Key('langpack_${p.pack}'),
                    title: Text(
                      (packsLangs[p.pack] ?? []).map((c) => langLabel(TxLang(c))).join(', '),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(fmtBytes(p.bytes)),
                    trailing: IconButton(
                      key: Key('langpack_delete_${p.pack}'),
                      icon: const Icon(Icons.delete_outline_rounded),
                      tooltip: t.delete,
                      onPressed: () async {
                        final names = (packsLangs[p.pack] ?? []).map((c) => langLabel(TxLang(c))).join(', ');
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: Text(t.deleteLangTitle(names)),
                            content: Text(t.deleteLangBody),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t.cancel)),
                              FilledButton(
                                key: const Key('langpack_delete_ok'),
                                onPressed: () => Navigator.pop(c, true),
                                child: Text(t.delete),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) await Packs.instance.delete(p.pack);
                      },
                    ),
                  ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: OutlinedButton.icon(
                  key: const Key('langpack_add'),
                  onPressed: () => showDownloadLanguagesSheet(context),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(t.addLangs),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text(
                  t.addLangsNote,
                  style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
