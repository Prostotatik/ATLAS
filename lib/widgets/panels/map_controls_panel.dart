import 'package:flutter/material.dart';
import '../../utils/constants.dart';
import '../draggable_panel.dart';

enum MapViewType { roadmap, satellite, terrain, satellite3d }

class MapControlsPanel extends StatefulWidget {
  final MapViewType currentType;
  final ValueChanged<MapViewType> onTypeChanged;

  const MapControlsPanel({
    super.key,
    required this.currentType,
    required this.onTypeChanged,
  });

  @override
  State<MapControlsPanel> createState() => _MapControlsPanelState();
}

class _MapControlsPanelState extends State<MapControlsPanel> {
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return DraggablePanel(
      title: 'MAP VIEW',
      icon: Icons.map_outlined,
      initialX: size.width - 240,
      initialY: size.height - 280,
      width: 220,
      maxHeight: 270,
      initiallyCollapsed: false,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: MapViewType.values.map((type) {
            final isSelected = type == widget.currentType;
            return _buildOption(type, isSelected);
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildOption(MapViewType type, bool isSelected) {
    final (IconData icon, String label) = switch (type) {
      MapViewType.roadmap => (Icons.map, '2D Roadmap'),
      MapViewType.satellite => (Icons.satellite_alt, 'Satellite'),
      MapViewType.terrain => (Icons.terrain, 'Terrain'),
      MapViewType.satellite3d => (Icons.threed_rotation, '3D Map'),
    };

    return GestureDetector(
      onTap: () => widget.onTypeChanged(type),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.accent.withValues(alpha: 0.15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? AppColors.accent : AppColors.border,
            width: isSelected ? 1.5 : 0.5,
          ),
        ),
        child: Row(
          children: [
            Icon(icon,
                size: 16,
                color:
                    isSelected ? AppColors.accent : AppColors.textSecondary),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? AppColors.accent : AppColors.textPrimary,
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            const Spacer(),
            if (isSelected)
              const Icon(Icons.check, size: 14, color: AppColors.accent),
          ],
        ),
      ),
    );
  }
}
