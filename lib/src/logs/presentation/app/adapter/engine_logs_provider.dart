import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/connection/domain/usecase/engine_logs.dart';

/// Severity bucket of one engine log line, used for the filter chips and the
/// line colour.
enum LogSeverity { error, warning, info, other }

class EngineLogLine {
  const EngineLogLine(this.text, this.severity);
  final String text;
  final LogSeverity severity;

  /// Classifies a `logcat -v time` line (`MM-DD HH:MM:SS.mmm E/Tag(pid): msg`)
  /// and Xray's own `[Warning]` / `[Error]` markers.
  factory EngineLogLine.parse(String raw) {
    final line = raw.trimRight();
    final lower = line.toLowerCase();
    final LogSeverity severity;
    if (RegExp(r'\sE/').hasMatch(line) ||
        lower.contains('[error]') ||
        lower.contains('failed') ||
        lower.contains('error:')) {
      severity = LogSeverity.error;
    } else if (RegExp(r'\sW/').hasMatch(line) || lower.contains('[warning]')) {
      severity = LogSeverity.warning;
    } else if (RegExp(r'\s[IDV]/').hasMatch(line) ||
        lower.contains('[info]') ||
        lower.contains('[debug]')) {
      severity = LogSeverity.info;
    } else {
      severity = LogSeverity.other;
    }
    return EngineLogLine(line, severity);
  }
}

class EngineLogsState {
  const EngineLogsState({
    this.lines = const [],
    this.query = '',
    this.severities = const {},
    this.isLive = true,
    this.isLoading = true,
  });

  /// Every line the engine returned, oldest first.
  final List<EngineLogLine> lines;

  /// Case-insensitive text filter; empty shows everything.
  final String query;

  /// Severities to show; empty shows all of them.
  final Set<LogSeverity> severities;

  /// Whether the list refreshes itself every couple of seconds.
  final bool isLive;
  final bool isLoading;

  List<EngineLogLine> get visible {
    final q = query.trim().toLowerCase();
    return lines.where((l) {
      if (severities.isNotEmpty && !severities.contains(l.severity)) {
        return false;
      }
      return q.isEmpty || l.text.toLowerCase().contains(q);
    }).toList();
  }

  EngineLogsState copyWith({
    List<EngineLogLine>? lines,
    String? query,
    Set<LogSeverity>? severities,
    bool? isLive,
    bool? isLoading,
  }) => EngineLogsState(
    lines: lines ?? this.lines,
    query: query ?? this.query,
    severities: severities ?? this.severities,
    isLive: isLive ?? this.isLive,
    isLoading: isLoading ?? this.isLoading,
  );
}

/// The engine's (Xray core + tun2socks) log lines for the Logs screen.
/// Auto-disposed, so polling stops when the screen is closed.
final engineLogsProvider =
    NotifierProvider.autoDispose<EngineLogsNotifier, EngineLogsState>(
      EngineLogsNotifier.new,
    );

class EngineLogsNotifier extends Notifier<EngineLogsState> {
  Timer? _timer;
  bool _fetching = false;

  @override
  EngineLogsState build() {
    ref.onDispose(() => _timer?.cancel());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (state.isLive) unawaited(refresh());
    });
    unawaited(refresh());
    return const EngineLogsState();
  }

  Future<void> refresh() async {
    if (_fetching) return;
    _fetching = true;
    try {
      final raw = await sl<GetEngineLogs>().call();
      if (!ref.mounted) return;
      state = state.copyWith(
        lines: raw.map(EngineLogLine.parse).toList(),
        isLoading: false,
      );
    } finally {
      _fetching = false;
    }
  }

  Future<void> clear() async {
    await sl<ClearEngineLogs>().call();
    if (!ref.mounted) return;
    state = state.copyWith(lines: const []);
  }

  void setQuery(String query) => state = state.copyWith(query: query);

  void toggleSeverity(LogSeverity severity) {
    final next = {...state.severities};
    if (!next.add(severity)) next.remove(severity);
    state = state.copyWith(severities: next);
  }

  void toggleLive() => state = state.copyWith(isLive: !state.isLive);
}
