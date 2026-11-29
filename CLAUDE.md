# VenderVPN — Claude Code Project Guide

See [ARCHITECTURE.md](ARCHITECTURE.md) for the complete end-to-end client, Appwrite, and 3x-ui architecture.

## Stack & Conventions
- **Framework:** Flutter (Clean Architecture + Riverpod with `@riverpod` code generation via `build_runner`, `fpdart` `Either`, `get_it` DI in `lib/core/services/injection_container.main.dart`).
- **VPN Core:** `flutter_v2ray_client` (VLESS/VMess/Trojan/WireGuard) + custom orb UI (`lib/src/`).
- **Backend:** Self-hosted Appwrite (`https://vender.flutterdevs.top/v1`) + `node-22` functions (`functions/*`). Never call 3x-ui directly from Flutter.
- **Node Isolation:** Cloud configs (`NodeSource.cloudTag`) and user-imported configs (`LocalNodesRepo`) must remain strictly separated in both storage and UI behavior.

## Tool & Execution Rules
- **Single Tool Call Per Turn:** Always invoke tools one at a time (1 `Read`, `Edit`, `Write`, or `Bash` call per turn—never parallel batch tool calls) to prevent local proxy argument-encoding errors.
- **Verification:** Run `dart run build_runner build --delete-conflicting-outputs` if any `@riverpod` or generated files change, and always verify with `flutter analyze` before finishing.
