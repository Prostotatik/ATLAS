import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/notification_item.dart';
import '../../providers/app_state.dart';
import '../../utils/constants.dart';
import '../draggable_panel.dart';

class NotificationsPanel extends StatelessWidget {
  const NotificationsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return DraggablePanel(
      title: 'NOTIFICATIONS',
      icon: Icons.notifications_outlined,
      initialX: size.width - 350,
      initialY: 16,
      width: 330,
      maxHeight: 380,
      initiallyCollapsed: true,
      child: Consumer<AppState>(
        builder: (context, state, _) {
          if (state.notifications.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'No notifications yet',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              ),
            );
          }
          return ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: state.notifications.length,
            itemBuilder: (ctx, i) =>
                _buildNotification(state.notifications[i]),
          );
        },
      ),
    );
  }

  Widget _buildNotification(NotificationItem item) {
    final (Color color, IconData icon) = switch (item.severity) {
      NotificationSeverity.info => (AppColors.accent, Icons.info_outline),
      NotificationSeverity.warning =>
        (AppColors.warning, Icons.warning_amber_rounded),
      NotificationSeverity.critical =>
        (AppColors.danger, Icons.error_outline),
    };

    final timeStr = DateFormat('HH:mm:ss').format(item.timestamp);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.border, width: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      timeStr,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  item.message,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
