import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flashshare/files/app_file.dart';
import 'package:flashshare/logs/log_store.dart';
import 'package:flashshare/models.dart';
import 'package:flashshare/platform/desktop_integration.dart';
import 'package:flashshare/share/share_handler.dart';
import 'package:flashshare/storage/history_store.dart';
import 'package:flashshare/ui/brand_logo.dart';
import 'package:flashshare/ui/clipboard.dart';
import 'package:flashshare/ui/confirm_dialog.dart';
import 'package:flashshare/ui/history_screen.dart';
import 'package:flashshare/ui/logs_screen.dart';
import 'package:flashshare/ui/multi_file_dialog.dart';
import 'package:flashshare/ui/qr_dialog.dart';
import 'package:flashshare/ui/settings_store.dart';
import 'package:flashshare/ui/settings_tab.dart';
import 'package:flashshare/ui/share_card.dart';
import 'package:flashshare/ui/share_options_sheet.dart';
import 'package:flashshare/ui/theme.dart';
import 'package:flashshare/ui/toast.dart';
import 'package:flashshare/ui/upload_tile.dart';
import 'package:flashshare/upload/background_service.dart';
import 'package:flashshare/upload/upload_engine.dart';

/// The app shell: one Scaffold, three tabs (Send / History / Settings), a
/// header that follows the tab, and every user action mirrored into the log.
class HomePage extends StatefulWidget {
  final HistoryStore store;
  final SettingsStore settings;
  final UploadEngine engine;
  final LogStore logs;
  final void Function(ThemeMode mode) onThemeMode;
  final List<String> initialUploadPaths;
  const HomePage({
    super.key,
    required this.store,
    required this.settings,
    required this.engine,
    required this.logs,
    required this.onThemeMode,
    this.initialUploadPaths = const [],
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _send = 0;
  static const _history = 1;
  static const _settings = 2;

  int _tab = _send;
  final List<UploadProgress> _active = [];
  List<HistoryEntry> _historyEntries = [];
  late final ShareHandler _share;
  StreamSubscription<UploadProgress>? _progressSub;
  Future<void> _autoQueue = Future.value();

  @override
  void initState() {
    super.initState();
    _historyEntries = widget.store.getAll();
    _progressSub = widget.engine.progress.listen(_onProgress);
    _share = ShareHandler((files) {
      AppLog.info(
        'Incoming share of ${files.length} file(s) from another app',
        source: 'share',
      );
      _queueAppFiles(files);
    });
    _share.init();
    setDesktopUploadHandler(_queueUploadPaths);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bootstrapPlatformUploads();
    });
    AppLog.debug(
      'Shell ready with ${_historyEntries.length} history entries',
      source: 'ui.shell',
    );
  }

  @override
  void dispose() {
    setDesktopUploadHandler(null);
    _progressSub?.cancel();
    _share.dispose();
    super.dispose();
  }

  Future<void> _bootstrapPlatformUploads() async {
    final paths = <String>[...widget.initialUploadPaths];
    try {
      paths.addAll(await takeDesktopPendingUploads());
    } catch (e) {
      AppLog.warning('Desktop pending uploads failed: $e', source: 'desktop');
    }
    if (paths.isNotEmpty) _queueUploadPaths(paths);
  }

  void _queueUploadPaths(List<String> paths) {
    final files = <AppFile>[];
    for (final path in paths) {
      if (fileExists(path)) files.add(fileFromPath(path));
    }
    if (files.length != paths.length) {
      AppLog.warning(
        '${paths.length - files.length} desktop upload path(s) were missing and skipped',
        source: 'desktop',
      );
    }
    _queueAppFiles(files);
  }

  void _queueAppFiles(List<AppFile> files) {
    if (files.isEmpty) return;
    _autoQueue = _autoQueue.then((_) => _autoUpload(files));
  }

