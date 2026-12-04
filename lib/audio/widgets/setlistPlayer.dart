import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:marquee_text/marquee_text.dart';
import 'package:almighty_amp/UI/widgets/thickSlider.dart';
import '../../UI/mightierIcons.dart';
import '../../UI/theme.dart';
import '../../UI/widgets/VolumeDrawer.dart';
import '../../UI/widgets/neon.dart';
import '../../bluetooth/NuxDeviceControl.dart';
import '../../platform/platformUtils.dart';
import '../../platform/simpleSharedPrefs.dart';
import '../automationController.dart';
import '../setlist_player/setlistPlayerState.dart';
import 'speedPanel.dart';

class SetlistPlayer extends StatefulWidget {
  const SetlistPlayer({Key? key}) : super(key: key);

  @override
  State<SetlistPlayer> createState() => _SetlistPlayerState();
}

class _SetlistPlayerState extends State<SetlistPlayer> {
  final animationDuration = const Duration(milliseconds: 200);
  final SetlistPlayerState playerState = SetlistPlayerState.instance();
  StreamSubscription? _positionSub;

  @override
  void initState() {
    super.initState();
    playerState.addListener(_onPlayerStateChange);
    _positionSub = playerState.positionStream.listen(_onPlayerPosition);
    NuxDeviceControl().addListener(_onPlayerStateChange);
  }

  @override
  void dispose() {
    super.dispose();
    playerState.removeListener(_onPlayerStateChange);
    NuxDeviceControl().removeListener(_onPlayerStateChange);
    _positionSub?.cancel();
  }

  void _onPlayerPosition(Duration position) {
    setState(() {});
  }

