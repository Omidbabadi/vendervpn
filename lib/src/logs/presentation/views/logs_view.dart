import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/logs/presentation/app/adapter/engine_logs_provider.dart';

class LogsView extends ConsumerStatefulWidget {
  const LogsView({super.key});
  static const path = '/logs';

  @override
  ConsumerState<LogsView> createState() => _LogsViewState();
}

class _LogsViewState extends ConsumerState<LogsView> {
  final _scroll = ScrollController();
  final _search = TextEditingController();

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Color _color(LogSeverity s, Color base) {
    switch (s) {
      case LogSeverity.error:
        return const Color(0xFFE5484D);
      case LogSeverity.warning:
        return Colours.pastelAmberFg;
      case LogSeverity.info:
        return base.withValues(alpha: 0.85);
      case LogSeverity.other:
        return Colours.subtitleGrey;
    }
  }

  String _label(AppLocalizations l10n, LogSeverity s) {
    switch (s) {
      case LogSeverity.error:
        return l10n.logs_filter_errors;
      case LogSeverity.warning:
        return l10n.logs_filter_warnings;
      case LogSeverity.info:
        return l10n.logs_filter_info;
      case LogSeverity.other:
        return l10n.logs_filter_other;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(engineLogsProvider);
    final notifier = ref.read(engineLogsProvider.notifier);
    final textColor = Colours.classicAdabtiveTextColor(context);
    final visible = state.visible;

    // Keep the newest line in view while live.
    if (state.isLive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.logs_title),
        actions: [
          IconButton(
            tooltip: l10n.logs_live,
            icon: Icon(
              state.isLive ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
            onPressed: notifier.toggleLive,
          ),
          IconButton(
            tooltip: l10n.logs_copy,
            icon: const Icon(Icons.copy_rounded),
            onPressed: visible.isEmpty
                ? null
                : () {
                    Clipboard.setData(
                      ClipboardData(text: visible.map((e) => e.text).join('\n')),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.logs_copied)),
                    );
                  },
          ),
          IconButton(
            tooltip: l10n.logs_clear,
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: notifier.clear,
          ),
        ],
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _search,
              onChanged: notifier.setQuery,
              decoration: InputDecoration(
                hintText: l10n.logs_search_hint,
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final s in LogSeverity.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: FilterChip(
                      label: Text(_label(l10n, s)),
                      selected: state.severities.contains(s),
                      onSelected: (_) => notifier.toggleSeverity(s),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: !Platform.isAndroid
                ? Center(child: Text(l10n.logs_android_only))
                : state.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : visible.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                l10n.logs_empty,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colours.subtitleGrey,
                                ),
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            itemCount: visible.length,
                            itemBuilder: (_, i) {
                              final line = visible[i];
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 1.5,
                                ),
                                child: SelectableText(
                                  line.text,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    height: 1.35,
                                    color: _color(line.severity, textColor),
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