  /// Uploads files handed over by the OS (share sheet / context menu) without
  /// asking for options, then copies the resulting link(s) to the clipboard.
  Future<void> _autoUpload(List<AppFile> files) async {
    if (!mounted) return;
    setState(() => _tab = _send);
    AppLog.info(
      'Auto-uploading ${files.length} file(s) from OS integration',
      source: 'upload',
    );
    try {
      await startUploadService();
      final before = widget.store.getAll().map((e) => e.id).toSet();
      await widget.engine.enqueue(
        files,
        UploadMode.separate,
        options: const ShareOptions(),
      );
      if (!mounted) return;
      final all = widget.store.getAll();
      final added = all.where((e) => !before.contains(e.id)).toList();
      setState(() => _historyEntries = all);
      if (added.isEmpty) {
        showToast(context, 'Upload failed — check the Event log');
        return;
      }
      final links = added.map((e) => e.url).toList();
      final ok = await copyTextToClipboard(
        context,
        links.join('\n'),
        successMessage: links.length == 1
            ? 'Uploaded — link copied'
            : 'Uploaded ${links.length} files — links copied',
      );
      if (!ok && mounted) showToast(context, 'Uploaded: ${links.first}');
    } catch (e, st) {
      AppLog.error('Auto-upload failed: $e', stack: st, source: 'upload');
      if (mounted) showToast(context, 'Upload failed: $e');
    }
  }

  /// Every upload state change is mirrored to the log — this is the trail you
  /// read afterwards when "the upload just sat there".
  void _onProgress(UploadProgress p) {
    if (!mounted) return;
    switch (p.state) {
      case UploadState.error:
        AppLog.error(
          'Upload "${p.filename}" errored: ${p.error}',
          source: 'upload',
        );
      case UploadState.done:
        AppLog.info('Upload "${p.filename}" finished', source: 'upload');
      case UploadState.cancelled:
        AppLog.warning('Upload "${p.filename}" cancelled', source: 'upload');
      case UploadState.queued:
      case UploadState.uploading:
      case UploadState.confirming:
        break; // byte-by-byte progress would drown the log.
    }
    setState(() {
      _active.removeWhere((a) => a.key == p.key);
      if (p.state != UploadState.done) {
        _active.add(p);
      } else {
        _historyEntries = widget.store.getAll();
      }
    });
  }

