import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cidr_source.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_network_fingerprint.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_report.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/repo/cdn_scanner_repo.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/connection_mode_provider.dart';
import 'package:vendervpn/src/settings/presentation/views/widgets/settings_option_pill.dart';

/// Interactive Multi-CDN Clean IP Scanner bottom sheet.
///
/// Works for BOTH Cloud and Local/Subscription CDN-capable nodes, displays
/// live stage progress with instant cancellation, lets users paste custom
/// CIDRs or community IP lists, clears poisoned subnet cache per network
/// scope, and applies a chosen clean IP in one tap.
class CdnScannerSheet extends ConsumerStatefulWidget {
  const CdnScannerSheet({super.key, this.initialNode});

  final Config? initialNode;

  static Future<void> show(BuildContext context, {Config? initialNode}) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colours.cardSurface(context),
      builder: (_) => CdnScannerSheet(initialNode: initialNode),
    );
  }

  @override
  ConsumerState<CdnScannerSheet> createState() => _CdnScannerSheetState();
}

class _CdnScannerSheetState extends ConsumerState<CdnScannerSheet> {
  final CdnScannerRepo _repo = sl<CdnScannerRepo>();
  late final TextEditingController _customCidrsCtrl;

  Config? _selectedNode;
  bool _isScanning = false;
  bool _showCustomInput = false;
  CdnCancelToken? _cancelToken;
  CdnScanProgress? _progress;
  CdnScanReport? _report;
  String? _statusMessage;
  String _networkScope = CdnNetworkFingerprint.scopeDefault;
  String? _appliedIp;

  @override
  void initState() {
    super.initState();
    _customCidrsCtrl = TextEditingController(text: _repo.getCustomCidrsRaw());
    unawaited(_loadNetworkScope());
  }

  Future<void> _loadNetworkScope() async {
    final scope = await _repo.currentNetworkScope();
    if (mounted) setState(() => _networkScope = scope);
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _customCidrsCtrl.dispose();
    super.dispose();
  }

  List<Config> _eligibleNodes() {
    final current = ref.watch(currentConfigProvider);
    final local = ref.watch(localConfigsListProvider);
    final cloud = ref.watch(currentConfigsListProvider);
    final byId = <String, Config>{};
    for (final c in [
      if (widget.initialNode != null) widget.initialNode!,
      if (current != null) current,
      ...local,
      ...cloud,
    ]) {
      if (_repo.isCdnCapable(c)) {
        byId.putIfAbsent(c.id, () => c);
      }
    }
    return byId.values.toList();
  }

  Future<void> _startScan(Config targetNode, ConnectionMode mode) async {
    if (_isScanning) return;
    await _repo.setCustomCidrsRaw(_customCidrsCtrl.text);

    final token = CdnCancelToken();
    setState(() {
      _cancelToken = token;
      _isScanning = true;
      _report = null;
      _statusMessage = null;
      _appliedIp = null;
      _progress = const CdnScanProgress(
        stage: CdnScanStage.sampling,
        scanned: 0,
        total: 1,
      );
    });

    final result = await _repo.scanRankedIps(
      targetNode,
      mode,
      cancelToken: token,
      onProgress: (p) {
        if (mounted && !token.isCancelled) {
          setState(() => _progress = p);
        }
      },
    );

    if (!mounted) return;
    result.fold(
      (failure) {
        setState(() {
          _isScanning = false;
          _cancelToken = null;
          _statusMessage = failure.message;
        });
      },
      (report) {
        setState(() {
          _isScanning = false;
          _cancelToken = null;
          _report = report;
          _networkScope = report.networkScope;
          if (report.cancelled) {
            _statusMessage =
                _isFa(context) ? 'اسکن توسط کاربر متوقف شد.' : 'Scan cancelled.';
          } else if (report.results.isEmpty) {
            _statusMessage =
                _isFa(context)
                    ? 'هیچ IP تمیزی عبور نکرد (${report.probedCount} تست شد). حالت Aggressive یا TLS Fragment را امتحان کنید.'
                    : 'No clean IPs passed (${report.probedCount} probed). Try Aggressive mode or TLS Fragment.';
          }
        });
      },
    );
  }

  void _stopScan() {
    _cancelToken?.cancel();
    setState(() {
      _isScanning = false;
    });
  }

