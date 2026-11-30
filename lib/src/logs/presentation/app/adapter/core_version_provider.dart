import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/connection/domain/usecase/engine_logs.dart';

/// The bundled Xray core's version, read once. Null while loading or when the
/// plugin can't report it.
final coreVersionProvider = FutureProvider<String?>(
  (ref) => sl<GetCoreVersion>().call(),
);