  Future<void> _pick() async {
    AppLog.debug('File picker opened', source: 'ui.send');
    List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles();
    } catch (e, st) {
      AppLog.error('File picker failed: $e', stack: st, source: 'picker');
      if (mounted) showToast(context, 'Could not open the file picker: $e');
      return;
    }
    if (picked.isEmpty) {
      AppLog.debug('File picker cancelled', source: 'ui.send');
      return;
    }
    final files = <AppFile>[];
    for (final pf in picked) {
      final path = pf.path;
      if (path != null && path.isNotEmpty) {
        files.add(fileFromPath(path));
        continue;
      }
      try {
        files.add(BytesFile(pf.name, await pf.readAsBytes()));
      } catch (e) {
        AppLog.warning(
          'Could not read picked entry ${pf.name}: $e',
          source: 'picker',
        );
      }
    }
    AppLog.info(
      'Picked ${files.length} of ${picked.length} entries',
      source: 'picker',
    );
    if (files.length != picked.length) {
      AppLog.warning(
        '${picked.length - files.length} picked entr(ies) had no readable path or bytes and were dropped',
        source: 'picker',
      );
    }
    if (files.isNotEmpty) await _receive(files);
  }

  Future<void> _receive(List<AppFile> files) async {
    UploadMode mode = UploadMode.separate;
    if (files.length > 1) {
      final picked = await MultiFileDialog.show(context, files.length);
      if (picked == null) {
        AppLog.debug(
          'Multi-file mode dialog cancelled — nothing uploaded',
          source: 'ui.send',
        );
        return;
      }
      mode = picked;
      AppLog.debug('Upload mode chosen: ${mode.name}', source: 'ui.send');
      if (!mounted) return;
    }
    // Options come before uploading: cancelling here cancels the whole share.
    final options = await ShareOptionsSheet.show(
      context,
      fileCount: files.length,
    );
    if (options == null) {
      AppLog.debug(
        'Share options cancelled — nothing uploaded',
        source: 'ui.send',
      );
      return;
    }
    try {
      await startUploadService();
      await widget.engine.enqueue(files, mode, options: options);
      AppLog.info(
        'Enqueued ${files.length} file(s) as ${mode.name}${options.isEmpty ? '' : ' with options'}',
        source: 'upload',
      );
      if (mounted && _tab != _send) setState(() => _tab = _send);
    } catch (e, st) {
      AppLog.error('Enqueue failed: $e', stack: st, source: 'upload');
      if (mounted) showToast(context, 'Upload failed: $e');
    }
  }

  Future<void> _delete(HistoryEntry e) async {
    AppLog.debug('Delete requested for ${e.id}', source: 'ui.history');
    final confirmed = await ConfirmDialog.show(
      context,
      title: 'Delete share?',
      message: e.kind == 'collection'
          ? 'This deletes the collection and ALL its files. Anyone with the link loses access.'
          : '"${e.filename}" will be deleted immediately and its link stops working.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed) {
      AppLog.debug('Delete cancelled for ${e.id}', source: 'ui.history');
      return;
    }
    try {
      if (e.kind == 'collection') {
        await widget.engine.client.deleteCollection(e.id, e.ownerToken);
      } else {
        await widget.engine.client.deleteFile(e.id, e.ownerToken);
      }
      await widget.store.remove(e.id);
      AppLog.info(
        'Deleted ${e.kind} ${e.id} ("${e.filename}")',
        source: 'history',
      );
      if (mounted) setState(() => _historyEntries = widget.store.getAll());
    } catch (err, st) {
      AppLog.error(
        'Delete failed for ${e.id}: $err',
        stack: st,
        source: 'history',
      );
      if (mounted) showToast(context, 'Delete failed: $err');
    }
  }

  Future<void> _editOptions(HistoryEntry e) async {
    final options = await ShareOptionsSheet.show(
      context,
      fileCount: 1,
      editing: e,
    );
    if (options == null) {
      AppLog.debug(
        'Share options edit cancelled for ${e.id}',
        source: 'ui.history',
      );
      return;
    }
    try {
      await widget.engine.applyOptions(e, options);
      AppLog.info('Share options applied to ${e.id}', source: 'history');
      if (mounted) {
        setState(() => _historyEntries = widget.store.getAll());
        showToast(context, 'Options applied');
      }
    } catch (err, st) {
      AppLog.error(
        'Applying options to ${e.id} failed: $err',
        stack: st,
        source: 'history',
      );
      if (mounted) showToast(context, 'Failed to apply: $err');
    }
  }

  Future<void> _copy(HistoryEntry e) async {
    final ok = await copyTextToClipboard(
      context,
      e.url,
      successMessage: 'Link copied',
    );
    if (ok) AppLog.debug('Link copied for ${e.id}', source: 'ui.history');
  }

  Future<void> _shareUrl(HistoryEntry e) async {
    AppLog.debug(
      'Sharing link for ${e.id} through the OS sheet',
      source: 'ui.history',
    );
    try {
      await SharePlus.instance.share(
        ShareParams(text: e.url, subject: e.filename),
      );
      AppLog.debug('OS share sheet returned for ${e.id}', source: 'ui.history');
    } catch (err, st) {
      AppLog.error(
        'OS share failed for ${e.id}: $err',
        stack: st,
        source: 'share',
      );
      // Desktop browsers without navigator.share still get a useful fallback.
      if (mounted) {
        await copyTextToClipboard(
          context,
          e.url,
          successMessage: 'Share unavailable — link copied',
        );
      }
    }
  }

  void _showQr(HistoryEntry e) {
    AppLog.debug('QR opened for ${e.id}', source: 'ui.history');
    QrDialog.show(context, url: e.url, filename: e.filename);
  }

  void _openLogs() {
    AppLog.debug('Event log opened', source: 'ui.logs');
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => LogsScreen(store: widget.logs)));
  }

  void _goTo(int tab) {
    if (tab == _tab) return;
    AppLog.debug('Tab → ${_tabName(tab)}', source: 'ui.shell');
    setState(() => _tab = tab);
  }

  static String _tabName(int tab) => switch (tab) {
    _send => 'send',
    _history => 'history',
    _settings => 'settings',
    _ => 'unknown',
  };

  List<Widget> _tabs() => [
    _SendTab(
      active: _active,
      recent: _historyEntries.take(3).toList(),
      totalShares: _historyEntries.length,
      onPick: _pick,
      onCancel: widget.engine.cancel,
      onOpenHistory: () => _goTo(_history),
      onCopy: _copy,
      onShare: _shareUrl,
      onQr: _showQr,
      onEditOptions: _editOptions,
      onDelete: _delete,
    ),
    HistoryScreen(
      entries: _historyEntries,
      onCopy: _copy,
      onShare: _shareUrl,
      onQr: _showQr,
      onEditOptions: _editOptions,
      onDelete: _delete,
      onPick: _pick,
    ),
    SettingsTab(
      store: widget.settings,
      client: widget.engine.client,
      onChanged: widget.onThemeMode,
      onOpenLogs: _openLogs,
      logCount: widget.logs.entries.length,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= AppBreakpoints.sideNav;
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                _SideNav(
                  tab: _tab,
                  uploading: _active.length,
                  expanded: constraints.maxWidth >= AppBreakpoints.fullSidebar,
                  onChanged: _goTo,
                  onLogs: _openLogs,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ContentHeader(tab: _tab, uploading: _active.length),
                      Expanded(
                        child: IndexedStack(index: _tab, children: _tabs()),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        return Scaffold(
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ShellHeader(
                  tab: _tab,
                  uploading: _active.length,
                  onLogs: _openLogs,
                  onLongPressWordmark: _openLogs,
                ),
                Expanded(
                  child: IndexedStack(index: _tab, children: _tabs()),
                ),
              ],
            ),
          ),
          bottomNavigationBar: BottomNav(index: _tab, onChanged: _goTo),
        );
      },
    );
  }
}

