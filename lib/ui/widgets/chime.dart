import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Short sounds and a light tap when the orb starts and stops listening.
/// Mixed with other audio so they never take focus from the recognizer.
class Chime {
  static AudioPlayer? _player;

  static Future<AudioPlayer> _get() async {
    if (_player != null) return _player!;
    final p = AudioPlayer();
    await p.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
    await p.setReleaseMode(ReleaseMode.stop);
    return _player = p;
  }

  static Future<void> _play(String asset) async {
    try {
      final p = await _get();
      await p.stop();
      await p.play(AssetSource(asset), volume: 0.8);
    } catch (_) {
      // Sound is a nicety; never let it break voice input.
    }
  }

  static Future<void> start() {
    HapticFeedback.lightImpact();
    return _play('sounds/listen_start.wav');
  }

  static Future<void> stop() {
    HapticFeedback.selectionClick();
    return _play('sounds/listen_stop.wav');
  }
}
