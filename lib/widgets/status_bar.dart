import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../utils/constants.dart';

class StatusBar extends StatefulWidget {
  const StatusBar({super.key});

  @override
  State<StatusBar> createState() => _StatusBarState();
}

class _StatusBarState extends State<StatusBar> {
  late Timer _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PointerInterceptor(
      child: Container(
      height: 32,
      decoration: const BoxDecoration(
        color: AppColors.statusBarBackground,
        border: Border(
          top: BorderSide(color: AppColors.panelBorder, width: 1),
        ),
      ),
      child: Consumer<AppState>(
        builder: (context, state, _) {
          return Row(
            children: [
              _buildLeftSection(state),
              const Spacer(),
              _buildCenterSection(),
              const Spacer(),
              _buildRightSection(state),
            ],
          );
        },
      ),
    ),
    );
  }

  Widget _buildLeftSection(AppState state) {
    return Padding(
      padding: const EdgeInsets.only(left: 16),
      child: Row(
        children: [
          _buildMetric('LAT', state.cursorLat.toStringAsFixed(5)),
          _buildDivider(),
          _buildMetric('LON', state.cursorLng.toStringAsFixed(5)),
          _buildDivider(),
          _buildMetric('ALT', '${state.cursorAlt.toStringAsFixed(0)}m'),
          _buildDivider(),
          _buildMetric('HDG', '${state.cursorHdg.toStringAsFixed(1)}°'),
        ],
      ),
    );
  }

  Widget _buildCenterSection() {
    final dateStr = DateFormat('yyyy-MM-dd').format(_now);
    final timeStr = DateFormat('HH:mm:ss').format(_now);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          dateStr,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontFamily: 'monospace',
          ),
        ),
        const SizedBox(width: 8),
        Text(
          timeStr,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }

  Widget _buildRightSection(AppState state) {
    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Row(
        children: [
          _buildCountBadge(Icons.hub_outlined, state.totalHubs, 'Hubs'),
          const SizedBox(width: 12),
          _buildCountBadge(
              Icons.camera_alt_outlined, state.totalCameras, 'Cams'),
          const SizedBox(width: 12),
          _buildCountBadge(
              Icons.traffic_outlined, state.totalTrafficLights, 'TLs'),
        ],
      ),
    );
  }

  Widget _buildMetric(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 11,
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }

  Widget _buildDivider() {
    return Container(
      width: 1,
      height: 14,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: AppColors.border,
    );
  }

  Widget _buildCountBadge(IconData icon, int count, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: AppColors.textMuted),
        const SizedBox(width: 4),
        Text(
          '$count',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFamily: 'monospace',
          ),
        ),
        const SizedBox(width: 2),
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}