/// Persistent side navigation for tablet/desktop widths. Replaces the bottom
/// tab bar once the window is wide enough to have room for a workspace layout.
class _SideNav extends StatelessWidget {
  final int tab;
  final int uploading;
  final bool expanded;
  final ValueChanged<int> onChanged;
  final VoidCallback onLogs;

  const _SideNav({
    required this.tab,
    required this.uploading,
    required this.expanded,
    required this.onChanged,
    required this.onLogs,
  });

  static const _items = [
    (icon: Icons.bolt_rounded, label: 'Send'),
    (icon: Icons.history_rounded, label: 'History'),
    (icon: Icons.settings_outlined, label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    const brandTile = BrandLogo(size: 38, radius: 10);
    return Container(
      width: expanded ? 240 : 84,
      decoration: BoxDecoration(
        color: ink.card,
        border: Border(right: BorderSide(color: ink.line)),
      ),
      child: SafeArea(
        right: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            expanded ? 16 : 12,
            expanded ? 24 : 18,
            expanded ? 16 : 12,
            16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: expanded ? 6 : 0),
                child: expanded
                    ? Row(
                        children: [
                          brandTile,
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Flash Share',
                                  style: AppText.sectionTitle.copyWith(
                                    color: ink.ink,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  'Temporary sharing',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: ink.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : Center(child: brandTile),
              ),
              SizedBox(height: expanded ? 28 : 22),
              if (expanded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                  child: Text(
                    'WORKSPACE',
                    style: AppText.microLabel.copyWith(color: ink.faint),
                  ),
                ),
              for (var i = 0; i < _items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _SideNavItem(
                    icon: _items[i].icon,
                    label: _items[i].label,
                    selected: i == tab,
                    expanded: expanded,
                    onTap: () => onChanged(i),
                  ),
                ),
              const Spacer(),
              if (expanded && uploading > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Center(child: _LiveDot(count: uploading)),
                ),
              _SideNavItem(
                icon: Icons.terminal_outlined,
                label: 'Event log',
                selected: false,
                expanded: expanded,
                onTap: onLogs,
                tooltip: 'Event log',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SideNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;
  final String? tooltip;

  const _SideNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.expanded,
    required this.onTap,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    final fg = selected ? ink.onAccent : ink.muted;
    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.symmetric(
        horizontal: expanded ? 12 : 4,
        vertical: expanded ? 10 : 9,
      ),
      decoration: BoxDecoration(
        color: selected ? ink.accent : AppColors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.field),
      ),
      child: expanded
          ? Row(
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected ? ink.onAccent : ink.ink,
                    ),
                  ),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.microLabel.copyWith(
                    fontSize: 9,
                    color: fg,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
    );
    final tappable = Material(
      color: AppColors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.field),
        hoverColor: ink.raised,
        onTap: onTap,
        child: content,
      ),
    );
    return tooltip == null
        ? tappable
        : Tooltip(message: tooltip!, child: tappable);
  }
}

/// Desktop/tablet page heading above the active tab.
class _ContentHeader extends StatelessWidget {
  final int tab;
  final int uploading;
  const _ContentHeader({required this.tab, required this.uploading});

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    final (title, subtitle) = switch (tab) {
      1 => (
        'History',
        'Search, filter and manage every share from this device.',
      ),
      2 => ('Settings', 'Appearance, usage and diagnostics.'),
      _ => (
        'Send files',
        'Pick files, set options and share a link in seconds.',
      ),
    };
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppBreakpoints.maxContent),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 22, 32, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppText.display.copyWith(color: ink.ink),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 13, color: ink.muted),
                    ),
                  ],
                ),
              ),
              if (uploading > 0) _LiveDot(count: uploading),
            ],
          ),
        ),
      ),
    );
  }
}