  void _onPlayerStateChange() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return createPlayerView(context);
  }

  Widget? createTitle() {
    return MarqueeText(
      text: TextSpan(
          text: playerState.setlist?.items[playerState.currentTrack]
                  .trackReference?.name ??
              "No Track"),
      speed: 20,
    );
  }

  Widget createPlayerView(BuildContext context) {
    return LayoutBuilder(builder: (context, _) {
      return Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
          children: [
            _nowPlayingHeader(),
            const SizedBox(height: 12),
            _surfaceCard(
              child: Column(
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 5,
                      activeTrackColor: AppColors.accent,
                      inactiveTrackColor: AppColors.surfaceContainerHighest,
                      thumbColor: AppColors.accent,
                      overlayColor: AppColors.accent.withValues(alpha: 0.14),
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 7),
                      trackShape: SliderRepeatTrackShape(state: playerState),
                    ),
                    child: Slider(
                      value:
                          playerState.currentPosition.inMilliseconds.toDouble(),
                      onChanged: (value) {
                        setState(() {
                          playerState.setPosition(value.round());
                        });
                      },
                      max: playerState.getDuration().inMilliseconds.toDouble(),
                      onChangeStart: (val) {
                        playerState.setPositionUpdateMode(true);
                      },
                      onChangeEnd: (val) {
                        playerState.setPosition(val.round());
                        playerState.setPositionUpdateMode(false);
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4.0),
                    child: Row(
                      children: [
                        Text(
                          playerState.getMMSS(playerState.currentPosition),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const Spacer(),
                        Text(
                          playerState.getMMSS(playerState.getDuration()),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, innerConstraints) => Row(
                      mainAxisSize: MainAxisSize.max,
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: createFullTrackControls(innerConstraints),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _surfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Column(
                children: [
                  CheckboxListTile(
                      title: const Text("Auto Advance"),
                      value: playerState.autoAdvance,
                      activeColor: AppColors.accent,
                      checkColor: AppColors.onAccent,
                      onChanged: (value) {
                        playerState.autoAdvance = value ?? true;
                        setState(() {});
                      }),
                  if (playerState.automation != null &&
                      playerState.automation!.loopEnable &&
                      playerState.automation!.abRepeatState !=
                          ABRepeatState.addedB)
                    ListTile(
                      title: Text("Loop ${createLoopLabel()}"),
                      trailing: ElevatedButton(
                        child: const Text("Cancel Loop"),
                        onPressed: () {
                          playerState.automation?.forceLoopDisable();

                          setState(() {});
                        },
                      ),
                    ),
                  const Divider(height: 1),
                  SpeedPanel(
                    compact: true,
                    onSemitonesChanged: (val) {
                      playerState.pitch = val;
                      playerState.automation?.setPitch(val);
                      setState(() {});
                    },
                    onSpeedChanged: (speed) {
                      playerState.speed = speed;
                      playerState.automation?.setSpeed(speed);
                      setState(() {});
                    },
                    semitones: playerState.pitch,
                    speed: playerState.speed,
                  ),
                ],
              ),
            ),
            if (PlatformUtils.isAndroid) ...[
              const SizedBox(height: 12),
              _surfaceCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: ThickSlider(
                  illuminated: true,
                  activeColor: playerState.gain <= 0
                      ? AppColors.accent
                      : playerState.gain < 12
                          ? AppColors.warning
                          : AppColors.error,
                  label: "Track Gain",
                  value: playerState.gain,
                  min: -20,
                  max: 20,
                  snapToCenter: true,
                  labelFormatter: (val) =>
                      "${playerState.gain.toStringAsFixed(1)} db",
                  onChanged: (value, skip) {
                    playerState.gain = value;
                    setState(() {});
                  },
                  onDragEnd: (value) {
                    SharedPrefs()
                        .setValue(SettingsKeys.trackGain, playerState.gain);
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),
            _surfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: const VolumeSlider(label: "Amp Volume"),
            ),
          ],
        ),
      );
    });
  }

  Widget _nowPlayingHeader() {
    return Row(
      children: [
        IconButton(
          iconSize: 32,
          onPressed: playerState.toggleExpanded,
          icon: const Icon(Icons.keyboard_arrow_down),
        ),
        const SizedBox(width: 4),
        _albumArt(),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.accent,
                      boxShadow:
                          Neon.glow(AppColors.accent, alpha: 0.90, blur: 8),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    "NOW PLAYING",
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.6,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              DefaultTextStyle.merge(
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
                child: createTitle() ?? const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _albumArt() {
    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            AppColors.accent.withValues(alpha: 0.30),
            AppColors.surfaceContainerHighest,
          ],
        ),
        border: Border.all(
          color: AppColors.accent.withValues(alpha: 0.55),
          width: 1.5,
        ),
        boxShadow: Neon.glow(AppColors.accent, alpha: 0.50, blur: 18),
      ),
      child: Center(
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.background,
            border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.8),
            ),
            boxShadow: Neon.glow(AppColors.accent, alpha: 0.58, blur: 10),
          ),
          child: const Icon(
            Icons.music_note,
            size: 18,
            color: AppColors.accent,
          ),
        ),
      ),
    );
  }

  Widget _surfaceCard({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(14, 12, 14, 12),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.20),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }

  String createLoopLabel() {
    if (playerState.automation!.loopTimes == 0) return "∞";
    return "${playerState.automation!.currentLoop}/${playerState.automation!.loopTimes}";
  }

  IconData getABRepeatIcon() {
    switch (SetlistPlayerState.instance().abRepeat) {
      case ABRepeatState.off:
        return MightierIcons.repeat;
      case ABRepeatState.addedA:
        return MightierIcons.repeat_a;
      case ABRepeatState.addedB:
        return MightierIcons.repeat_ab;
    }
  }

  List<Widget> createFullTrackControls(BoxConstraints constraints) {
    var totalIconSize = constraints.maxWidth.floorToDouble() / 6;
    totalIconSize = math.min(totalIconSize, 70);
    var iconSize = totalIconSize - 14;
    var padding = const EdgeInsets.all(7);
    return [
      _TransportButton(
        padding: padding,
        tight: true,
        onPressed: () {
          playerState.previous();
        },
        iconSize: iconSize,
        icon: Icons.skip_previous,
      ),
      _TransportButton(
        padding: padding,
        tight: true,
        onPressed: () {
          playerState.setPosition(
              (playerState.currentPosition + const Duration(seconds: -5))
                  .inMilliseconds);
        },
        iconSize: iconSize,
        icon: Icons.fast_rewind,
      ),
      _TransportButton(
        padding: padding,
        tight: true,
        primary: true,
        onPressed: () {
          playerState.playPause();
        },
        iconSize: iconSize,
        icon: playerState.state == PlayerState.play
            ? Icons.pause
            : Icons.play_arrow,
      ),
      _TransportButton(
        padding: padding,
        tight: true,
        onPressed: () {
          playerState.setPosition(
              (playerState.currentPosition + const Duration(seconds: 5))
                  .inMilliseconds);
        },
        iconSize: iconSize,
        icon: Icons.fast_forward,
      ),
      _TransportButton(
        padding: padding,
        tight: true,
        onPressed: playerState.next,
        iconSize: iconSize,
        icon: Icons.skip_next,
      ),
      _TransportButton(
        padding: padding,
        tight: true,
        active: playerState.abRepeat != ABRepeatState.off,
        onPressed: playerState.toggleABRepeat,
        iconSize: iconSize,
        icon: getABRepeatIcon(),
      ),
    ];
  }
}

class SliderRepeatTrackShape extends RoundedRectSliderTrackShape {
  final SetlistPlayerState state;
  double p1 = 0, p2 = 0;
  bool loopEnabled = false;
  final Paint repeatPaintOff = Paint()
    ..style = PaintingStyle.stroke
    ..color = AppColors.outline
    ..strokeWidth = 2;
  final Paint repeatPaint = Paint()
    ..style = PaintingStyle.stroke
    ..color = AppColors.success
    ..strokeWidth = 2;
  SliderRepeatTrackShape({required this.state}) {
    if (state.automation != null && state.automation!.loopEnable == true) {
      loopEnabled = true;
      var points = state.automation!.getLoopPoints();
      var dur = state.automation!.duration.inMicroseconds;
      if (points.length == 2 && state.automation!.useLoopPoints) {
        p1 = points[0].eventTime.inMicroseconds / dur;
        p2 = points[1].eventTime.inMicroseconds / dur;
      } else if (!state.automation!.useLoopPoints) {
        p1 = 0;
        p2 = 1;
      }
    }
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    final Rect trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );

