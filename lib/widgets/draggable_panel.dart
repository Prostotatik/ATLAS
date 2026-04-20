import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import '../utils/constants.dart';

class DraggablePanel extends StatefulWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final double initialX;
  final double initialY;
  final double width;
  final double minHeight;
  final double maxHeight;
  final bool initiallyCollapsed;

  const DraggablePanel({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    required this.initialX,
    required this.initialY,
    this.width = 320,
    this.minHeight = 48,
    this.maxHeight = 500,
    this.initiallyCollapsed = false,
  });

  @override
  State<DraggablePanel> createState() => _DraggablePanelState();
}

class _DraggablePanelState extends State<DraggablePanel>
    with SingleTickerProviderStateMixin {
  late double _x;
  late double _y;
  late bool _collapsed;
  late AnimationController _animController;
  late Animation<double> _expandAnimation;

  @override
  void initState() {
    super.initState();
    _x = widget.initialX;
    _y = widget.initialY;
    _collapsed = widget.initiallyCollapsed;
    _animController = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _expandAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );
    if (!_collapsed) _animController.value = 1.0;
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _toggleCollapse() {
    setState(() {
      _collapsed = !_collapsed;
      if (_collapsed) {
        _animController.reverse();
      } else {
        _animController.forward();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;

    final clampedX = _x.clamp(0.0, screenSize.width - widget.width);
    final clampedY = _y.clamp(0.0, screenSize.height - widget.minHeight);

    return Positioned(
      left: clampedX,
      top: clampedY,
      child: PointerInterceptor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) {
            setState(() {
              _x += details.delta.dx;
              _y += details.delta.dy;
            });
          },
          child: Container(
            width: widget.width,
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            decoration: BoxDecoration(
              color: AppColors.panelBackground,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.panelBorder, width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeader(),
                SizeTransition(
                  sizeFactor: _expandAnimation,
                  axisAlignment: -1,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      // -2px compensates for the 1px top + 1px bottom border
                      // on the outer Container, which otherwise causes an
                      // off-by-two "Bottom overflowed by 2 pixels" warning
                      // when the panel content reaches its maxHeight.
                      maxHeight:
                          widget.maxHeight - widget.minHeight - 2,
                    ),
                    child: widget.child,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      height: widget.minHeight,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight.withValues(alpha: 0.5),
        borderRadius: BorderRadius.vertical(
          top: const Radius.circular(12),
          bottom: _collapsed ? const Radius.circular(12) : Radius.zero,
        ),
      ),
      child: Row(
        children: [
          Icon(widget.icon, size: 16, color: AppColors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.title,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
          ),
          GestureDetector(
            onTap: _toggleCollapse,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                _collapsed
                    ? Icons.keyboard_arrow_down
                    : Icons.keyboard_arrow_up,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