/// Header for the active tab. The Send tab shows the greeting + wordmark (and
/// hides nothing else); History and Settings show a plain title. The logs
/// button is on every tab — a bug can happen anywhere.
class _ShellHeader extends StatelessWidget {
  final int tab;
  final int uploading;
  final VoidCallback onLogs;
  final VoidCallback onLongPressWordmark;
  const _ShellHeader({
    required this.tab,
    required this.uploading,
    required this.onLogs,
    required this.onLongPressWordmark,
  });

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    final title = switch (tab) {
      1 => 'History',
      2 => 'Settings',
      _ => null,
    };
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.md,
        AppSpacing.gutter,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: title != null
                ? Text(
                    title,
                    style: Theme.of(context).appBarTheme.titleTextStyle,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        greeting,
                        style: TextStyle(fontSize: 12.5, color: ink.muted),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onLongPress: onLongPressWordmark,
                            behavior: HitTestBehavior.opaque,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const BrandLogo(size: 30, radius: 8),
                                const SizedBox(width: 8),
                                Text(
                                  'Flash Share',
                                  style: Theme.of(
                                    context,
                                  ).appBarTheme.titleTextStyle,
                                ),
                              ],
                            ),
                          ),
                          if (uploading > 0) ...[
                            const SizedBox(width: 8),
                            _LiveDot(count: uploading),
                          ],
                        ],
                      ),
                    ],
                  ),
          ),
          _IconPillButton(
            icon: Icons.terminal_outlined,
            tooltip: 'Event log',
            onPressed: onLogs,
          ),
        ],
      ),
    );
  }
}

/// "2 uploading" indicator beside the wordmark.
class _LiveDot extends StatelessWidget {
  final int count;
  const _LiveDot({required this.count});

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ink.raised,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: ink.line),
      ),
      child: Text(
        '$count uploading',
        style: AppText.microLabel.copyWith(color: ink.muted),
      ),
    );
  }
}