  Future<void> _applyResult(Config targetNode, CdnScanResult result) async {
    HapticFeedback.mediumImpact();
    final updated = await _repo.applyCleanIp(targetNode, result);
    if (!mounted) return;

    if (!targetNode.isCloud) {
      await ref
          .read(localConfigsListProvider.notifier)
          .replaceAndPersistConfig(updated);
    }
    final current = ref.read(currentConfigProvider);
    if (current == null || current.id == targetNode.id) {
      await ref.read(currentConfigProvider.notifier).setCurrentConfig(updated);
    }

    if (!mounted) return;
    setState(() {
      _selectedNode = updated;
      _appliedIp = result.ip;
      _statusMessage =
          _isFa(context)
              ? 'IP تمیز ${result.ip} روی "${targetNode.remark}" اعمال شد.'
              : 'Applied clean IP ${result.ip} to "${targetNode.remark}".';
    });
  }

  Future<void> _clearMemory() async {
    HapticFeedback.lightImpact();
    await _repo.clearScannerMemory();
    if (!mounted) return;
    setState(() {
      _statusMessage =
          _isFa(context)
              ? 'حافظه ساب‌نت‌ها و IPهای کش‌شده پاک شد.'
              : 'Cleared cached IPs and blocked subnet memory.';
    });
  }

