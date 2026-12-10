import 'dart:io';

import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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

  Future<void> getConfigs() async {
    if (!Platform.isAndroid) return;
    state = const ConfigsLoading();
    final result = await _getConfigs.call();
    if (!ref.mounted) return;
    await result.fold(
      (l) async {
        // Offline / provisioning failure fallback: serve previously cached
        // cloud configs first, then user-imported local configs.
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
          return;
        }
        state = ConfigsError(l.message);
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
