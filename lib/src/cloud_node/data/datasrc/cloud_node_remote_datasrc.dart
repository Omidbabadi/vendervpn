import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/enums.dart' show ExecutionMethod;
import 'package:vendervpn/core/errors/exceptions.dart';
import 'package:vendervpn/core/services/device_identity.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';

/// Talks to `provision-or-fetch-node`/`quota-manager` and reads
/// `users_quota` directly.
abstract class CloudNodeRemoteDatasrc {
  const CloudNodeRemoteDatasrc();

  /// The signed-in user's ID, creating an anonymous session if needed.
  Future<String> ensureSignedIn();

  /// Calls `provision-or-fetch-node`. Used on first launch, a missing
  /// cache, or a `configVersion` bump.
  Future<CloudNodeProfile> provisionOrFetch();

  /// Reads `users_quota` directly for the signed-in user. Used on a normal
  /// open when the cached `configVersion` is already current.
  Future<CloudNodeProfile> fetchCachedRow(String userId);

  /// TEMPORARY test grant of the rewarded-ad bonus (no ad verification),
 /// via `quota-manager`'s `/bonus` route.
  ///
  /// [currentLinks]/[currentConfigVersion] are carried over onto the
  /// returned profile: the route's response has no v2rayLinks/configVersion.
  Future<CloudNodeProfile> grantTestBonus(
    String grantId, {
    required List<String> currentLinks,
    required int currentConfigVersion,
  });
}

class CloudNodeRemoteDatasrcImpl implements CloudNodeRemoteDatasrc {
  CloudNodeRemoteDatasrcImpl(
    Client client,
    this._device, {
    required String databaseId,
    required String usersQuotaTableId,
  }) : _account = Account(client),
       _functions = Functions(client),
       _db = TablesDB(client),
       _databaseId = databaseId,
       _usersQuotaTableId = usersQuotaTableId;

  static const _functionId = 'provision-or-fetch-node';
  static const _quotaManagerFunctionId = 'quota-manager';
  static const _timeout = Duration(seconds: 20);
  static const _jsonHeaders = {'content-type': 'application/json'};

  final Account _account;
  final Functions _functions;
  final TablesDB _db;
  final DeviceIdentity _device;
  final String _databaseId;
  final String _usersQuotaTableId;

  @override
  Future<String> ensureSignedIn() async {
    try {
      try {
        return (await _account.get().timeout(_timeout)).$id;
      } on AppwriteException catch (e) {
        if (e.code != 401) rethrow;
      }
      return (await _account.createAnonymousSession().timeout(_timeout)).userId;
    } on ServerException {
      rethrow;
    } on AppwriteException catch (e) {
      throw ServerException(
        message: _sanitizeErrorMessage(e),
        statusCode: e.code ?? 503,
      );
    } on TimeoutException {
      throw const ServerException(message: 'timeout', statusCode: 504);
    } on SocketException catch (e) {
      throw ServerException(
        message: e.message.isNotEmpty ? e.message : 'network_error',
        statusCode: 503,
      );
    } catch (e) {
      throw ServerException(message: e.toString(), statusCode: 500);
    }
  }

  @override
  Future<CloudNodeProfile> provisionOrFetch() async {
    try {
      final execution = await _functions
          .createExecution(
            functionId: _functionId,
            path: '/',
            method: ExecutionMethod.pOST,
            body: jsonEncode({
              'platform': _device.platform,
              'deviceId': await _device.deviceId(),
            }),
            xasync: false,
            headers: _jsonHeaders,
          )
          .timeout(_timeout);

      final status = execution.responseStatusCode;
      final decoded = _decode(execution.responseBody);
      if (status < 200 || status >= 300) {
        throw ServerException(
          message: decoded['error']?.toString() ?? 'http_$status',
          statusCode: status,
        );
      }
      try {
        return CloudNodeProfile.fromServer(decoded, fetchedAt: DateTime.now());
      } catch (_) {
        throw const ServerException(message: 'bad_response', statusCode: 502);
      }
    } on ServerException {
      rethrow;
    } on AppwriteException catch (e) {
      throw ServerException(
        message: _sanitizeErrorMessage(e),
        statusCode: e.code ?? 503,
      );
    } on TimeoutException {
      throw const ServerException(message: 'timeout', statusCode: 504);
    } on SocketException catch (e) {
      throw ServerException(
        message: e.message.isNotEmpty ? e.message : 'network_error',
        statusCode: 503,
      );
    } catch (e) {
      throw ServerException(message: e.toString(), statusCode: 500);
    }
  }

