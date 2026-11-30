# VenderVPN — Project Guide

See [ARCHITECTURE.md](ARCHITECTURE.md) for the Appwrite backend (`vender.flutterdevs.top/v1`), `node-22` functions (`provision-or-fetch-node`, `sync-traffic-cron`, `quota-manager`), and 3x-ui integration boundaries.

## Architecture & Stack
- **Framework:** Flutter with Clean Architecture (`domain` / `data` / `presentation`) per feature under `lib/src/`.
- **State & DI:** Riverpod (`@riverpod` code generation via `build_runner`), `fpdart` (`Either`), and `get_it` (`lib/core/services/injection_container.main.dart`).
- **VPN Core:** `flutter_v2ray_client` (`getServerDelay()`, connect/disconnect) + custom canvas orb (`_WavyAiTalkingSpherePainter`).
- **Security Boundary:** Never call 3x-ui directly from Flutter or bundle panel secrets in the client.

## Key Feature Modules & Boundaries
- **Cloud vs. Local Isolation (`lib/src/configs/`, `lib/src/nodes/`):**
  - Cloud configs are tagged `NodeSource.cloudTag` and stored separately from user-imported configs (`LocalNodesRepo`). Never mix them.
  - Cloud Nodes are grouped by ISO country code via `CloudLocationGroup` (`lib/src/nodes/presentation/models/cloud_location_group.dart`), which runs parallel `getServerDelay()` probes (`Future.wait`) on tap and connects to the fastest responsive node.
- **CDN Clean IP Scanner (`lib/src/cdn_scanner/`):**
  - Standalone, provider-extensible module (`CdnProviderRegistry` starting with Cloudflare; designed for Fastly/other CDNs later) with `ConnectionMode.normal` and `ConnectionMode.aggressive`.
  - CIDR sources sit behind `CdnCidrSource` (currently `BundledCdnCidrSource`, replaceable with remote/user lists later).
- **UI & Orb Rules:**
  - Keep the orb's core geometry and wave physics intact; only adjust colors or intensity parameters when representing states or `ConnectionMode`.

## Verification & Tool Rules
- When using Claude Code over proxy bridges, invoke **one tool per turn** (never parallel batch tool calls).
- If `@riverpod` or generated files change, run `dart run build_runner build --delete-conflicting-outputs`.
- Always run `dart analyze .` and ensure `No issues found!` before finishing any task.
