import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';
import 'package:language_islands_app/core/services/audio_session_bootstrap.dart';

/// Serwis odtwarzacza audio dla języka docelowego.
///
/// Utrzymuje drugi, niesłyszalny odtwarzacz (_keepAlivePlayer), który zapętla
/// krótki plik WAV w tle. Zapobiega to usypianiu procesu (Process Suspension)
/// przez system iOS w trakcie przerw między powtórzeniami i zdaniami.
class AudioPlaybackService {
  AudioPlaybackService({AudioPlayer? player, AudioPlayer? keepAlivePlayer})
      : _player = player ?? AudioPlayer(),
        // ignore: prefer_initializing_formals
        _keepAlivePlayer = keepAlivePlayer;

  final AudioPlayer _player;
  AudioPlayer? _keepAlivePlayer;

  bool _keepAliveWanted = false;
  String? _loadedFilePath;
  Completer<void>? _activeSegmentCompleter;
  StreamSubscription<Duration>? _activeSegmentPosSub;
  StreamSubscription<PlayerState>? _activeSegmentStateSub;
  Timer? _activeSegmentWatchdog;

  AudioPlayer get player => _player;

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  // ---------------------------------------------------------------------------
  // Keep-alive (cicha pętla w tle na iOS)
  // ---------------------------------------------------------------------------

  /// Uruchamia niesłyszalny odtwarzacz podtrzymujący proces w tle.
  /// Metoda jest bezpieczna i nieblokująca.
  Future<void> startBackgroundKeepAlive() async {
    _keepAliveWanted = true;
    try {
      await ensureAppAudioSessionActive();

      final keepAlive = _keepAlivePlayer ??= AudioPlayer();
      if (keepAlive.playing) return;

      final file = File('${Directory.systemTemp.path}/silence_keepalive.wav');
      if (!await file.exists()) {
        await file.writeAsBytes(_buildSilentWav(), flush: true);
      }

      await keepAlive.setFilePath(file.path);
      await keepAlive.setLoopMode(LoopMode.one);
      await keepAlive.setVolume(0.05);

      if (!_keepAliveWanted) return;

      // Startujemy bez await, aby nie blokować pętli odtwarzania zdań
      unawaited(keepAlive.play());
    } catch (_) {
      // Keep-alive działa na zasadzie best-effort: błąd nie zatrzymuje nauki
      _keepAliveWanted = false;
    }
  }

  Future<void> stopBackgroundKeepAlive() async {
    _keepAliveWanted = false;
    final keepAlive = _keepAlivePlayer;
    if (keepAlive == null) return;
    try {
      await keepAlive.stop();
    } catch (_) {}
  }

  /// 2 sekundy PCM 16-bit mono 44.1 kHz z minimalnym ditherem 40 Hz (1 LSB).
  /// Sygnał jest niesłyszalny dla ludzkiego ucha, lecz informuje CoreAudio o aktywnym strumieniu.
  static Uint8List _buildSilentWav() {
    const sampleRate = 44100;
    const channels = 1;
    const bitsPerSample = 16;
    const durationSeconds = 2;

    const frames = sampleRate * durationSeconds;
    const bytesPerFrame = channels * bitsPerSample ~/ 8;
    const dataSize = frames * bytesPerFrame;
    const headerSize = 44;

    final bytes = ByteData(headerSize + dataSize);
    var offset = 0;

    void writeAscii(String value) {
      for (final unit in value.codeUnits) {
        bytes.setUint8(offset++, unit);
      }
    }

    void writeUint32(int value) {
      bytes.setUint32(offset, value, Endian.little);
      offset += 4;
    }

    void writeUint16(int value) {
      bytes.setUint16(offset, value, Endian.little);
      offset += 2;
    }

    writeAscii('RIFF');
    writeUint32(36 + dataSize);
    writeAscii('WAVE');
    writeAscii('fmt ');
    writeUint32(16);
    writeUint16(1); // PCM
    writeUint16(channels);
    writeUint32(sampleRate);
    writeUint32(sampleRate * bytesPerFrame);
    writeUint16(bytesPerFrame);
    writeUint16(bitsPerSample);
    writeAscii('data');
    writeUint32(dataSize);

    // Amplituda 1 LSB przy 40 Hz
    const amplitude = 1;
    for (var frame = 0; frame < frames; frame++) {
      final sample =
          (amplitude * math.sin(2 * math.pi * 40 * frame / sampleRate)).round();
      bytes.setInt16(offset, sample, Endian.little);
      offset += 2;
    }

    return bytes.buffer.asUint8List();
  }