  @override
  Future<CloudNodeProfile> fetchCachedRow(String userId) async {
    try {
      final row = await _db
          .getRow(
            databaseId: _databaseId,
            tableId: _usersQuotaTableId,
            rowId: userId,
          )
          .timeout(_timeout);
      final data = row.data;
      final totalBytes = (data['totalBytes'] as num).toInt();
      final usedBytes = (data['usedBytes'] as num).toInt();
      final rawLinks = data['v2rayLinks'];
      final links =
          rawLinks is String
              ? List<String>.from(jsonDecode(rawLinks) as List)
              : List<String>.from(rawLinks as List);
      final lastResetRaw = data['lastResetAt'];
      return CloudNodeProfile(
        remainingBytes: (totalBytes - usedBytes).clamp(0, totalBytes),
        totalBytes: totalBytes,
        v2rayLinks: links,
        configVersion: (data['configVersion'] as num).toInt(),
        fetchedAt: DateTime.now(),
        bonusQuotaBytes: (data['bonusQuotaBytes'] as num?)?.toInt() ?? 0,
        lastResetAt:
            lastResetRaw is String ? DateTime.tryParse(lastResetRaw) : null,
      );
    } on ServerException {
      rethrow;
    } on AppwriteException catch (e) {
      throw ServerException(
        message: _sanitizeErrorMessage(e),
        statusCode: e.code ?? 503,
      );
    } on TimeoutException {
      throw const ServerException(message: 'timeout', statusCode: 504);
    } on SocketException catch (e) {
      throw ServerException(
        message: e.message.isNotEmpty ? e.message : 'network_error',
        statusCode: 503,
      );
    } catch (_) {
      throw const ServerException(message: 'bad_response', statusCode: 502);
    }
  }

  @override
  Future<CloudNodeProfile> grantTestBonus(
    String grantId, {
    required List<String> currentLinks,
    required int currentConfigVersion,
  }) async {
    try {
      final execution = await _functions
          .createExecution(
            functionId: _quotaManagerFunctionId,
            path: '/bonus',
            method: ExecutionMethod.pOST,
            body: jsonEncode({'grantId': grantId}),
            xasync: false,
            headers: _jsonHeaders,
          )
          .timeout(_timeout);

      final status = execution.responseStatusCode;
      final decoded = _decode(execution.responseBody);
      if (status < 200 || status >= 300) {
        throw ServerException(
          message: decoded['error']?.toString() ?? 'http_$status',
          statusCode: status,
        );
      }
      // quota-manager's /bonus returns { remainingBytes, totalBytes,
      // bonusQuotaBytes } without v2rayLinks/configVersion: merge onto the
      // cached profile so the links/version this device already has stay put.
      try {
        return CloudNodeProfile(
          remainingBytes: (decoded['remainingBytes'] as num).toInt(),
          totalBytes: (decoded['totalBytes'] as num).toInt(),
          v2rayLinks: currentLinks,
          configVersion: currentConfigVersion,
          fetchedAt: DateTime.now(),
          bonusQuotaBytes: (decoded['bonusQuotaBytes'] as num?)?.toInt() ?? 0,
        );
      } catch (_) {
        throw const ServerException(message: 'bad_response', statusCode: 502);
      }
    } on ServerException {
      rethrow;
    } on AppwriteException catch (e) {
      throw ServerException(
        message: _sanitizeErrorMessage(e),
        statusCode: e.code ?? 503,
      );
    } on TimeoutException {
      throw const ServerException(message: 'timeout', statusCode: 504);
    } on SocketException catch (e) {
      throw ServerException(
        message: e.message.isNotEmpty ? e.message : 'network_error',
        statusCode: 503,
      );
    } catch (e) {
      throw ServerException(message: e.toString(), statusCode: 500);
    }
  }

  static String _sanitizeErrorMessage(AppwriteException e) {
    final raw = (e.message ?? e.type ?? '').trim();
    if (raw.isEmpty) return 'Vender servers error';
    final cleaned = raw.replaceAll(
      RegExp('appwrite', caseSensitive: false),
      'Vender servers',
    );
    return cleaned.isEmpty ? 'Vender servers error' : cleaned;
  }

  static DataMap _decode(String body) {
    try {
      final value = jsonDecode(body);
      if (value is Map) return Map<String, dynamic>.from(value);
    } on FormatException {
      // Not JSON: treated as an empty body.
    }
    return const {};
  }
}
