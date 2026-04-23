import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:provider/provider.dart';
import '../../models/hub.dart';
import '../../models/traffic_light.dart';
import '../../providers/app_state.dart';
import '../../utils/constants.dart';
import '../overlays/overlay_editor.dart';

class HubDetailPanel extends StatefulWidget {
  final Hub hub;

  const HubDetailPanel({super.key, required this.hub});

  @override
  State<HubDetailPanel> createState() => _HubDetailPanelState();
}

class _HubDetailPanelState extends State<HubDetailPanel> {
  late TextEditingController _nameController;
  late TextEditingController _macController;
  late TextEditingController _latController;
  late TextEditingController _lngController;
  late TextEditingController _intervalController;
  late HubControlMode _controlMode;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.hub.name);
    _macController = TextEditingController(text: widget.hub.macAddress);
    _latController =
        TextEditingController(text: widget.hub.latitude.toStringAsFixed(6));
    _lngController =
        TextEditingController(text: widget.hub.longitude.toStringAsFixed(6));
    _intervalController = TextEditingController(
        text: widget.hub.updateIntervalSeconds.toString());
    _controlMode = widget.hub.controlMode;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _macController.dispose();
    _latController.dispose();
    _lngController.dispose();
    _intervalController.dispose();
    super.dispose();
  }

  void _saveHub() {
    final state = context.read<AppState>();
    final hub = state.hubs.firstWhere(
      (h) => h.id == widget.hub.id,
      orElse: () => widget.hub,
    );
    hub.name = _nameController.text;
    hub.macAddress = _macController.text;
    hub.latitude = double.tryParse(_latController.text) ?? hub.latitude;
    hub.longitude = double.tryParse(_lngController.text) ?? hub.longitude;
    final parsedInterval = int.tryParse(_intervalController.text);
    if (parsedInterval != null && parsedInterval > 0) {
      hub.updateIntervalSeconds = parsedInterval;
    }
    hub.controlMode = _controlMode;
    state.updateHub(hub);
    Navigator.of(context).pop();
  }

  Future<void> _pickCoordinatesFromMap() async {
    final initialLat = double.tryParse(_latController.text) ?? widget.hub.latitude;
    final initialLng = double.tryParse(_lngController.text) ?? widget.hub.longitude;
    LatLng selected = LatLng(initialLat, initialLng);

    final picked = await showDialog<LatLng>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: AppColors.panelBackground,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: SizedBox(
            width: 760,
            height: 520,
            child: StatefulBuilder(
              builder: (context, setDialogState) {
                return Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: const BoxDecoration(
                        color: AppColors.surfaceLight,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.place_outlined, color: AppColors.accent, size: 18),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Pick Hub Coordinates',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '${selected.latitude.toStringAsFixed(6)}, ${selected.longitude.toStringAsFixed(6)}',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: GoogleMap(
                        initialCameraPosition: CameraPosition(
                          target: selected,
                          zoom: 15,
                        ),
                        onTap: (latLng) {
                          setDialogState(() => selected = latLng);
                        },
                        markers: {
                          Marker(
                            markerId: const MarkerId('picked-hub-location'),
                            position: selected,
                          ),
                        },
                        myLocationButtonEnabled: false,
                        zoomControlsEnabled: false,
                        mapToolbarEnabled: false,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(dialogContext).pop(),
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () => Navigator.of(dialogContext).pop(selected),
                              child: const Text('Use This Location'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );

    if (picked != null) {
      setState(() {
        _latController.text = picked.latitude.toStringAsFixed(6);
        _lngController.text = picked.longitude.toStringAsFixed(6);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PointerInterceptor(
      child: Dialog(
        backgroundColor: AppColors.panelBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          width: 520,
          constraints: const BoxConstraints(maxHeight: 700),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildHeader(),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildLastPhoto(),
                      _buildSectionTitle('Configuration'),
                      const SizedBox(height: 12),
                      _buildTextField('Name', _nameController),
                      const SizedBox(height: 10),
                      _buildTextField('MAC Address', _macController,
                          hint: 'AA:BB:CC:DD:EE:FF'),
                      _buildSimMacHint(),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _buildTextField('Latitude', _latController,
                                keyboard: TextInputType.number),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildTextField('Longitude', _lngController,
                                keyboard: TextInputType.number),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _pickCoordinatesFromMap,
                          icon: const Icon(Icons.map_outlined, size: 16),
                          label: const Text('Pick LAT/LON From Map'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.accent,
                            side: BorderSide(
                              color: AppColors.accent.withValues(alpha: 0.45),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildTextField(
                        'Photo Upload Interval (seconds)',
                        _intervalController,
                        keyboard: TextInputType.number,
                        hint: '25',
                      ),
                      const SizedBox(height: 10),
                      _buildControlModeSelector(),
                      const SizedBox(height: 20),
                      _buildSectionTitle('Traffic Lights'),
                      const SizedBox(height: 12),
                      _buildTrafficLightList(),
                      const SizedBox(height: 12),
                      _buildOverlaySetupButton(),
                      const SizedBox(height: 20),
                      _buildSectionTitle('Links'),
                      const SizedBox(height: 12),
                      _buildLinksList(),
                      const SizedBox(height: 20),
                      _buildActions(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControlModeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Control Mode',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<HubControlMode>(
          segments: const [
            ButtonSegment<HubControlMode>(
              value: HubControlMode.ai,
              label: Text('AI'),
              icon: Icon(Icons.psychology_outlined, size: 16),
            ),
            ButtonSegment<HubControlMode>(
              value: HubControlMode.auto,
              label: Text('Auto'),
              icon: Icon(Icons.autorenew, size: 16),
            ),
          ],
          selected: {_controlMode},
          onSelectionChanged: (selection) {
            if (selection.isEmpty) return;
            setState(() {
              _controlMode = selection.first;
            });
          },
          style: ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return AppColors.accent;
              }
              return AppColors.textSecondary;
            }),
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return AppColors.accent.withValues(alpha: 0.15);
              }
              return AppColors.surfaceLight;
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: const BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        children: [
          const Icon(Icons.hub_outlined, color: AppColors.accent, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              widget.hub.name,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => Navigator.of(context).pop(),
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _buildLastPhoto() {
    final bytes = _decodePhotoBytes(widget.hub.lastPhotoBase64);
    return Container(
      height: 180,
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: bytes == null
          ? _buildFeedPlaceholder()
          : Image.memory(
              bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => _buildFeedPlaceholder(),
            ),
    );
  }

  Uint8List? _decodePhotoBytes(String? b64) {
    if (b64 == null || b64.isEmpty) return null;
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  Widget _buildFeedPlaceholder() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.camera_alt_outlined, size: 36, color: AppColors.textMuted),
          SizedBox(height: 8),
          Text(
            'Latest Camera Feed',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildSimMacHint() {
    return Consumer<AppState>(
      builder: (context, state, _) {
        final macs = state.simulationMacs;
        if (macs.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Pair with simulation:',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10,
                ),
              ),
              for (final mac in macs)
                InkWell(
                  onTap: () => setState(() => _macController.text = mac),
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: AppColors.accent.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      mac,
                      style: const TextStyle(
                        color: AppColors.accent,
                        fontSize: 10,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title.toUpperCase(),
      style: const TextStyle(
        color: AppColors.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.5,
      ),
    );
  }

  Widget _buildTextField(
    String label,
    TextEditingController controller, {
    String? hint,
    TextInputType? keyboard,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
      ),
    );
  }

  Widget _buildTrafficLightList() {
    return Consumer<AppState>(
      builder: (context, state, _) {
        final hub = state.hubs.firstWhere((h) => h.id == widget.hub.id,
            orElse: () => widget.hub);
        return Column(
          children: [
            ...hub.trafficLights.map((tl) => _buildTrafficLightTile(state, tl)),
            const SizedBox(height: 8),
            _buildAddTrafficLightButton(state),
          ],
        );
      },
    );
  }

  Widget _buildTrafficLightTile(AppState state, TrafficLight tl) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: tl.color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tl.label,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  'ID: ${tl.id} · State: ${tl.currentState.name}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          _buildStateDot(tl.currentState),
          const SizedBox(width: 8),
          InkWell(
            onTap: () => state.removeTrafficLight(widget.hub.id, tl.id),
            child: const Icon(Icons.delete_outline,
                size: 16, color: AppColors.danger),
          ),
        ],
      ),
    );
  }

  Widget _buildStateDot(TrafficLightState tlState) {
    Color color;
    switch (tlState) {
      case TrafficLightState.green:
        color = AppColors.success;
      case TrafficLightState.yellow:
        color = AppColors.warning;
      case TrafficLightState.red:
        color = AppColors.danger;
    }
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6),
        ],
      ),
    );
  }

  Widget _buildAddTrafficLightButton(AppState state) {
    return InkWell(
      onTap: () => state.addTrafficLight(widget.hub.id),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: AppColors.accent.withValues(alpha: 0.3),
            style: BorderStyle.solid,
          ),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add, size: 16, color: AppColors.accent),
            SizedBox(width: 6),
            Text(
              'Add Traffic Light',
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

  Widget _buildOverlaySetupButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _openOverlayEditor,
        icon: const Icon(Icons.layers_outlined, size: 18),
        label: const Text('Setup Traffic Light Zones'),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.accent.withValues(alpha: 0.15),
          foregroundColor: AppColors.accent,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }

  Widget _buildLinksList() {
    return Consumer<AppState>(
      builder: (context, state, _) {
        final links = state.linksForHub(widget.hub.id);
        if (links.isEmpty) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: const Text(
              'No outgoing links from this hub yet',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          );
        }
        return Column(
          children: links.map((link) {
            final toHub = state.hubs
                .where((h) => h.id == link.toHubId)
                .firstOrNull;
            final toHubName = toHub?.name ?? 'Hub ${link.toHubId}';
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'TL ${link.fromTrafficLightId} -> '
                      '$toHubName / TL ${link.toTrafficLightId}',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => state.removeLink(link.id),
                    child: const Icon(
                      Icons.delete_outline,
                      size: 16,
                      color: AppColors.danger,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  void _openOverlayEditor() {
    final state = context.read<AppState>();
    final latestHub = state.hubs.firstWhere(
      (h) => h.id == widget.hub.id,
      orElse: () => widget.hub,
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OverlayEditor(hub: latestHub),
      ),
    );
  }

  Widget _buildActions() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () {
              final state = context.read<AppState>();
              state.removeHub(widget.hub.id);
              Navigator.of(context).pop();
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.danger,
              side: const BorderSide(color: AppColors.danger),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Delete Hub'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton(
            onPressed: _saveHub,
            child: const Text('Save Changes'),
          ),
        ),
      ],
    );
  }
}
