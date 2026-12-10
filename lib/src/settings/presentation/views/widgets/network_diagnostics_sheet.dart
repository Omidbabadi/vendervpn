import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/config/app_config.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';
import 'package:vendervpn/src/ip/presention/adapter/ip_provider.dart';
import 'package:vendervpn/src/settings/presentation/utils/settings_strings.dart';

enum _CheckStatus { pending, ok, fail, idle }

class _DiagResult {
  const _DiagResult({
    required this.status,
    this.latencyMs,
    this.detail,
    this.errorDetail,
  });

  const _DiagResult.pending() : this(status: _CheckStatus.pending);

  final _CheckStatus status;
  final int? latencyMs;
  final String? detail;
  final String? errorDetail;
}

class NetworkDiagnosticsSheet extends ConsumerStatefulWidget {
  const NetworkDiagnosticsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colours.cardSurface(context),
      builder: (_) => const NetworkDiagnosticsSheet(),
    );
  }

  @override
  ConsumerState<NetworkDiagnosticsSheet> createState() =>
      _NetworkDiagnosticsSheetState();
}

class _NetworkDiagnosticsSheetState
    extends ConsumerState<NetworkDiagnosticsSheet> {
  _DiagResult _dns = const _DiagResult.pending();
  _DiagResult _backend = const _DiagResult.pending();
  _DiagResult _cloudflare = const _DiagResult.pending();
  _DiagResult _tunnel = const _DiagResult.pending();
  bool _isRunning = false;
  int _runToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_runAllChecks());
  }

  Future<void> _runAllChecks() async {
    final token = ++_runToken;
    setState(() {
      _isRunning = true;
      _dns = const _DiagResult.pending();
      _backend = const _DiagResult.pending();
      _cloudflare = const _DiagResult.pending();
      _tunnel = const _DiagResult.pending();
    });

    await Future.wait<void>([
      _checkDns(token),
      _checkAppwriteBackend(token),
      _checkCloudflareEdge(token),
      _checkVpnTunnel(token),
    ]);

    if (!mounted || token != _runToken) return;
    setState(() => _isRunning = false);
  }

  Future<void> _checkDns(int token) async {
    final sw = Stopwatch()..start();
    try {
      final addresses = await InternetAddress.lookup(
        'cloudflare.com',
      ).timeout(const Duration(seconds: 5));
      sw.stop();
      if (!mounted || token != _runToken) return;
      if (addresses.isNotEmpty) {
        setState(() {
          _dns = _DiagResult(
            status: _CheckStatus.ok,
            latencyMs: sw.elapsedMilliseconds,
            detail: addresses.first.address,
          );
        });
      } else {
        setState(() {
          _dns = const _DiagResult(status: _CheckStatus.fail);
        });
      }
    } catch (e) {
      sw.stop();
      if (!mounted || token != _runToken) return;
      setState(() {
        _dns = _DiagResult(
          status: _CheckStatus.fail,
          errorDetail: _shortError(e),
        );
      });
    }
  }

  Future<void> _checkAppwriteBackend(int token) async {
    final endpoint = AppConfig.appwriteEndpoint.trim();
    final uri = Uri.tryParse(endpoint);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      if (!mounted || token != _runToken) return;
      setState(() {
        _backend = const _DiagResult(
          status: _CheckStatus.fail,
          errorDetail: 'unconfigured',
        );
      });
      return;
    }

    final sw = Stopwatch()..start();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      HttpClientResponse response;
      try {
        final req = await client
            .openUrl('HEAD', uri)
            .timeout(const Duration(seconds: 6));
        response = await req.close().timeout(const Duration(seconds: 6));
      } on HttpException {
        final req = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 6));
        response = await req.close().timeout(const Duration(seconds: 6));
      }
      await response.drain<void>();
      sw.stop();
      if (!mounted || token != _runToken) return;
      final reachable = response.statusCode < 500;
      setState(() {
        _backend = _DiagResult(
          status: reachable ? _CheckStatus.ok : _CheckStatus.fail,
          latencyMs: sw.elapsedMilliseconds,
          detail: 'HTTP ${response.statusCode}',
          errorDetail: reachable ? null : 'HTTP ${response.statusCode}',
        );
      });
    } catch (e) {
      sw.stop();
      if (!mounted || token != _runToken) return;
      setState(() {
        _backend = _DiagResult(
          status: _CheckStatus.fail,
          errorDetail: _shortError(e),
        );
      });
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _checkCloudflareEdge(int token) async {
    final sw = Stopwatch()..start();
    SecureSocket? socket;
    try {
      socket = await SecureSocket.connect(
        '1.1.1.1',
        443,
        timeout: const Duration(seconds: 5),
      );
      sw.stop();
      if (!mounted || token != _runToken) return;
      setState(() {
        _cloudflare = _DiagResult(
          status: _CheckStatus.ok,
          latencyMs: sw.elapsedMilliseconds,
          detail: 'TLS 1.1.1.1:443',
        );
      });
    } catch (e) {
      sw.stop();
      if (!mounted || token != _runToken) return;
      setState(() {
        _cloudflare = _DiagResult(
          status: _CheckStatus.fail,
          errorDetail: _shortError(e),
        );
      });
    } finally {
      try {
        await socket?.close();
      } catch (_) {}
    }
  }

  Future<void> _checkVpnTunnel(int token) async {
    final connState = ref.read(connectionAdapterProvider);
    final ipSession = ref.read(ipSessionProvider);
    if (!mounted || token != _runToken) return;

    if (connState is ConnectionStateConnected) {
      final after = ipSession.afterTun;
      final remark = connState.config.remark;
      final detail =
          after != null
              ? '$remark • ${after.ip} (${after.countryCode})'
              : remark;
      setState(() {
        _tunnel = _DiagResult(
          status: _CheckStatus.ok,
          detail: detail,
        );
      });
    } else if (connState is ConnectionStateConnecting) {
      setState(() {
        _tunnel = const _DiagResult(status: _CheckStatus.pending);
      });
    } else {
      final before = ipSession.beforeTun;
      setState(() {
        _tunnel = _DiagResult(
          status: _CheckStatus.idle,
          detail:
              before != null ? '${before.ip} (${before.countryCode})' : null,
        );
      });
    }
  }

  String _shortError(Object error) {
    if (error is TimeoutException) return 'Timeout';
    if (error is SocketException) return error.message;
    return error.toString();
  }

  @override
  Widget build(BuildContext context) {
    final s = SettingsStrings.of(context);
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);

    final tunnelSubtitle = switch (_tunnel.status) {
      _CheckStatus.ok => _tunnel.detail ?? s.diagTunnelConnectedNoIp,
      _CheckStatus.pending => s.diagTunnelConnecting,
      _ =>
        _tunnel.detail != null
            ? '${_tunnel.detail} — ${s.diagTunnelDisconnected}'
            : s.diagTunnelDisconnected,
    };

    final backendHint =
        _backend.errorDetail == 'unconfigured'
            ? s.diagBackendNotConfigured
            : s.diagBackendHint;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colours.pastelLilacBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.network_check_rounded,
                    size: 20,
                    color: Colours.pastelLilacFg,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.diagnosticsTitle,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s.diagnosticsSubtitle,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colours.subtitleGrey,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _DiagTile(
              icon: Icons.dns_rounded,
              title: s.diagDnsTitle,
              result: _dns,
              strings: s,
              failHint: s.diagDnsHint,
            ),
            const SizedBox(height: 10),
            _DiagTile(
              icon: Icons.cloud_done_rounded,
              title: s.diagBackendTitle,
              result: _backend,
              strings: s,
              failHint: backendHint,
            ),
            const SizedBox(height: 10),
            _DiagTile(
              icon: Icons.public_rounded,
              title: s.diagCloudflareTitle,
              result: _cloudflare,
              strings: s,
              failHint: s.diagCloudflareHint,
            ),
            const SizedBox(height: 10),
            _DiagTile(
              icon: Icons.vpn_lock_rounded,
              title: s.diagTunnelTitle,
              result: _tunnel,
              strings: s,
              overrideSubtitle: tunnelSubtitle,
              failHint: s.diagTunnelDisconnected,
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        _isRunning
                            ? null
                            : () {
                              HapticFeedback.lightImpact();
                              unawaited(_runAllChecks());
                            },
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: Text(s.diagRunAgain),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.quota_sheet_close),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DiagTile extends StatelessWidget {
  const _DiagTile({
    required this.icon,
    required this.title,
    required this.result,
    required this.strings,
    required this.failHint,
    this.overrideSubtitle,
  });

  final IconData icon;
  final String title;
  final _DiagResult result;
  final SettingsStrings strings;
  final String failHint;
  final String? overrideSubtitle;

  @override
  Widget build(BuildContext context) {
    final textColor = Colours.classicAdabtiveTextColor(context);

    final (Color badgeBg, Color badgeFg, String badgeLabel) = switch (result
        .status) {
      _CheckStatus.pending => (
        Colours.pastelLilacBg,
        Colours.pastelLilacFg,
        strings.diagChecking,
      ),
      _CheckStatus.ok => (
        Colours.pastelMintBg,
        Colours.pastelMintFg,
        result.latencyMs != null
            ? '${strings.diagStatusOk} • ${result.latencyMs} ms'
            : strings.diagStatusOk,
      ),
      _CheckStatus.fail => (
        Colours.pastelRoseBg,
        Colours.pastelRoseFg,
        strings.diagStatusFail,
      ),
      _CheckStatus.idle => (
        Colours.pastelAmberBg,
        Colours.pastelAmberFg,
        strings.diagStatusIdle,
      ),
    };

    final String subtitle =
        overrideSubtitle ??
        switch (result.status) {
          _CheckStatus.pending => strings.diagChecking,
          _CheckStatus.ok => result.detail ?? strings.diagStatusOk,
          _CheckStatus.fail => failHint,
          _CheckStatus.idle => failHint,
        };

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colours.softChipBg(context).withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colours.subtleBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: badgeFg),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 3.5,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (result.status == _CheckStatus.pending)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: SizedBox(
                          width: 10,
                          height: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: badgeFg,
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          switch (result.status) {
                            _CheckStatus.ok => Icons.check_circle_rounded,
                            _CheckStatus.fail => Icons.error_rounded,
                            _ => Icons.hourglass_top_rounded,
                          },
                          size: 12,
                          color: badgeFg,
                        ),
                      ),
                    Text(
                      badgeLabel,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: badgeFg,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: textColor.withValues(alpha: 0.78),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