  // ---------------------------------------------------------------------------
  // Główne odtwarzanie zdań
  // ---------------------------------------------------------------------------

  Future<Duration> playFile(String filePath, {double speed = 1.0}) async {
    _cancelActiveSegmentPlayback();
    await ensureAppAudioSessionActive();
    await _player.setSpeed(speed.clamp(0.7, 1.5));
    await _player.setFilePath(filePath);
    _loadedFilePath = filePath;
    final duration = _player.duration ?? Duration.zero;
    await _player.play();
    return duration;
  }

  /// Odtwarza plik i kończy Future dokładnie w momencie zakończenia dźwięku.
  Future<Duration> playFileUntilComplete(
    String filePath, {
    double speed = 1.0,
  }) async {
    _cancelActiveSegmentPlayback();
    await ensureAppAudioSessionActive();
    await _player.setSpeed(speed.clamp(0.7, 1.5));
    await _player.setFilePath(filePath);
    _loadedFilePath = filePath;
    final duration = _player.duration ?? Duration.zero;
    final completer = Completer<void>();
    _activeSegmentCompleter = completer;
    var playbackStarted = false;
    late final StreamSubscription<PlayerState> subscription;
    subscription = _player.playerStateStream.listen((playerState) {
      if (playerState.playing) {
        playbackStarted = true;
      }
      if (!playbackStarted) return;

      final done = playerState.processingState == ProcessingState.completed ||
          (playerState.processingState == ProcessingState.idle &&
              !playerState.playing);
      if (done) {
        subscription.cancel();
        if (_activeSegmentStateSub == subscription) {
          _activeSegmentStateSub = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });
    _activeSegmentStateSub = subscription;
    await _player.play();
    await completer.future;
    return duration;
  }

  // ---------------------------------------------------------------------------
  // Accent Lab: badanie długości pliku i odtwarzanie wycinka A–B
  // ---------------------------------------------------------------------------

  /// Zwraca czas trwania pliku audio bez zakłócania aktywnego odtwarzania.
  /// Bezpiecznie zwalnia tymczasową instancję AudioPlayer w bloku finally.
  Future<Duration?> probeFileDuration(String filePath) async {
    final tempPlayer = AudioPlayer();
    try {
      final duration = await tempPlayer
          .setFilePath(filePath)
          .timeout(const Duration(seconds: 5));
      return duration ?? tempPlayer.duration;
    } catch (_) {
      return null;
    } finally {
      try {
        await tempPlayer.dispose();
      } catch (_) {}
    }
  }

  /// Odtwarza precyzyjny wycinek [startMs, endMs] pliku audio z prędkością
  /// clampowaną do [0.6, 1.2].
  ///
  /// Na iOS/Android próbuje użyć `ClippingAudioSource`, a na Windowsie (lub
  /// przy braku wsparcia platformy) korzysta z bezpiecznego fallbacku
  /// `seek` + `positionStream` + strażnik `Timer`.
  Future<void> playClipSegmentUntilComplete({
    required String filePath,
    required int startMs,
    required int endMs,
    double speed = 1.0,
  }) async {
    final safeStartMs = math.max(0, startMs);
    if (endMs <= safeStartMs) return;

    _cancelActiveSegmentPlayback();
    await ensureAppAudioSessionActive();
    final clampedSpeed = speed.clamp(0.6, 1.2).toDouble();

    if (!Platform.isWindows) {
      try {
        await _playSegmentWithClippingSource(
          filePath: filePath,
          startMs: safeStartMs,
          endMs: endMs,
          speed: clampedSpeed,
        );
        return;
      } on UnimplementedError {
        // Fallback poniżej.
      } on UnsupportedError {
        // Fallback poniżej.
      }
    }

    await _playSegmentWithSeekWatchdog(
      filePath: filePath,
      startMs: safeStartMs,
      endMs: endMs,
      speed: clampedSpeed,
    );
  }

  Future<void> _playSegmentWithClippingSource({
    required String filePath,
    required int startMs,
    required int endMs,
    required double speed,
  }) async {
    // ignore: experimental_member_use
    final source = ClippingAudioSource(
      start: Duration(milliseconds: startMs),
      end: Duration(milliseconds: endMs),
      child: AudioSource.uri(Uri.file(filePath)),
    );
    _loadedFilePath = null;
    await _player.setAudioSource(source);
    await _player.setSpeed(speed);

    final completer = Completer<void>();
    _activeSegmentCompleter = completer;
    var playbackStarted = false;

    void finish() {
      _clearSegmentTrackers();
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    _activeSegmentStateSub = _player.playerStateStream.listen((playerState) {
      if (playerState.playing) {
        playbackStarted = true;
      }
      if (!playbackStarted) return;

      final done = playerState.processingState == ProcessingState.completed ||
          (playerState.processingState == ProcessingState.idle &&
              !playerState.playing);
      if (done) {
        finish();
      }
    });

    final expectedMs = ((endMs - startMs) / speed).ceil() + 450;
    _activeSegmentWatchdog = Timer(Duration(milliseconds: expectedMs), () {
      unawaited(_player.pause());
      finish();
    });

    await _player.play();
    await completer.future;
  }

  Future<void> _playSegmentWithSeekWatchdog({
    required String filePath,
    required int startMs,
    required int endMs,
    required double speed,
  }) async {
    if (_loadedFilePath != filePath) {
      await _player.setFilePath(filePath);
      _loadedFilePath = filePath;
    }
    await _player.setSpeed(speed);
    await _player.seek(Duration(milliseconds: startMs));

    final completer = Completer<void>();
    _activeSegmentCompleter = completer;
    var playbackStarted = false;

    void finish({bool pausePlayer = true}) {
      _clearSegmentTrackers();
      if (pausePlayer) {
        unawaited(_player.pause());
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    _activeSegmentPosSub = _player.positionStream.listen((position) {
      if (position.inMilliseconds >= endMs) {
        finish(pausePlayer: true);
      }
    });

    _activeSegmentStateSub = _player.playerStateStream.listen((playerState) {
      if (playerState.playing) {
        playbackStarted = true;
      }
      if (!playbackStarted) return;

      final done = playerState.processingState == ProcessingState.completed ||
          (playerState.processingState == ProcessingState.idle &&
              !playerState.playing);
      if (done) {
        finish(pausePlayer: false);
      }
    });

    final expectedMs = ((endMs - startMs) / speed).ceil() + 250;
    _activeSegmentWatchdog = Timer(Duration(milliseconds: expectedMs), () {
      finish(pausePlayer: true);
    });

    await _player.play();
    await completer.future;
  }

  void _clearSegmentTrackers() {
    _activeSegmentWatchdog?.cancel();
    _activeSegmentWatchdog = null;
    final posSub = _activeSegmentPosSub;
    _activeSegmentPosSub = null;
    if (posSub != null) {
      unawaited(posSub.cancel());
    }
    final stateSub = _activeSegmentStateSub;
    _activeSegmentStateSub = null;
    if (stateSub != null) {
      unawaited(stateSub.cancel());
    }
  }

  void _cancelActiveSegmentPlayback() {
    _clearSegmentTrackers();
    final completer = _activeSegmentCompleter;
    _activeSegmentCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> pause() => _player.pause();

  /// Zatrzymuje główny odtwarzacz ORAZ cichy odtwarzacz keep-alive.
  /// Anuluje ewentualne oczekujące wycinki A–B i zwalnia ścieżkę pliku.
  Future<void> stop() async {
    _cancelActiveSegmentPlayback();
    _loadedFilePath = null;
    unawaited(stopBackgroundKeepAlive());
    await _player.stop();
  }

  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed.clamp(0.6, 1.5));
  }

  Future<void> dispose() async {
    _keepAliveWanted = false;
    _cancelActiveSegmentPlayback();
    _loadedFilePath = null;
    await _keepAlivePlayer?.dispose();
    _keepAlivePlayer = null;
    await _player.dispose();
  }
}