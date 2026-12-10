import 'package:flutter/material.dart';
import 'package:flutter_bounceable/flutter_bounceable.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/widgets/dot_matrix_text.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/nodes/presentation/models/cloud_location_group.dart';

/// One tile per [CloudLocationGroup] in the Cloud Nodes tab, e.g.
/// "🇺🇸 United States" with a `<n> nodes` subtitle and an active/best
/// latency badge. Tapping it tests and connects the fastest node in the
/// group; see `NodesView._connectToFastestInLocation`.
class CloudLocationTile extends StatelessWidget {
  const CloudLocationTile({
    super.key,
    required this.group,
    required this.isConnectedHere,
    required this.isSelected,
    required this.isTesting,
    required this.isBusy,
    required this.onTap,
    this.onLongPress,
    this.onTestPing,
    this.isAggressiveMode = false,
  });

  final CloudLocationGroup group;

  /// The user tapped this location; the connection button will connect its
  /// fastest node.
  final bool isSelected;

  /// The active tunnel's node belongs to this location right now.
  final bool isConnectedHere;

  /// This location's fastest-node probe is running right now.
  final bool isTesting;

  /// Some other tile's probe is running, or the tunnel is mid-connect —
  /// taps are ignored while busy.
  final bool isBusy;

  final VoidCallback onTap;

  /// Opens the Normal/Aggressive mode selector sheet. Only wired when
  /// [CloudLocationGroup.hasCdnConfig] is true.
  final VoidCallback? onLongPress;

  /// Tapping the ping / network icon re-tests this location's nodes without
  /// selecting the tile.
  final VoidCallback? onTestPing;

  /// Shows a small badge when Aggressive mode is active for this
  /// CDN-capable location.
  final bool isAggressiveMode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);
    final nodeCount = group.nodes.length;

    return Bounceable(
      onTap: isBusy ? null : onTap,
      onLongPress: isBusy ? null : onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color:
                (isConnectedHere || isSelected)
                    ? Colours.orbEmerald.withValues(alpha: 0.65)
                    : Colours.subtleBorder(context),
            width: (isConnectedHere || isSelected) ? 1.5 : 1.0,
          ),
          boxShadow: Colours.softCardShadow(context),
        ),
        child: Row(
          children: [
            // Flag Avatar
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colours.softChipBg(context),
                border: Border.all(
                  color:
                      (isConnectedHere || isSelected)
                          ? Colours.orbEmerald
                          : Colours.subtleBorder(context),
                ),
              ),
              alignment: Alignment.center,
              child:
                  group.flagEmoji.isNotEmpty
                      ? Text(group.flagEmoji, style: const TextStyle(fontSize: 20))
                      : Icon(
                        Icons.public_rounded,
                        size: 20,
                        color: textColor.withValues(alpha: 0.65),
                      ),
            ),
            const SizedBox(width: 12),

            // Country Name + Node Count
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.countryName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isTesting
                        ? l10n.finding_fastest_server
                        : '$nodeCount ${nodeCount == 1 ? 'node' : 'nodes'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color:
                          isTesting
                              ? Colours.orbEmerald
                              : Colours.subtitleGrey,
                    ),
                  ),
                ],
              ),
            ),

            // Active / Best Latency Badge
            if (isTesting)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2.0,
                  color: Colours.orbEmerald,
                ),
              )
            else if (group.bestPingMs != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isConnectedHere) ...[
                    const Icon(
                      Icons.bolt_rounded,
                      size: 14,
                      color: Colours.orbEmerald,
                    ),
                    const SizedBox(width: 3),
                  ],
                  DotMatrixText(
                    text: '${group.bestPingMs}',
                    dotSize: 1.5,
                    dotSpacing: 0.6,
                    charSpacing: 2.2,
                    activeColor: Colours.pastelMintFg,
                  ),
                  const SizedBox(width: 3),
                  const Text(
                    'ms',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: Colours.pastelMintFg,
                    ),
                  ),
                ],
              )
            else
              Semantics(
                button: true,
                label: l10n.node_ping_action,
                child: Tooltip(
                  message: l10n.node_ping_action,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: (isBusy || onTestPing == null) ? null : onTestPing,
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Icon(
                          Icons.network_check_rounded,
                          size: 19,
                          color: Colours.subtitleGrey,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
