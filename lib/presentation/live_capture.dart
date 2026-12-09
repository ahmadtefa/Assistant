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
  Future<Map<String, dynamic>> start({int frameRate = 15}) async {
    await stop();
    final MediaStream stream = await navigator.mediaDevices.getDisplayMedia(
      <String, dynamic>{
        'video': <String, dynamic>{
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