/// Bottom tab bar: Send / History / Settings. Monochrome — the selected tab is
/// a filled pill, everything else is ink on the card surface.
///
/// The bar must size itself to its content: the `bottomNavigationBar` slot is
/// laid out with `minHeight: 0` and a maxHeight as tall as the Scaffold, so any
/// child that stretches vertically swallows the whole screen (see the
/// `mainAxisSize: MainAxisSize.min` on each tab's Column).
class BottomNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;
  const BottomNav({super.key, required this.index, required this.onChanged});

  static const _tabs = [
    (icon: Icons.bolt_rounded, label: 'Send'),
    (icon: Icons.history_rounded, label: 'History'),
    (icon: Icons.settings_outlined, label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: ink.card,
        border: Border(top: BorderSide(color: ink.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: i == index ? ink.accent : AppColors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _tabs[i].icon,
                        size: 20,
                        color: i == index ? ink.onAccent : ink.muted,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _tabs[i].label,
                        style: AppText.microLabel.copyWith(
                          fontSize: 10,
                          color: i == index ? ink.onAccent : ink.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The Send tab: drop zone, live uploads, and a short recent-shares list.
class _SendTab extends StatelessWidget {
  final List<UploadProgress> active;
  final List<HistoryEntry> recent;
  final int totalShares;
  final VoidCallback onPick;
  final void Function(String key) onCancel;
  final VoidCallback onOpenHistory;
  final void Function(HistoryEntry e) onCopy;
  final void Function(HistoryEntry e) onShare;
  final void Function(HistoryEntry e) onQr;
  final void Function(HistoryEntry e) onEditOptions;
  final void Function(HistoryEntry e) onDelete;

  const _SendTab({
    required this.active,
    required this.recent,
    required this.totalShares,
    required this.onPick,
    required this.onCancel,
    required this.onOpenHistory,
    required this.onCopy,
    required this.onShare,
    required this.onQr,
    required this.onEditOptions,
    required this.onDelete,
  });

  List<Widget> _uploadChildren(BuildContext context) => [
    _DropZone(onPick: onPick),
    if (active.isNotEmpty) ...[
      const _SectionLabel('Uploading'),
      ...active.map((p) => ActiveTile(p: p, onCancel: () => onCancel(p.key))),
    ],
    if (active.isEmpty) ...[
      const SizedBox(height: AppSpacing.lg),
      const _Highlights(),
    ],
  ];

  Widget _recentPane(BuildContext context) {
    final ink = InkPalette.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 32, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'RECENT SHARES',
                  style: AppText.microLabel.copyWith(color: ink.faint),
                ),
              ),
              if (recent.isNotEmpty)
                TextButton(
                  onPressed: onOpenHistory,
                  child: Text(
                    totalShares > recent.length
                        ? 'View all $totalShares'
                        : 'View all',
                  ),
                ),
            ],
          ),
        ),
        if (recent.isNotEmpty)
          ...recent.map(
            (e) => ShareCard(
              entry: e,
              onCopy: () => onCopy(e),
              onShare: () => onShare(e),
              onQr: () => onQr(e),
              onEditOptions: () => onEditOptions(e),
              onDelete: () => onDelete(e),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: ink.card,
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(color: ink.line),
            ),
            child: _EmptyHint(
              brand: true,
              icon: Icons.bolt_rounded,
              text: totalShares == 0
                  ? 'Your shared links will appear here. Pick a file to create your first one.'
                  : 'Nothing recent on the Send tab. Open History to see your '
                        '$totalShares existing share${totalShares == 1 ? '' : 's'}.',
              actionLabel: totalShares == 0 ? null : 'Open History',
              onAction: totalShares == 0 ? null : onOpenHistory,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= AppBreakpoints.widePane;
        if (wide) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppBreakpoints.maxContent,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 6,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(32, 8, 24, 32),
                      children: _uploadChildren(context),
                    ),
                  ),
                  Expanded(flex: 4, child: _recentPane(context)),
                ],
              ),
            ),
          );
        }
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                0,
                AppSpacing.gutter,
                AppSpacing.lg,
              ),
              children: [
                ..._uploadChildren(context).where((w) => w is! _Highlights),
                if (recent.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      0,
                      AppSpacing.lg,
                      0,
                      AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'RECENT SHARES',
                            style: AppText.microLabel.copyWith(
                              color: InkPalette.of(context).faint,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: onOpenHistory,
                          child: Text(
                            totalShares > recent.length
                                ? 'View all $totalShares'
                                : 'View all',
                          ),
                        ),
                      ],
                    ),
                  ),
                  ...recent.map(
                    (e) => ShareCard(
                      entry: e,
                      onCopy: () => onCopy(e),
                      onShare: () => onShare(e),
                      onQr: () => onQr(e),
                      onEditOptions: () => onEditOptions(e),
                      onDelete: () => onDelete(e),
                    ),
                  ),
                ] else if (active.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xl),
                    child: _EmptyHint(
                      brand: true,
                      icon: Icons.bolt_rounded,
                      text: totalShares == 0
                          ? 'No shares yet — pick a file to create your first link.'
                          : 'Nothing on the Send tab. Open History to see your '
                                '$totalShares existing share${totalShares == 1 ? '' : 's'}.',
                      actionLabel: totalShares == 0 ? null : 'Open History',
                      onAction: totalShares == 0 ? null : onOpenHistory,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Three short value props shown under the drop zone on wide layouts so the
/// desktop workspace does not look empty before the first share.
class _Highlights extends StatelessWidget {
  const _Highlights();

  static const double _height = 96;

  static const _items = [
    (
      icon: Icons.no_accounts_outlined,
      title: 'No account needed',
      body: 'Anonymous links, no sign-up or tracking.',
    ),
    (
      icon: Icons.lock_outline_rounded,
      title: 'Private by choice',
      body: 'Add a password, expiry or download limit.',
    ),
    (
      icon: Icons.bolt_rounded,
      title: 'Direct uploads',
      body: 'Files go straight to storage.to and show here.',
    ),
  ];

  Widget _card(BuildContext context, InkPalette ink, int i) {
    final item = _items[i];
    return Container(
      key: ValueKey('highlight-${item.title}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ink.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: ink.line),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: ink.raised,
              borderRadius: BorderRadius.circular(AppRadius.tile),
            ),
            child: Icon(item.icon, size: 18, color: ink.ink),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.cardTitle.copyWith(
                    color: ink.ink,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Flexible(
                  child: Text(
                    item.body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: ink.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final row = constraints.maxWidth >= 500;
        if (row) {
          return SizedBox(
            height: _height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _items.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.md),
                  Expanded(child: _card(context, ink, i)),
                ],
              ],
            ),
          );
        }
        return Column(
          children: [
            for (var i = 0; i < _items.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.sm),
              SizedBox(height: _height, child: _card(context, ink, i)),
            ],
          ],
        );
      },
    );
  }
}

