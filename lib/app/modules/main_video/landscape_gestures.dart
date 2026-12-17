import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:screen_brightness/screen_brightness.dart';

String formatPlaybackTime(Duration value) {
  final seconds = value.inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class LandscapeGestures extends StatefulWidget {
  const LandscapeGestures({
    super.key,
    required this.player,
    required this.onLike,
    required this.child,
  });
  final Player player;
  final VoidCallback onLike;
  final Widget child;

  @override
  State<LandscapeGestures> createState() => _LandscapeGesturesState();
}

class _LandscapeGesturesState extends State<LandscapeGestures> {
  Timer? _timer;
  late final StreamSubscription<bool> _playing;
  bool _visible = true;
  int _pointers = 0;
  Duration? _target;
  double _start = 0;
  double _origin = 0;
  bool _left = false;
  double? _brightness;
  bool _changedBrightness = false;
  bool _useShade = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _playing = widget.player.stream.playing.listen(_schedule);
    _schedule(widget.player.state.playing);
    _readBrightness();
  }

  Future<void> _readBrightness() async {
    try {
      final value = await ScreenBrightness.instance.application;
      _brightness ??= value;
    } catch (_) {
      _useShade = true;
      _brightness = 1;
    }
  }

  Future<void> _applyBrightness(double value) async {
    _brightness = value;
    if (_useShade) return;
    _changedBrightness = true;
    try {
      await ScreenBrightness.instance.setApplicationScreenBrightness(value);
    } catch (_) {
      if (mounted) setState(() => _useShade = true);
    }
  }

  Future<void> _resetBrightness() async {
    try {
      await ScreenBrightness.instance.resetApplicationScreenBrightness();
    } catch (error) {
      debugPrint('恢复亮度失败 $error');
    }
  }

  void _schedule(bool playing) {
    _timer?.cancel();
    if (!playing && !_visible) setState(() => _visible = true);
    if (!playing || !_visible || _pointers > 0) return;
    _timer = Timer(const Duration(seconds: 3), () {
      if (!MediaQuery.accessibleNavigationOf(context)) {
        setState(() => _visible = false);
      }
    });
  }

  void _show() {
    if (!_visible) setState(() => _visible = true);
    _schedule(widget.player.state.playing);
  }

  void _release(PointerEvent event) {
    _pointers--;
    _schedule(widget.player.state.playing);
  }

  void _clear() => setState(() {
    _feedback = null;
    _target = null;
  });

  @override
  void dispose() {
    _timer?.cancel();
    _playing.cancel();
    if (_changedBrightness) _resetBrightness();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return LayoutBuilder(
      builder: (context, bounds) => Listener(
        onPointerDown: (_) {
          _pointers++;
          _timer?.cancel();
        },
        onPointerUp: _release,
        onPointerCancel: _release,
        onPointerHover: (_) => _show(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTap: _visible ? player.playOrPause : _show,
          onDoubleTap: widget.onLike,
          onHorizontalDragStart: (details) {
            _start = details.localPosition.dx;
            _origin = player.state.position.inMilliseconds.toDouble();
          },
          onHorizontalDragUpdate: (details) {
            final duration = player.state.duration;
            if (duration <= Duration.zero) return;
            final fraction =
                (details.localPosition.dx - _start) / bounds.maxWidth;
            final max = duration.inMilliseconds;
            final ms = (_origin + fraction * max.clamp(0, 120000))
                .round()
                .clamp(0, max);
            setState(() {
              _target = Duration(milliseconds: ms);
              _feedback =
                  '${formatPlaybackTime(_target!)} / ${formatPlaybackTime(duration)}';
            });
          },
          onHorizontalDragEnd: (_) {
            if (_target != null) player.seek(_target!);
            _clear();
          },
          onHorizontalDragCancel: () {
            if (_target != null) _clear();
          },
          onVerticalDragStart: (details) {
            _start = details.localPosition.dy;
            _left = details.localPosition.dx < bounds.maxWidth / 2;
            _origin = _left ? (_brightness ?? 1) : player.state.volume / 100;
          },
          onVerticalDragUpdate: (details) {
            final delta =
                (_start - details.localPosition.dy) / bounds.maxHeight;
            final value = (_origin + delta).clamp(_left ? .05 : 0.0, 1.0);
            if (_left) {
              _applyBrightness(value);
            } else {
              player.setVolume(value * 100);
            }
            setState(
              () => _feedback =
                  '${_left ? '亮度' : '音量'} ${(value * 100).round()}%',
            );
          },
          onVerticalDragEnd: (_) => _clear(),
          onVerticalDragCancel: () {
            if (_target == null && _feedback != null) _clear();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_useShade && _brightness != null)
                IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 1 - _brightness!),
                  ),
                ),
              if (_visible) widget.child,
              if (_feedback != null)
                IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _feedback!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