    if (state.automation != null && loopEnabled) {
      var pos1 = (trackRect.right - trackRect.left) * p1 + trackRect.left;
      var pos2 = (trackRect.right - trackRect.left) * p2 + trackRect.left;
      var posPercentage = state.currentPosition.inMicroseconds /
          state.automation!.duration.inMicroseconds;

      var paint = repeatPaintOff;
      if (posPercentage >= p1 &&
          (state.automation!.loopTimes == 0 ||
              state.automation!.currentLoop < state.automation!.loopTimes)) {
        paint = repeatPaint;
      }
      context.canvas.drawRect(
          Rect.fromLTRB(
            pos1,
            (textDirection == TextDirection.ltr)
                ? trackRect.top - additionalActiveTrackHeight * 4
                : trackRect.top,
            pos2,
            (textDirection == TextDirection.ltr)
                ? trackRect.bottom + additionalActiveTrackHeight * 4
                : trackRect.bottom,
          ),
          paint);
    }
    super.paint(context, offset,
        parentBox: parentBox,
        sliderTheme: sliderTheme,
        enableAnimation: enableAnimation,
        textDirection: textDirection,
        thumbCenter: thumbCenter);
  }
}

class SetlistMiniPlayer extends StatefulWidget {
  const SetlistMiniPlayer({Key? key}) : super(key: key);

  @override
  State<SetlistMiniPlayer> createState() => SetlistMiniPlayerState();
}

class SetlistMiniPlayerState extends State<SetlistMiniPlayer> {
  final SetlistPlayerState playerState = SetlistPlayerState.instance();
  StreamSubscription? _positionSub;

  @override
  void initState() {
    super.initState();
    playerState.addListener(_onPlayerStateChange);
    _positionSub = playerState.positionStream.listen(_opPlayerPosition);
  }

  @override
  void dispose() {
    super.dispose();
    playerState.removeListener(_onPlayerStateChange);
    _positionSub?.cancel();
  }

  void _opPlayerPosition(Duration position) {
    setState(() {});
  }

  void _onPlayerStateChange() {
    setState(() {});
  }

  Widget? createTitle() {
    return MarqueeText(
      text: TextSpan(
          text: playerState.setlist?.items[playerState.currentTrack]
                  .trackReference?.name ??
              "No Track"),
      speed: 20,
    );
  }

  List<Widget> createMiniTrackControls() {
    return [
      _TransportButton(
        onPressed: playerState.playPause,
        iconSize: 26,
        primary: true,
        padding: const EdgeInsets.all(4),
        icon: playerState.state == PlayerState.play
            ? Icons.pause
            : Icons.play_arrow,
      ),
      _TransportButton(
        onPressed: playerState.next,
        iconSize: 26,
        padding: const EdgeInsets.all(4),
        icon: Icons.skip_next,
      )
    ];
  }

  double _progress() {
    final total = playerState.getDuration().inMilliseconds;
    if (total <= 0) return 0;
    return (playerState.currentPosition.inMilliseconds / total).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceContainer,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.outline)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: _progress(),
              minHeight: 2,
              backgroundColor: AppColors.surfaceContainerHighest,
              color: AppColors.accent,
            ),
            ListTile(
              onTap: playerState.toggleExpanded,
              leading: IconButton(
                iconSize: 32,
                onPressed: playerState.toggleExpanded,
                icon: const Icon(Icons.keyboard_arrow_up),
              ),
              minLeadingWidth: 0,
              title: createTitle(),
              trailing: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: createMiniTrackControls()),
            ),
          ],
        ),
      ),
    );
  }
}

/// Circular transport control with a subtle hardware-style rim and, for the
/// primary play/pause action, a static accent glow.
class _TransportButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final double iconSize;
  final EdgeInsets padding;
  final bool primary;
  final bool active;
  final bool tight;

  const _TransportButton({
    required this.icon,
    required this.onPressed,
    required this.iconSize,
    this.padding = const EdgeInsets.all(7),
    this.primary = false,
    this.active = false,
    this.tight = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color rim = primary || active
        ? AppColors.accent.withValues(alpha: primary ? 0.90 : 0.70)
        : AppColors.outline;
    final Widget button = IconButton(
      padding: padding,
      constraints: tight ? const BoxConstraints() : null,
      onPressed: onPressed,
      iconSize: iconSize,
      style: IconButton.styleFrom(
        shape: const CircleBorder(),
        backgroundColor:
            primary ? AppColors.accent : AppColors.surfaceContainerHigh,
        foregroundColor:
            primary ? AppColors.onAccent : AppColors.textPrimary,
        side: BorderSide(color: rim),
      ),
      icon: Icon(icon),
    );

    if (!primary && !active) return button;
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: Neon.glow(
          AppColors.accent,
          alpha: primary ? 0.70 : 0.48,
          blur: primary ? 18 : 12,
          spread: primary ? 1.5 : 0,
        ),
      ),
      child: button,
    );
  }
}
