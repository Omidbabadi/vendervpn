import 'package:appwrite/appwrite.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/node_source.dart';
import 'package:vendervpn/core/errors/exceptions.dart';
import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/core/utils/v2ray_import_helper.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/ensure_cloud_node_profile.dart';
import 'package:vendervpn/src/configs/data/datasrc/node_link_converter.dart';
import 'package:vendervpn/src/configs/data/models/config_model.dart';

abstract class ConfigsRemoteDatasrc {
  const ConfigsRemoteDatasrc();
  Future<List<Config>> getConfigs();

  /// Cloud nodes saved by the last successful [getConfigs].
  Future<List<Config>> getCachedConfigs();
}

class ConfigsRemoteDatasrcImpl implements ConfigsRemoteDatasrc {
  const ConfigsRemoteDatasrcImpl(
    this._client,
    this._cache,
    this._converter,
    this._ensureCloudNodeProfile,
  );
  final Client _client;
  final CacheHelper _cache;
  final NodeLinkConverter _converter;

  /// Primary source of cloud links: `provision-or-fetch-node` / `users_quota`.
  /// Falls back to the legacy `Url` table only if this fails, so connectivity
  /// never breaks (see [getConfigs]).
  final EnsureCloudNodeProfile _ensureCloudNodeProfile;

  @override
  Future<List<Config>> getCachedConfigs() async {
    final selectedId = _cache.id;
    final nodeCountries = _cache.nodeCountryMap;
    final configs = <Config>[];
    for (final e in _cache.configs) {
      try {
        configs.add(
          NodeLinkConverter.configFromCacheMap(
            e,
            selectedId: selectedId,
            nodeCountries: nodeCountries,
            defaultImportedFrom: NodeSource.cloudTag,
            defaultDateAdded: '',
          ),
        );
      } catch (err) {
        appLog('Skipping corrupt cached cloud config: $err');
      }
    }
    return configs;
  }

  @override
  Future<List<Config>> getConfigs() async {
    try {
      final cloudConfigs = await _getConfigsFromCloudNode();
      if (cloudConfigs != null) return cloudConfigs;
    } catch (e) {
      appLog('EnsureCloudNodeProfile failed, falling back to Url table: $e');
    }
    return _getConfigsFromLegacyUrlTable();
  }

  /// Primary path: personalized links from `provision-or-fetch-node` /
  /// `users_quota`. Returns null (never throws) when the profile has no
  /// usable links yet, so the caller falls back to the legacy table.
  Future<List<Config>?> _getConfigsFromCloudNode() async {
    final result = await _ensureCloudNodeProfile();
    final profile = result.fold((failure) {
      debugPrint('[CloudNode] EnsureCloudNodeProfile failed: $failure');
      return null;
    }, (p) => p);
    if (profile == null) return null;
    if (profile.v2rayLinks.isEmpty) {
      debugPrint('[CloudNode] Profile has no v2rayLinks (configVersion=${profile.configVersion})');
      return null;
    }

    final parsedModels = await _converter.parseLinksToConfigs(
      links: profile.v2rayLinks,
      importedFrom: NodeSource.cloudTag,
      createdAt: profile.fetchedAt?.toIso8601String(),
    );
    debugPrint(
      '[CloudNode] profile.v2rayLinks=${profile.v2rayLinks.length} '
      'parsedModels=${parsedModels.length}',
    );
    if (parsedModels.isEmpty) return null;

    final labeledModels = _withCloudRemarks(parsedModels);

    final cacheConfig = [for (final model in labeledModels) model.toMap(model)];
    await _cache.cacheConfigs(cacheConfig);
    return labeledModels.cast<Config>();
  }

  /// Relabels cloud configs as `Vender #<n> <ISO> <FLAG>` (or just
  /// `Vender #<n>` with no flag), never the raw `deviceHash`/uuid remark
  /// baked into the shared link template.
  List<ConfigModel> _withCloudRemarks(List<ConfigModel> models) {
    return [
      for (var i = 0; i < models.length; i++)
        models[i].copyWith(remark: _cloudRemark(index: i + 1, model: models[i])),
    ];
  }

  String _cloudRemark({required int index, required ConfigModel model}) {
    final flag = _extractFlagEmoji(model.remark);
    final iso = V2rayImportHelper.countryFromRemarkFlag(model.remark);
    if (flag != null && iso != null) {
      return 'Vender #$index $iso $flag';
    }
    return 'Vender #$index';
  }

  /// The first flag emoji (pair of Unicode regional indicator symbols,
  /// U+1F1E6-U+1F1FF) found in [remark], or null.
  String? _extractFlagEmoji(String? remark) {
    if (remark == null || remark.isEmpty) return null;
    bool isRegional(int r) => r >= 0x1F1E6 && r <= 0x1F1FF;
    final runes = remark.runes.toList();
    for (var i = 0; i < runes.length - 1; i++) {
      if (isRegional(runes[i]) && isRegional(runes[i + 1])) {
        return String.fromCharCodes([runes[i], runes[i + 1]]);
      }
    }
    return null;
  }

  Future<List<Config>> _getConfigsFromLegacyUrlTable() async {
    final TablesDB tablesDB = TablesDB(_client);
    final List<Map<String, String>> cacheConfig = [];
    final List<ConfigModel> allConfigs = [];

    try {
      final response = await tablesDB.listRows(
        databaseId: '6b071b2200201ca27bcb',
        tableId: '6b071b3e001bb7849d16',
      );
      if (response.rows.isEmpty) {
        throw const ServerException(
          message: 'No Configs Found',
          statusCode: 404,
        );
      }

      for (final row in response.rows) {
        final rawData = row.data;
        final dynamic rawLinksField =
            rawData['v2raylinks'] ??
            rawData['v2rayLinks'] ??
            rawData['v2ray_links'] ??
            rawData['url'];

        final List<String> extractedLinks = [];
        if (rawLinksField is List) {
          for (final item in rawLinksField) {
            if (item != null) {
              extractedLinks.addAll(
                V2rayImportHelper.extractLinksFromPayload(item.toString()),
              );
            }
          }
        } else if (rawLinksField != null) {
          extractedLinks.addAll(
            V2rayImportHelper.extractLinksFromPayload(rawLinksField.toString()),
          );
        }

        final createdAt =
            (rawData['createdAt'] ??
                    rawData['created_at'] ??
                    rawData['\$createdAt'] ??
                    row.$createdAt)
                .toString();

        final parsedModels = await _converter.parseLinksToConfigs(
          links: extractedLinks,
          importedFrom: NodeSource.cloudTag,
          forcedIdPrefix: row.$id,
          createdAt: createdAt,
        );

        for (final model in parsedModels) {
          cacheConfig.add(model.toMap(model));
          allConfigs.add(model);
        }
      }

      if (allConfigs.isEmpty) {
        throw const ServerException(
          message: 'No valid V2Ray links found in server response',
          statusCode: 404,
        );
      }

      await _cache.cacheConfigs(cacheConfig);
      return allConfigs.cast<Config>();
    } on ServerException {
      rethrow;
    } catch (e) {
      appLog('ConfigsRemoteDatasrcImpl error: $e');
      throw const ServerException(
        message: 'Getting Configs From Server Failed',
        statusCode: 500,
      );
    }
  }
}
