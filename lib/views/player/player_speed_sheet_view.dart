import 'package:flutter/material.dart';

import 'package:THLRedLook/core/player/playback_preferences.dart';
import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/views/common/liquid_glass.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';

class PlayerSpeedSheetView extends StatefulWidget {
  const PlayerSpeedSheetView({
    super.key,
    required this.currentSpeed,
    required this.onSpeedSelected,
  });

  final double currentSpeed;
  final ValueChanged<double> onSpeedSelected;

  static Future<double?> show({
    required BuildContext context,
    required double currentSpeed,
    required ValueChanged<double> onSpeedSelected,
  }) {
    return showModalBottomSheet<double>(
      context: context,
      backgroundColor: AppColors.transparent,
      elevation: 0,
      isScrollControlled: true,
      builder: (sheetContext) => PlayerSpeedSheetView(
        currentSpeed: currentSpeed,
        onSpeedSelected: onSpeedSelected,
      ),
    );
  }

  @override
  State<PlayerSpeedSheetView> createState() => _PlayerSpeedSheetViewState();
}

class _PlayerSpeedSheetViewState extends State<PlayerSpeedSheetView> {
  late double _selectedSpeed;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _selectedSpeed = widget.currentSpeed;
  }

  void _chooseSpeed(double speed) {
    if (_closing) return;
    _closing = true;
    if (_selectedSpeed != speed) {
      setState(() {
        _selectedSpeed = speed;
      });
      widget.onSpeedSelected(speed);
    }
    Future.delayed(const Duration(milliseconds: 220), () {
      if (mounted &&
          Navigator.canPop(context) &&
          (ModalRoute.of(context)?.isCurrent ?? true)) {
        Navigator.pop(context, speed);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;

    return Align(
      alignment: Alignment.bottomCenter,
      child: LiquidGlass(
        variant: LiquidGlassVariant.elevated,
        customBorderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        blurSigma: 26,
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isLandscape ? 460 : 520,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppColors.whiteWithAlpha(0.24),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      const Icon(
                        Icons.speed_rounded,
                        size: 20,
                        color: AppColors.hongguoRed,
                      ),
                    const SizedBox(width: 8),
                    Text(
                      '播放倍速',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.white,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.white),
                      visualDensity: VisualDensity.compact,
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.start,
                  children: [
                    for (final speed in playbackSpeeds) ...[
                      TvFocusHighlight(
                        borderRadius: 10,
                        highContrast: true,
                        child: ChoiceChip(
                          key: ValueKey('sheet-speed-$speed'),
                          label: Text(
                            '${speed}x${speed == 1.0 ? ' (正常)' : ''}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: speed == _selectedSpeed
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                              color: speed == _selectedSpeed
                                  ? AppColors.white
                                  : AppColors.whiteWithAlpha(0.85),
                            ),
                          ),
                          selected: speed == _selectedSpeed,
                          selectedColor: AppColors.hongguoRed,
                          backgroundColor: AppColors.white10,
                          side: BorderSide.none,
                          elevation: 0,
                          pressElevation: 0,
                          selectedShadowColor: AppColors.transparent,
                          shadowColor: AppColors.transparent,
                          shape: const StadiumBorder(),
                          showCheckmark: false,
                          onSelected: (_) => _chooseSpeed(speed),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
}
