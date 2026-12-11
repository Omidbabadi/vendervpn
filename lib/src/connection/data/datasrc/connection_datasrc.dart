import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_v2ray_client/flutter_v2ray.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/entities/vpn_service_state.dart';
import 'package:vendervpn/core/common/entities/vpn_status.dart';
import 'package:vendervpn/core/common/singelton/core.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/connection/data/datasrc/v2ray_config_patcher.dart';
import 'package:vendervpn/src/connection/data/models/vpn_status_mapper.dart';

import '../../../../core/errors/exceptions.dart';
import '../../../../core/utils/consts.dart';
import 'package:vendervpn/core/utils/app_log.dart';

abstract class ConnectionDatasrc {
  const ConnectionDatasrc();

  Future<void> initialize();
  Future<void> connect(
    String config,
    String remark,
    bool proxyOnly,
    List<String>? bypassSubnets,
    List<String>? blockedApps, {
    List<String>? allowedApplications,
    bool excludeSelf = false,
    int trafficLimitBytes = 0,
  });
  Future<void> disconnect();
  Future<int> ping(String config);
  Future<bool> requestPermission();

  /// Every status update from the plugin, mapped to [VpnStatus] and
  /// delivered synchronously.
  Stream<VpnStatus> get statusStream;

  /// The last status the plugin reported.
  VpnStatus get currentStatus;

  /// Whether the native service is really running, or null if that can't be
  /// asked (older plugin build, unsupported platform).
  Future<VpnServiceState?> getServiceState();

  /// The core's recent log lines, oldest first. Empty where the plugin has no
  /// log support (iOS) or on any error.
  Future<List<String>> getLogs();

  /// Clears the core's log buffer. False where unsupported.
  Future<bool> clearLogs();

  /// The bundled Xray core's version string, or null if it can't be read.
  Future<String?> getCoreVersion();
}

class ConnectionDatasrcImpl implements ConnectionDatasrc {
  /// [status] is fed by the plugin's `onStatusChanged` callback (see the DI
  /// setup); this class turns it into a stream of domain entities.
  ConnectionDatasrcImpl(
    this._v2ray,
    this._status, {
    CacheHelper? cacheHelper,
  }) : _cacheHelper = cacheHelper {
    _status.addListener(_forward);
  }

  final V2ray _v2ray;
  final ValueNotifier<V2RayStatus> _status;
  final CacheHelper? _cacheHelper;
  bool _isInitialized = false;

  CacheHelper? _resolveCacheHelper() {
    if (_cacheHelper != null) return _cacheHelper;
    return sl.isRegistered<CacheHelper>() ? sl<CacheHelper>() : null;
  }

  String _applyRoutingPatches(String config) {
    final cache = _resolveCacheHelper();
    if (cache == null) return config;
    return V2rayConfigPatcher.patch(
      config,
      directIran: cache.directIranEnabled,
      dnsPreset: cache.dnsPreset,
      tlsFragment: cache.tlsFragmentEnabled,
      tlsFragmentPreset: cache.tlsFragmentPreset,
      customFragmentPackets: cache.tlsFragmentPackets,
      customFragmentLength: cache.tlsFragmentLength,
      customFragmentInterval: cache.tlsFragmentInterval,
    );
  }

  // Sync so listeners see every update in order, exactly as the plugin sent
  // them (the cloud usage meter counts deltas between updates).
  final _controller = StreamController<VpnStatus>.broadcast(sync: true);

  void _forward() => _controller.add(_status.value.toEntity());

  @override
  Stream<VpnStatus> get statusStream => _controller.stream;

  @override
  VpnStatus get currentStatus => _status.value.toEntity();

  @override
  Future<bool> requestPermission() async {
    try {
      final per = await _v2ray.requestPermission();
      if (per == false) {
        throw ConnectionException(message: 'Permission Denied', ping: -1);
      } else {
        return per;
      }
    } on ConnectionException {
      rethrow;
    } catch (e, s) {
      appLogStack(stackTrace: s);

      throw ConnectionException(message: 'Error: ${e.toString()}', ping: -1);
    }
  }