  bool _isFa(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'fa';

  String _scopeLabel(BuildContext context) {
    final fa = _isFa(context);
    return switch (_networkScope) {
      CdnNetworkFingerprint.scopeWifi => fa ? 'وای‌فای' : 'Wi-Fi',
      CdnNetworkFingerprint.scopeCell => fa ? 'اینترنت سیم‌کارت' : 'Mobile Data',
      _ => fa ? 'شبکه پیش‌فرض' : 'Default Net',
    };
  }

  String _stageText(BuildContext context, CdnScanProgress progress) {
    final fa = _isFa(context);
    return switch (progress.stage) {
      CdnScanStage.sampling =>
        fa ? 'انتخاب تصادفی ساب‌نت‌ها...' : 'Sampling distinct /24 subnets...',
      CdnScanStage.handshakeProbe =>
        fa
            ? 'مرحله ۱: تست هندشیک (${progress.scanned}/${progress.total})'
            : 'Stage 1: Probing handshakes (${progress.scanned}/${progress.total})',
      CdnScanStage.delayVerification =>
        fa
            ? 'مرحله ۲: تست تونل واقعی (${progress.scanned}/${progress.total})'
            : 'Stage 2: Verifying real tunnel (${progress.scanned}/${progress.total})',
      CdnScanStage.throughputProbe =>
        fa
            ? 'مرحله ۳: تست سرعت دانلود (${progress.scanned}/${progress.total})'
            : 'Stage 3: Measuring speed (${progress.scanned}/${progress.total})',
      CdnScanStage.done => fa ? 'اسکن کامل شد' : 'Scan complete',
    };
  }

  @override
  Widget build(BuildContext context) {
    final fa = _isFa(context);
    final textColor = Colours.classicAdabtiveTextColor(context);
    final mode = ref.watch(connectionModeProvider);
    final modeNotifier = ref.read(connectionModeProvider.notifier);
    final eligible = _eligibleNodes();

    final effectiveNode =
        _selectedNode != null && eligible.any((n) => n.id == _selectedNode!.id)
            ? _selectedNode
            : (eligible.isNotEmpty ? eligible.first : null);

    final parsedCustom = BundledCdnCidrSource.parseCustomInput(
      _customCidrsCtrl.text,
    );
    final customCount = parsedCustom.ips.length + parsedCustom.cidrs.length;

    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          20,
          4,
          20,
          18 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.84,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // ─── Header ───
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colours.pastelMintBg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.radar_rounded,
                        size: 20,
                        color: Colours.pastelMintFg,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            fa ? 'اسکنر IP تمیز CDN' : 'CDN Clean IP Scanner',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: textColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            fa
                                ? 'اسکن و اعمال مستقیم برای سرورهای ابری و محلی'
                                : 'Scan & apply clean IPs to cloud or local nodes',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colours.subtitleGrey,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colours.softChipBg(context),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colours.subtleBorder(context)),
                      ),
                      child: Text(
                        _scopeLabel(context),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: textColor.withValues(alpha: 0.8),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // ─── Mode selector ───
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colours.softChipBg(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SettingsOptionPill(
                          label: fa ? 'عادی (سریع)' : 'Normal (Fast)',
                          icon: Icons.bolt_rounded,
                          selected: mode == ConnectionMode.normal,
                          activeColor: Colours.orbEmerald,
                          onTap: () {
                            if (_isScanning) return;
                            HapticFeedback.selectionClick();
                            modeNotifier.setMode(ConnectionMode.normal);
                          },
                        ),
                      ),
                      Expanded(
                        child: SettingsOptionPill(
                          label: fa ? 'تخصصی + تست سرعت' : 'Aggressive + Speed',
                          icon: Icons.speed_rounded,
                          selected: mode == ConnectionMode.aggressive,
                          activeColor: Colours.orbRose,
                          onTap: () {
                            if (_isScanning) return;
                            HapticFeedback.selectionClick();
                            modeNotifier.setMode(ConnectionMode.aggressive);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // ─── Target Node Picker ───
                if (eligible.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colours.softChipBg(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colours.subtleBorder(context)),
                    ),
                    child: Text(
                      fa
                          ? 'هیچ نود سازگار با CDN (پروتکل VLESS/VMess/Trojan + TLS + WS/HTTPUpgrade/XHTTP) پیدا نشد.'
                          : 'No CDN-capable node found (requires VLESS/VMess/Trojan over TLS with WS, HTTPUpgrade, or XHTTP).',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: textColor.withValues(alpha: 0.85),
                      ),
                    ),
                  )
                else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colours.softChipBg(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colours.subtleBorder(context)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: effectiveNode?.id,
                        dropdownColor: Colours.cardSurface(context),
                        items: [
                          for (final node in eligible)
                            DropdownMenuItem<String>(
                              value: node.id,
                              child: Text(
                                '${node.isCloud ? "[Cloud] " : "[Local] "}${node.remark} (${node.serverIp})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: textColor,
                                ),
                              ),
                            ),
                        ],
                        onChanged:
                            _isScanning
                                ? null
                                : (id) {
                                  if (id == null) return;
                                  final picked = eligible.firstWhere(
                                    (n) => n.id == id,
                                  );
                                  setState(() => _selectedNode = picked);
                                },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // ─── Custom CIDRs / IPs toggle ───
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      setState(() => _showCustomInput = !_showCustomInput);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colours.softChipBg(
                          context,
                        ).withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colours.subtleBorder(context)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.playlist_add_rounded,
                            size: 17,
                            color: Colours.orbViolet,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              fa
                                  ? 'رنج CIDR یا لیست IP دلخواه ($customCount)'
                                  : 'Custom CIDRs / IP List ($customCount)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                              ),
                            ),
                          ),
                          Icon(
                            _showCustomInput
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                            color: Colours.subtitleGrey,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showCustomInput) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _customCidrsCtrl,
                      enabled: !_isScanning,
                      maxLines: 3,
                      style: TextStyle(fontSize: 12.5, color: textColor),
                      decoration: InputDecoration(
                        hintText:
                            fa
                                ? 'مثال: 188.114.96.0/24 یا 104.16.12.34 (هر خط یکی)'
                                : 'e.g. 188.114.96.0/24 or 104.16.12.34 (one per line)',
                        filled: true,
                        fillColor: Colours.softChipBg(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: Colours.subtleBorder(context),
                          ),
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                  const SizedBox(height: 12),

                  // ─── Action Row (Scan/Stop + Clear Memory) ───
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            backgroundColor:
                                _isScanning
                                    ? Colours.orbRose
                                    : Colours.orbViolet,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed:
                              effectiveNode == null
                                  ? null
                                  : () {
                                    if (_isScanning) {
                                      _stopScan();
                                    } else {
                                      unawaited(
                                        _startScan(effectiveNode, mode),
                                      );
                                    }
                                  },
                          icon: Icon(
                            _isScanning
                                ? Icons.stop_rounded
                                : Icons.play_arrow_rounded,
                          ),
                          label: Text(
                            _isScanning
                                ? (fa ? 'توقف اسکن' : 'Stop Scan')
                                : (fa ? 'شروع اسکن IP تمیز' : 'Start Scan'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message:
                            fa ? 'پاک‌کردن حافظه ساب‌نت‌ها' : 'Clear Subnet Memory',
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 46),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            side: BorderSide(
                              color: Colours.subtleBorder(context),
                            ),
                          ),
                          onPressed: _isScanning ? null : _clearMemory,
                          child: Icon(
                            Icons.delete_sweep_rounded,
                            size: 20,
                            color: textColor.withValues(alpha: 0.8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                // ─── Live Progress ───
                if (_isScanning && _progress != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colours.softChipBg(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colours.orbViolet.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _stageText(context, _progress!),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: textColor,
                                ),
                              ),
                            ),
                            if (_progress!.bestResult != null)
                              Text(
                                '${_progress!.bestResult!.avgLatencyMs.round()} ms',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Colours.orbEmerald,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            minHeight: 6,
                            value:
                                _progress!.total > 0
                                    ? (_progress!.scanned / _progress!.total)
                                        .clamp(0.0, 1.0)
                                    : null,
                            color: Colours.orbViolet,
                            backgroundColor: Colours.subtleBorder(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // ─── Status Message ───
                if (_statusMessage != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: Colours.softChipBg(context),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colours.subtleBorder(context)),
                    ),
                    child: Text(
                      _statusMessage!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: textColor.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                ],

                // ─── Ranked Clean IP Results ───
                if (_report != null && _report!.results.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    fa
                        ? 'نتایج تاییدشده (${_report!.results.length} از ${_report!.probedCount} IP تست‌شده)'
                        : 'Verified Clean IPs (${_report!.results.length} of ${_report!.probedCount} probed)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < _report!.results.length; i++) ...[
                    _CleanIpResultTile(
                      rank: i + 1,
                      result: _report!.results[i],
                      isApplied: _appliedIp == _report!.results[i].ip,
                      isFa: fa,
                      onCopy: () {
                        Clipboard.setData(
                          ClipboardData(text: _report!.results[i].ip),
                        );
                        HapticFeedback.selectionClick();
                        setState(() {
                          _statusMessage =
                              fa
                                  ? 'IP ${_report!.results[i].ip} کپی شد.'
                                  : 'Copied ${_report!.results[i].ip}.';
                        });
                      },
                      onApply:
                          effectiveNode == null
                              ? null
                              : () => _applyResult(
                                effectiveNode,
                                _report!.results[i],
                              ),
                    ),
                    if (i < _report!.results.length - 1)
                      const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CleanIpResultTile extends StatelessWidget {
  const _CleanIpResultTile({
    required this.rank,
    required this.result,
    required this.isApplied,
    required this.isFa,
    required this.onCopy,
    required this.onApply,
  });

  final int rank;
  final CdnScanResult result;
  final bool isApplied;
  final bool isFa;
  final VoidCallback onCopy;
  final VoidCallback? onApply;

  String _formatSpeed(double kbps) {
    if (kbps >= 1000) return '${(kbps / 1000).toStringAsFixed(1)} Mbps';
    return '${kbps.round()} kbps';
  }

  @override
  Widget build(BuildContext context) {
    final textColor = Colours.classicAdabtiveTextColor(context);
    final metrics = <String>[
      '${result.avgLatencyMs.round()} ms',
      if (result.jitterMs > 0) '±${result.jitterMs.round()} ms',
      if (result.downloadKbps != null) _formatSpeed(result.downloadKbps!),
    ].join(' • ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colours.softChipBg(context).withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color:
              isApplied
                  ? Colours.orbEmerald.withValues(alpha: 0.6)
                  : Colours.subtleBorder(context),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color:
                  rank == 1
                      ? Colours.orbEmerald.withValues(alpha: 0.16)
                      : Colours.softChipBg(context),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '#$rank',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: rank == 1 ? Colours.orbEmerald : Colours.subtitleGrey,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: onCopy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.ip,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    metrics,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Colours.subtitleGrey,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 38),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              backgroundColor:
                  isApplied
                      ? Colours.orbEmerald.withValues(alpha: 0.2)
                      : Colours.orbViolet.withValues(alpha: 0.15),
              foregroundColor:
                  isApplied ? Colours.orbEmerald : Colours.orbViolet,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: onApply,
            child: Text(
              isApplied
                  ? (isFa ? 'اعمال شد' : 'Applied')
                  : (isFa ? 'اعمال' : 'Apply'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
