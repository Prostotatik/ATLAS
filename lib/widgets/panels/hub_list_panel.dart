import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/hub.dart';
import '../../providers/app_state.dart';
import '../../utils/constants.dart';
import '../draggable_panel.dart';
import 'hub_detail_panel.dart';

class HubListPanel extends StatelessWidget {
  final double initialX;
  final double initialY;

  const HubListPanel({
    super.key,
    this.initialX = 16,
    this.initialY = 16,
  });

  @override
  Widget build(BuildContext context) {
    return DraggablePanel(
      title: 'HUBS',
      icon: Icons.hub_outlined,
      initialX: initialX,
      initialY: initialY,
      width: 300,
      maxHeight: 500,
      child: Consumer<AppState>(
        builder: (context, state, _) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildAddButton(context, state),
              if (state.hubs.isEmpty) _buildEmptyState(),
              if (state.hubs.isNotEmpty)
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: state.hubs.length,
                    itemBuilder: (ctx, i) =>
                        _buildHubTile(context, state, state.hubs[i]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAddButton(BuildContext context, AppState state) {
    return InkWell(
      onTap: () {
        final hub = state.addHub();
        state.selectHub(hub);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppColors.border, width: 0.5),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(Icons.add, size: 16, color: AppColors.accent),
            ),
            const SizedBox(width: 10),
            const Text(
              'Add New Hub',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(Icons.hub_outlined, size: 40, color: AppColors.textMuted),
          SizedBox(height: 12),
          Text(
            'No hubs configured',
            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          SizedBox(height: 4),
          Text(
            'Add a hub to start monitoring',
            style: TextStyle(color: AppColors.textMuted, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildHubTile(BuildContext context, AppState state, Hub hub) {
    final isSelected = state.selectedHub?.id == hub.id;
    final status = state.visualStatusForHub(hub);
    final statusColor = switch (status) {
      HubVisualStatus.aiConnected => AppColors.accent,
      HubVisualStatus.auto => AppColors.success,
      HubVisualStatus.aiNoData => AppColors.danger,
      HubVisualStatus.noMac => AppColors.textMuted,
    };
    return InkWell(
      onTap: () {
        state.selectHub(hub);
        _showHubDetail(context, hub);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.accent.withValues(alpha: 0.1)
              : Colors.transparent,
          border: Border(
            left: BorderSide(
              color: isSelected ? AppColors.accent : Colors.transparent,
              width: 2,
            ),
            bottom: const BorderSide(color: AppColors.border, width: 0.5),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: statusColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hub.name,
                    style: TextStyle(
                      color: isSelected
                          ? AppColors.accent
                          : AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${hub.trafficLightCount} lights · ${hub.controlMode.name.toUpperCase()} · ${hub.macAddress.isEmpty ? "No MAC" : hub.macAddress}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 16,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  void _showHubDetail(BuildContext context, Hub hub) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => HubDetailPanel(hub: hub),
    );
  }
}