  @override
  Future<void> initialize() async {
    if (_isInitialized) return;
    try {
      await _v2ray.initialize(
        notificationIconResourceType: 'mipmap',
        notificationIconResourceName: 'ic_launcher',
      );
      _isInitialized = true;
    } on ConnectionException {
      rethrow;
    } catch (e, s) {
      appLogStack(stackTrace: s);

      throw const ConnectionException(
        message: 'There Was An Error While Connecting',
        ping: -1,
      );
    }
  }

  @override
  Future<int> ping(String config) async {
    try {
      final patchedConfig = _applyRoutingPatches(config);
      final ping = await _v2ray.getServerDelay(config: patchedConfig);
      if (ping == -1) {
        throw ConnectionException(
          message:
              "Server Is Unreachable \n Please Choose Another Server Or Check Your Network",
          ping: -1,
        );
      }
      return ping;
    } on ConnectionException {
      rethrow;
    } catch (e, s) {
      appLogStack(stackTrace: s);

      throw const ConnectionException(
        message: 'There Was An Error While Connecting',
        ping: -1,
      );
    }
  }

  @override
  Future<void> connect(
    String config,
    String remark,
    bool proxyOnly,
    List<String>? bypassSubnets,
    List<String>? blockedApps, {
    List<String>? allowedApplications,
    bool excludeSelf = false,
    int trafficLimitBytes = 0,
  }) async {
    var markedConnected = false;
    try {
      final patchedConfig = _applyRoutingPatches(config);
      final ping = await _v2ray.getServerDelay(config: patchedConfig);

      if (ping == -1) {
        throw ConnectionException(
          message:
              "Server Is Unreachable \n Please Choose Another Server Or Check Your Network",
          ping: -1,
        );
      }

      final effectiveSubnets =
          (bypassSubnets != null && bypassSubnets.isNotEmpty)
              ? bypassSubnets
              : Constants.subnets;

      markedConnected = true;
      Cache.instance.setVpnDisconnected(false);
      await _v2ray.startV2Ray(
        remark: remark,
        config: patchedConfig,
        blockedApps: blockedApps,
        allowedApplications: allowedApplications,
        excludeSelf: excludeSelf,
        bypassSubnets: effectiveSubnets,
        proxyOnly: proxyOnly,
        notificationDisconnectButtonName: 'Disconnect $remark',
        trafficLimitBytes: trafficLimitBytes,
      );
    } on ConnectionException {
      if (markedConnected) Cache.instance.setVpnDisconnected(true);
      rethrow;
    } catch (e, s) {
      if (markedConnected) Cache.instance.setVpnDisconnected(true);
      appLogStack(stackTrace: s);

      throw const ConnectionException(
        message: 'There Was An Error While Connecting',
        ping: -1,
      );
    }
  }

  @override
  Future<void> disconnect() async {
    Cache.instance.setVpnDisconnected(true);
    _status.value = V2RayStatus();
    await _v2ray.stopV2Ray();
    _status.value = V2RayStatus();
  }

  @override
  Future<List<String>> getLogs() async {
    try {
      return await _v2ray.getLogs();
    } catch (e, s) {
      appLogStack(stackTrace: s, label: 'getLogs failed: $e');
      return const [];
    }
  }

  @override
  Future<String?> getCoreVersion() async {
    try {
      final version = (await _v2ray.getCoreVersion()).trim();
      return version.isEmpty ? null : version;
    } catch (e, s) {
      appLogStack(stackTrace: s, label: 'getCoreVersion failed: $e');
      return null;
    }
  }

  @override
  Future<bool> clearLogs() async {
    try {
      return await _v2ray.clearLogs();
    } catch (e, s) {
      appLogStack(stackTrace: s, label: 'clearLogs failed: $e');
      return false;
    }
  }

  @override
  Future<VpnServiceState?> getServiceState() async {
    try {
      final state = await _v2ray.getServiceState();
      return state.toEntity();
    } catch (e, s) {
      appLogStack(stackTrace: s, label: 'getServiceState failed: $e');
      return null;
    }
  }
}
