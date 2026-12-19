import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Mirrors this machine's screen, with its sound, to the reception screen.
///
/// The offer is made here and the screen answers; the picture goes straight
/// between the two machines on the office network. No STUN and no TURN, so
/// nothing is ever looked up outside the office and the delay stays small.
class LiveCapture {
  RTCPeerConnection? _pc;
  MediaStream? _stream;
  String? _sessionId;

  String? get sessionId => _sessionId;

  bool get running => _sessionId != null;

  /// Starts the capture and returns the offer the screen answers.
  ///
  /// On Windows the plugin keeps its own list of what can be captured, and
  /// reads the source by id from that list. A request that names no source
  /// asks for «0», which is not in the list until the list has been asked for,
  /// so the list is asked for first and the first screen is named by its own
  /// id.
  Future<Map<String, dynamic>> start({int frameRate = 15}) async {
    await stop();
    final String? screen = await firstScreenId();
    final MediaStream stream = await navigator.mediaDevices.getDisplayMedia(
      <String, dynamic>{
        'video': <String, dynamic>{
          if (screen != null)
            'deviceId': <String, dynamic>{'exact': screen},
          'frameRate': frameRate,
          'width': 1280,
          'height': 720,
        },
        'audio': true,
      },
    );
    _stream = stream;
    final RTCPeerConnection pc = await createPeerConnection(<String, dynamic>{
      'sdpSemantics': 'unified-plan',
      'iceServers': <Map<String, dynamic>>[],
    });
    _pc = pc;
    for (final MediaStreamTrack track in stream.getTracks()) {
      await pc.addTrack(track, stream);
    }
    final RTCSessionDescription offer = await pc.createOffer(
      <String, dynamic>{},
    );
    await pc.setLocalDescription(offer);
    _sessionId = 'live-${DateTime.now().millisecondsSinceEpoch}';
    return <String, dynamic>{
      'type': offer.type ?? 'offer',
      'sdp': offer.sdp ?? '',
    };
  }

  /// The id of the first screen this machine can capture, or null when the
  /// platform does not list screens. A failure here is not reported: the
  /// capture that follows says what went wrong, in its own words.
  Future<String?> firstScreenId() async {
    try {
      final List<DesktopCapturerSource> screens = await desktopCapturer
          .getSources(types: <SourceType>[SourceType.Screen]);
      if (screens.isEmpty) return null;
      return screens.first.id;
    } catch (_) {
      return null;
    }
  }

  /// Applies the answer the screen sent back.
  Future<void> accept(Map<String, dynamic> answer) async {
    final RTCPeerConnection? pc = _pc;
    if (pc == null) return;
    await pc.setRemoteDescription(
      RTCSessionDescription(
        answer['sdp'] as String? ?? '',
        answer['type'] as String? ?? 'answer',
      ),
    );
  }

  /// Stops the capture and releases the camera-like devices the system lent.
  Future<void> stop() async {
    for (final MediaStreamTrack track
        in _stream?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }
    await _stream?.dispose();
    await _pc?.close();
    _stream = null;
    _pc = null;
    _sessionId = null;
  }
}

/// What to tell the person when the broadcast does not start: the reason the
/// system gave, not a guess about a permission Windows does not have.
String liveFailureLine(Object error) {
  String why = '$error'.trim();
  why = why.replaceFirst('Exception: ', '');
  why = why.replaceFirst('Unable to getDisplayMedia: ', '');
  why = why.replaceAll(RegExp(r'\s+'), ' ');
  if (why.isEmpty) return 'مش قادر أبدأ البث. مفيش تفاصيل من النظام.';
  return 'مش قادر أبدأ البث. السبب من النظام: $why';
}
