import 'package:flutter/material.dart';
import 'package:flutter_bounceable/flutter_bounceable.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/widgets/dot_matrix_text.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/nodes/presentation/models/cloud_location_group.dart';

enum _CloudLocationAction { ping, scanMode }

/// One compact tile per [CloudLocationGroup] in the Cloud Nodes tab, e.g.
/// "🇺🇸 United States" with a `<n> nodes` subtitle, latency pill, and
/// trailing overflow menu (Ping / CDN Scan Mode).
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
  final bool isSelected;
  final bool isConnectedHere;
  final bool isTesting;
  final bool isBusy;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onTestPing;
  final bool isAggressiveMode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);
    final nodeCount = group.nodes.length;
    final hasMenuActions = onTestPing != null || onLongPress != null;

    return Bounceable(
      onTap: isBusy ? null : onTap,
      onLongPress: isBusy ? null : onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(bottom: 6),
        padding: EdgeInsetsDirectional.fromSTEB(
          10,
          8,
          hasMenuActions ? 4 : 10,
          8,
        ),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(15),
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
            // Compact Flag Avatar
            Container(
              width: 34,
              height: 34,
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
                      ? Text(
                        group.flagEmoji,
                        style: const TextStyle(fontSize: 16),
                      )
                      : Icon(
                        Icons.public_rounded,
                        size: 17,
                        color: textColor.withValues(alpha: 0.65),
                      ),
            ),
            const SizedBox(width: 10),

            // Country Name + Node Count / Mode indicator
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          group.countryName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: textColor,
                          ),
                        ),
                      ),
                      if (isAggressiveMode) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colours.pastelRoseBg,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            'CDN+',
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: Colours.pastelRoseFg,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isTesting
                        ? l10n.finding_fastest_server
                        : '$nodeCount ${nodeCount == 1 ? 'node' : 'nodes'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color:
                          isTesting ? Colours.orbEmerald : Colours.subtitleGrey,
                    ),
                  ),
                ],
              ),
            ),

            // Compact Latency Indicator
            if (isTesting)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: Colours.orbEmerald,
                  ),
                ),
              )
            else if (group.bestPingMs != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: Colours.pastelMintBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isConnectedHere) ...[
                      const Icon(
                        Icons.bolt_rounded,
                        size: 12,
                        color: Colours.orbEmerald,
                      ),
                      const SizedBox(width: 2),
                    ],
                    DotMatrixText(
                      text: '${group.bestPingMs}',
                      dotSize: 1.4,
                      dotSpacing: 0.6,
                      charSpacing: 2.0,
                      activeColor: Colours.pastelMintFg,
                    ),
                    const SizedBox(width: 2.5),
                    const Text(
                      'ms',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: Colours.pastelMintFg,
                      ),
                    ),
                  ],
                ),
              ),

            // Trailing Dropdown Menu (Ping / CDN Mode)
            if (hasMenuActions)
              PopupMenuButton<_CloudLocationAction>(
                enabled: !isBusy,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 164),
                color: surfaceColor,
                elevation: 6,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: Colours.subtleBorder(context)),
                ),
                icon: SizedBox(
                  width: 30,
                  height: 34,
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 18,
                    color: textColor.withValues(alpha: 0.65),
                  ),
                ),
                onSelected: (action) {
                  switch (action) {
                    case _CloudLocationAction.ping:
                      onTestPing?.call();
                    case _CloudLocationAction.scanMode:
                      onLongPress?.call();
                  }
                },
                itemBuilder:
                    (_) => [
                      if (onTestPing != null)
                        PopupMenuItem<_CloudLocationAction>(
                          value: _CloudLocationAction.ping,
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.network_check_rounded,
                                size: 16,
                                color: Colours.orbEmerald,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                l10n.node_ping_action,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: textColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (onLongPress != null)
                        PopupMenuItem<_CloudLocationAction>(
                          value: _CloudLocationAction.scanMode,
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.radar_rounded,
                                size: 16,
                                color: Colours.orbViolet,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                l10n.cdn_mode_sheet_title,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: textColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
              ),
          ],
        ),
      ),
    );
  }
}
