import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Offline synthesized tactical sound effects using `audioplayers` (`BytesSource`).
/// Generates lightweight PCM WAV tones in memory—no external MP3 assets required.
class SoundEffectsService {
  static final SoundEffectsService _instance = SoundEffectsService._internal();
  factory SoundEffectsService() => _instance;
  SoundEffectsService._internal();

  final AudioPlayer _player = AudioPlayer();
  bool isMuted = false;

  Future<void> playZoneWarning() async {
    await _playToneSequence([(880, 120), (0, 60), (880, 160)], volume: 0.55);
  }

  Future<void> playTagHit() async {
    await _playToneSequence([(740, 90), (520, 120), (340, 180)], volume: 0.65);
  }

  Future<void> playHealChime() async {
    await _playToneSequence([(523, 90), (659, 90), (784, 150)], volume: 0.5);
  }

  Future<void> playPickupStored() async {
    await _playToneSequence([(660, 70), (880, 90)], volume: 0.4);
  }

  Future<void> playVictory() async {
    await _playToneSequence(
      [(523, 100), (659, 100), (784, 100), (1046, 220)],
      volume: 0.6,
    );
  }

  Future<void> _playToneSequence(
    List<(int freqHz, int durationMs)> notes, {
    double volume = 0.5,
  }) async {
    if (isMuted) return;
    try {
      final wav = _buildWavBytes(notes);
      await _player.stop();
      await _player.setVolume(volume);
      await _player.play(BytesSource(wav));
    } catch (e) {
      debugPrint('[SoundEffects] Audio playback skipped: $e');
    }
  }

  /// Builds a 16-bit mono 22050Hz PCM WAV byte buffer from frequency/duration pairs.
  Uint8List _buildWavBytes(List<(int freqHz, int durationMs)> notes) {
    const int sampleRate = 22050;
    final List<int> samples = [];

    for (final (freq, ms) in notes) {
      final count = (sampleRate * ms) ~/ 1000;
      for (int i = 0; i < count; i++) {
        if (freq <= 0) {
          samples.add(0);
        } else {
          // Apply gentle fade-in/fade-out envelope to prevent clicks
          final env = min(1.0, min(i / 80.0, (count - i) / 120.0));
          final sample =
              (sin(2 * pi * freq * i / sampleRate) * 16000 * env).round();
          samples.add(sample.clamp(-32767, 32767));
        }
      }
    }

    final dataSize = samples.length * 2;
    final byteData = ByteData(44 + dataSize);

    // RIFF header
    byteData.setUint8(0, 0x52); // R
    byteData.setUint8(1, 0x49); // I
    byteData.setUint8(2, 0x46); // F
    byteData.setUint8(3, 0x46); // F
    byteData.setUint32(4, 36 + dataSize, Endian.little);
    byteData.setUint8(8, 0x57); // W
    byteData.setUint8(9, 0x41); // A
    byteData.setUint8(10, 0x56); // V
    byteData.setUint8(11, 0x45); // E

    // fmt chunk
    byteData.setUint8(12, 0x66); // f
    byteData.setUint8(13, 0x6D); // m
    byteData.setUint8(14, 0x74); // t
    byteData.setUint8(15, 0x20); // space
    byteData.setUint32(16, 16, Endian.little); // PCM chunk size
    byteData.setUint16(20, 1, Endian.little); // PCM format
    byteData.setUint16(22, 1, Endian.little); // Mono
    byteData.setUint32(24, sampleRate, Endian.little);
    byteData.setUint32(28, sampleRate * 2, Endian.little); // Byte rate
    byteData.setUint16(32, 2, Endian.little); // Block align
    byteData.setUint16(34, 16, Endian.little); // Bits per sample

    // data chunk
    byteData.setUint8(36, 0x64); // d
    byteData.setUint8(37, 0x61); // a
    byteData.setUint8(38, 0x74); // t
    byteData.setUint8(39, 0x61); // a
    byteData.setUint32(40, dataSize, Endian.little);

    for (int i = 0; i < samples.length; i++) {
      byteData.setInt16(44 + i * 2, samples[i], Endian.little);
    }

    return byteData.buffer.asUint8List();
  }
}