/// A quiet centered hint with an optional action.
class _EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool brand;
  const _EmptyHint({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
    this.brand = false,
  });

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Column(
        children: [
          if (brand)
            const BrandLogo(size: 52, radius: 14)
          else
            Icon(icon, size: 44, color: ink.faint),
          const SizedBox(height: AppSpacing.md),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: ink.muted),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: AppSpacing.md),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// The dashed drop-zone card: the one big affordance on the Send tab.
/// Adapts from a centered phone hero to a horizontal desktop panel and
/// highlights on hover so it feels interactive with a mouse.
class _DropZone extends StatefulWidget {
  final VoidCallback onPick;
  const _DropZone({required this.onPick});

  @override
  State<_DropZone> createState() => _DropZoneState();
}

class _DropZoneState extends State<_DropZone> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          onTap: widget.onPick,
          borderRadius: BorderRadius.circular(AppRadius.hero),
          child: CustomPaint(
            painter: _DashedRectPainter(
              color: _hovered ? ink.muted : ink.line,
              radius: AppRadius.hero,
            ),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
                vertical: AppSpacing.xl,
              ),
              decoration: BoxDecoration(
                color: _hovered ? ink.raised : ink.card,
                borderRadius: BorderRadius.circular(AppRadius.hero),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final horizontal = constraints.maxWidth >= 480;
                  final iconTile = Container(
                    width: horizontal ? 68 : 56,
                    height: horizontal ? 68 : 56,
                    decoration: BoxDecoration(
                      color: ink.tileBg,
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                    ),
                    child: Icon(
                      Icons.cloud_upload_outlined,
                      color: ink.onAccent,
                      size: horizontal ? 30 : 26,
                    ),
                  );
                  final title = Text(
                    'Choose files to share',
                    style: AppText.sectionTitle.copyWith(
                      color: ink.ink,
                      fontSize: horizontal ? 20 : 15,
                    ),
                  );
                  final body = Text(
                    'Links are created instantly. Password, expiry and download limits can be set before you share.',
                    textAlign: horizontal ? TextAlign.start : TextAlign.center,
                    style: TextStyle(
                      fontSize: horizontal ? 13.5 : 12.5,
                      height: 1.45,
                      color: ink.muted,
                    ),
                  );
                  final button = FilledButton.icon(
                    onPressed: widget.onPick,
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Choose files'),
                  );
                  if (horizontal) {
                    return Row(
                      children: [
                        iconTile,
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              title,
                              const SizedBox(height: AppSpacing.xs),
                              body,
                              const SizedBox(height: AppSpacing.lg),
                              button,
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      iconTile,
                      const SizedBox(height: AppSpacing.md),
                      title,
                      const SizedBox(height: AppSpacing.xs),
                      body,
                      const SizedBox(height: AppSpacing.lg),
                      button,
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dashed rounded rectangle — the drop zone's only decoration.
class _DashedRectPainter extends CustomPainter {
  final Color color;
  final double radius;
  const _DashedRectPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rect = Rect.fromLTWH(0.7, 0.7, size.width - 1.4, size.height - 1.4);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      const dash = 7.0;
      const gap = 5.0;
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRectPainter old) =>
      old.color != color || old.radius != radius;
}

/// Section label above a group of cards ("UPLOADING").
class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel(this.label);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, AppSpacing.lg, 0, AppSpacing.sm),
    child: Text(
      label.toUpperCase(),
      style: AppText.microLabel.copyWith(color: InkPalette.of(context).faint),
    ),
  );
}

/// Circular outlined button used in the header (event log).
class _IconPillButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  const _IconPillButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final ink = InkPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: ink.raised,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(icon, size: 20, color: ink.ink),
          ),
        ),
      ),
    );
  }
}
