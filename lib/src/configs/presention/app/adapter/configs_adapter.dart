import 'dart:io';

import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/src/configs/domain/usecases/get_cached_configs.dart';
import 'package:vendervpn/src/configs/domain/usecases/get_configs.dart';

import '../../../../../core/services/injection_container.dart';
import '../../../../../core/utils/core_utils.dart';
import '../../../../../l10n/app_localizations.dart';

part 'configs_adapter.g.dart';
part 'configs_state.dart';

class ConfigErrorNotice {
  const ConfigErrorNotice({required this.id, required this.message});

  final int id;
  final String message;
}

class ConfigErrorNoticeNotifier extends Notifier<ConfigErrorNotice?> {
  int _seq = 0;

  @override
  ConfigErrorNotice? build() => null;

  void report(String message) {
    _seq++;
    state = ConfigErrorNotice(id: _seq, message: message);
  }

  void clear(int id) {
    if (state?.id == id) state = null;
  }
}

/// One-shot, non-blocking notification for backend config fetch errors so
/// UI surfaces a SnackBar without altering app routing or VPN/config state.
final configErrorNoticeProvider =
    NotifierProvider<ConfigErrorNoticeNotifier, ConfigErrorNotice?>(
      ConfigErrorNoticeNotifier.new,
    );

@Riverpod(keepAlive: true)
class ConfigsAdapter extends _$ConfigsAdapter {
  @override
  ConfigsState build() {
    _getConfigs = sl<GetConfigs>();
    _getCachedConfigs = sl<GetCachedConfigs>();
    return ConfigsInitial();
  }

  late GetConfigs _getConfigs;
  late GetCachedConfigs _getCachedConfigs;
  final _cacheHelper = sl<CacheHelper>();

  Future<void> getConfigs({bool isManualRefresh = false}) async {
    if (!Platform.isAndroid) return;
    final previousState = state;
    state = const ConfigsLoading();
    final result = await _getConfigs.call();
    if (!ref.mounted) return;
    await result.fold(
      (l) async {
        // Offline / provisioning failure fallback: never block routing or
        // disrupt local-node users. Serve cached cloud configs or local
        // configs silently, and notify via SnackBar only when the user has
        // no nodes at all or explicitly tapped manual Cloud Sync.
        final cachedResult = await _getCachedConfigs.call();
        if (!ref.mounted) return;
        final cachedCloud = cachedResult.fold(
          (_) => const <Config>[],
          (configs) => configs,
        );
        final localConfigs = ref.read(localConfigsListProvider);

        if (cachedCloud.isNotEmpty) {
          ref.read(currentConfigsListProvider.notifier).setConfigs(cachedCloud);
          final allAvailable = [...cachedCloud, ...localConfigs];
          final selected = allAvailable.firstWhere(
            (c) => c.id == _cacheHelper.id,
            orElse: () => allAvailable.first,
          );
          ref
              .read(currentConfigProvider.notifier)
              .getCachedSelctedConfig(selected);
          state = ConfigsLoaded(cachedCloud);
          if (isManualRefresh) {
            ref.read(configErrorNoticeProvider.notifier).report(l.message);
          }
          return;
        }

        if (localConfigs.isNotEmpty) {
          final selectedLocal = localConfigs.firstWhere(
            (c) => c.id == _cacheHelper.id,
            orElse: () => localConfigs.first,
          );
          ref
              .read(currentConfigProvider.notifier)
              .getCachedSelctedConfig(selectedLocal);
          state = ConfigsLoaded(localConfigs);
          if (isManualRefresh) {
            ref.read(configErrorNoticeProvider.notifier).report(l.message);
          }
          return;
        }

        state =
            previousState is ConfigsLoaded
                ? previousState
                : const ConfigsLoaded(<Config>[]);
        ref.read(configErrorNoticeProvider.notifier).report(l.message);
      },
      (r) async {
        ref.read(currentConfigsListProvider.notifier).setConfigs(r);
        final localConfigs = ref.read(localConfigsListProvider);
        final allAvailable = [...r, ...localConfigs];
        if (allAvailable.isNotEmpty) {
          final cachedConfig = allAvailable.firstWhere(
            (config) => config.id == _cacheHelper.id,
            orElse: () => allAvailable.first,
          );
          ref
              .read(currentConfigProvider.notifier)
              .getCachedSelctedConfig(cachedConfig);
        }
        state = ConfigsLoaded(r);
      },
    );
  }

  Future<void> importFromClipboard(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final uiState = ref.read(nodesViewUiStateProvider);
    if (uiState.isImporting) return;
    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final localConfigsNotifier = ref.read(localConfigsListProvider.notifier);
    uiNotifier.setImporting(true);
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) {
        if (!context.mounted) return;
        CoreUtils.showSnackBar(
          context,
          true,
          title: l10n.clipboard_empty_title,
          message: l10n.clipboard_empty_msg,
        );
        return;
      }

      final count = await localConfigsNotifier.importFromRawPayload(
        text,
        source: 'clipboard',
      );
      if (!context.mounted) return;
      if (count > 0) {
        CoreUtils.showSnackBar(
          context,
          false,
          title: l10n.nodes_imported_title,
          message: '${l10n.nodes_imported_msg} ($count)',
        );
      } else {
        CoreUtils.showSnackBar(
          context,
          true,
          title: l10n.invalid_format_title,
          message: l10n.invalid_format_msg,
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      CoreUtils.showSnackBar(
        context,
        true,
        title: l10n.import_failed_title,
        message: e.toString(),
      );
    } finally {
      uiNotifier.setImporting(false);
    }
  }
}
