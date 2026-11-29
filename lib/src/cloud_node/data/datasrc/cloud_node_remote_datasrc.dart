import 'dart:async';
import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/enums.dart' show ExecutionMethod;
import 'package:vendervpn/core/errors/exceptions.dart';
import 'package:vendervpn/core/services/device_identity.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';

/// Talks to `provision-or-fetch-node` and reads `users_quota` directly.
///
/// NOTE: as of the last manual verification, a brand-new anonymous session
/// calling `provision-or-fetch-node` got `401 {"error":"unauthenticated"}`
/// from the function itself — it only trusts the gateway-set
/// `x-appwrite-user-id` header (correctly: it must not fall back to a
/// client-supplied user id). Whether the Dart `appwrite` SDK's session
/// forwards that header the same way the already-working `quota` function
/// relies on (see `usage_quota_remote_datasrc.dart`) needs to be confirmed
/// against the real backend before relying on this path end-to-end.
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
      return (await _account.get().timeout(_timeout)).$id;
    } on AppwriteException catch (e) {
      if (e.code != 401) rethrow;
    }
    return (await _account.createAnonymousSession().timeout(_timeout)).userId;
  }

  @override
  Future<CloudNodeProfile> provisionOrFetch() async {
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
      final links = List<String>.from(jsonDecode(data['v2rayLinks'] as String));
      return CloudNodeProfile(
        remainingBytes: (totalBytes - usedBytes).clamp(0, totalBytes),
        totalBytes: totalBytes,
        v2rayLinks: links,
        configVersion: (data['configVersion'] as num).toInt(),
        fetchedAt: DateTime.now(),
      );
    } on AppwriteException catch (e) {
      throw ServerException(
        message: e.message ?? e.type ?? 'appwrite_error',
        statusCode: e.code ?? 503,
      );
    } on TimeoutException {
      throw const ServerException(message: 'timeout', statusCode: 504);
    } catch (_) {
      throw const ServerException(message: 'bad_response', statusCode: 502);
    }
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
