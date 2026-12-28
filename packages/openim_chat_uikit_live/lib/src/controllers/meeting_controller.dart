import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:livekit_client/livekit_client.dart';

import '../models/call_models.dart';
import '../models/meeting_models.dart';

/// Snapshot of a participant rendered in [MeetingRoomPage].
class MeetingParticipant {
  const MeetingParticipant({
    required this.identity,
    required this.name,
    required this.isLocal,
    required this.micEnabled,
    this.isSpeaking = false,
    this.isScreenSharing = false,
    this.videoTrack,
  });

  final String identity;
  final String name;
  final bool isLocal;
  final bool micEnabled;
  final bool isSpeaking;
  final bool isScreenSharing;
  final VideoTrack? videoTrack;
}

/// Pure [ChangeNotifier] controller for a multi-party LiveKit meeting room.
class MeetingController extends ChangeNotifier {
  MeetingController({
    required this.meeting,
    required this.fetchCertificate,
    this.onError,
  });

  final MeetingInfo meeting;
  final Future<CallCertificate> Function(String roomID, String userID)
      fetchCertificate;
  final void Function(Object error)? onError;

  Room? _room;
  EventsListener<RoomEvent>? _listener;
  Timer? _durationTimer;

  bool _connecting = false;
  bool _connected = false;
  bool _micEnabled = true;
  bool _cameraEnabled = true;
  bool _screenShareEnabled = false;
  bool _speakerEnabled = true;
  bool _isFrontCamera = true;
  bool _disposed = false;
  int _durationSeconds = 0;
  Set<String> _activeSpeakerIds = const {};
  List<MeetingParticipant> _participants = const [];

  bool get isConnecting => _connecting;
  bool get isConnected => _connected;
  bool get micEnabled => _micEnabled;
  bool get cameraEnabled => _cameraEnabled;
  bool get screenShareEnabled => _screenShareEnabled;
  bool get speakerEnabled => _speakerEnabled;
  int get durationSeconds => _durationSeconds;
  List<MeetingParticipant> get participants => _participants;

  String get formattedDuration {
    final m = (_durationSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (_durationSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String get _selfUserID => OpenIM.iMManager.userID;

  Future<void> join() async {
    if (_disposed || _connecting || _connected) return;
    _connecting = true;
    _safeNotify();

    try {
      final cert = await fetchCertificate(meeting.meetingID, _selfUserID);
      if (_disposed) return;

      final room = Room();
      final listener = room.createListener();
      _room = room;
      _listener = listener;

      listener
        ..on<ParticipantConnectedEvent>((_) => _syncParticipants())
        ..on<ParticipantDisconnectedEvent>((_) => _syncParticipants())
        ..on<TrackSubscribedEvent>((_) => _syncParticipants())
        ..on<TrackUnsubscribedEvent>((_) => _syncParticipants())
        ..on<LocalTrackPublishedEvent>((_) => _syncParticipants())
        ..on<LocalTrackUnpublishedEvent>((_) => _syncParticipants())
        ..on<TrackMutedEvent>((_) => _syncParticipants())
        ..on<TrackUnmutedEvent>((_) => _syncParticipants())
        ..on<ActiveSpeakersChangedEvent>((event) {
          _activeSpeakerIds = event.speakers.map((p) => p.identity).toSet();
          _syncParticipants();
        })
        ..on<RoomDisconnectedEvent>((_) {
          _connected = false;
          _durationTimer?.cancel();
          _safeNotify();
        });

      await room.connect(
        cert.url,
        cert.token,
        connectOptions: const ConnectOptions(autoSubscribe: true),
      );
      if (_disposed) {
        await _disposeRoom();
        return;
      }

      try {
        await room.localParticipant?.setMicrophoneEnabled(_micEnabled);
      } catch (e) {
        debugPrint('MeetingController enable mic failed: $e');
      }
      try {
        await room.localParticipant?.setCameraEnabled(_cameraEnabled);
      } catch (e) {
        debugPrint('MeetingController enable camera failed: $e');
      }
      try {
        await AudioManager.instance.setSpeakerOutputPreferred(_speakerEnabled);
      } catch (_) {}

      _connected = true;
      _durationSeconds = 0;
      _startTimer();
      _syncParticipants();
    } catch (e) {
      debugPrint('MeetingController.join failed: $e');
      onError?.call(e);
      await _disposeRoom();
    } finally {
      _connecting = false;
      _safeNotify();
    }
  }

  Future<void> leave() async {
    _durationTimer?.cancel();
    _durationTimer = null;
    _connected = false;
    _safeNotify();
    await _disposeRoom();
  }

  Future<void> toggleMic() async {
    final next = !_micEnabled;
    _micEnabled = next;
    _safeNotify();
    try {
      await _room?.localParticipant?.setMicrophoneEnabled(next);
      _syncParticipants();
    } catch (e) {
      debugPrint('MeetingController.toggleMic failed: $e');
    }
  }

  Future<void> toggleCamera() async {
    final next = !_cameraEnabled;
    _cameraEnabled = next;
    _safeNotify();
    try {
      await _room?.localParticipant?.setCameraEnabled(next);
      _syncParticipants();
    } catch (e) {
      debugPrint('MeetingController.toggleCamera failed: $e');
    }
  }

  Future<void> switchCamera() async {
    final pubs = _room?.localParticipant?.videoTrackPublications ?? const [];
    LocalVideoTrack? localTrack;
    for (final p in pubs) {
      if (p.track is LocalVideoTrack) {
        localTrack = p.track as LocalVideoTrack;
        break;
      }
    }
    if (localTrack == null) return;
    final nextFront = !_isFrontCamera;
    try {
      await localTrack.setCameraPosition(
        nextFront ? CameraPosition.front : CameraPosition.back,
      );
      _isFrontCamera = nextFront;
      _safeNotify();
    } catch (e) {
      debugPrint('MeetingController.switchCamera failed: $e');
    }
  }

  Future<void> toggleSpeaker() async {
    final next = !_speakerEnabled;
    _speakerEnabled = next;
    _safeNotify();
    try {
      await AudioManager.instance.setSpeakerOutputPreferred(next);
    } catch (_) {}
  }

  Future<void> toggleScreenShare() async {
    final next = !_screenShareEnabled;
    try {
      await _room?.localParticipant?.setScreenShareEnabled(next);
      _screenShareEnabled = next;
      _syncParticipants();
    } catch (e) {
      debugPrint('MeetingController.toggleScreenShare failed: $e');
      onError?.call(e);
    }
  }

  void _syncParticipants() {
    final room = _room;
    if (room == null || _disposed) return;

    final list = <MeetingParticipant>[];
    final local = room.localParticipant;
    if (local != null) {
      VideoTrack? video;
      bool sharing = false;
      for (final p in local.videoTrackPublications) {
        if (p.isScreenShare && !p.muted && p.track is VideoTrack) {
          video = p.track as VideoTrack;
          sharing = true;
          break;
        }
      }
      if (video == null) {
        for (final p in local.videoTrackPublications) {
          if (!p.muted && p.track is VideoTrack) {
            video = p.track as VideoTrack;
            break;
          }
        }
      }
      list.add(
        MeetingParticipant(
          identity: local.identity,
          name: local.name.isNotEmpty ? local.name : local.identity,
          isLocal: true,
          micEnabled: _micEnabled,
          isSpeaking: _activeSpeakerIds.contains(local.identity),
          isScreenSharing: sharing,
          videoTrack: (sharing || _cameraEnabled) ? video : null,
        ),
      );
    }

    for (final remote in room.remoteParticipants.values) {
      VideoTrack? video;
      bool sharing = false;
      for (final p in remote.videoTrackPublications) {
        if (p.isScreenShare && !p.muted && p.track is VideoTrack) {
          video = p.track as VideoTrack;
          sharing = true;
          break;
        }
      }
      if (video == null) {
        for (final p in remote.videoTrackPublications) {
          if (!p.muted && p.track is VideoTrack) {
            video = p.track as VideoTrack;
            break;
          }
        }
      }
      list.add(
        MeetingParticipant(
          identity: remote.identity,
          name: remote.name.isNotEmpty ? remote.name : remote.identity,
          isLocal: false,
          micEnabled: remote.isMicrophoneEnabled(),
          isSpeaking: _activeSpeakerIds.contains(remote.identity),
          isScreenSharing: sharing,
          videoTrack: video,
        ),
      );
    }

    _participants = list;
    _safeNotify();
  }

  void _startTimer() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      _durationSeconds++;
      _safeNotify();
    });
  }

  Future<void> _disposeRoom() async {
    final listener = _listener;
    final room = _room;
    _listener = null;
    _room = null;
    try {
      await listener?.dispose();
    } catch (_) {}
    try {
      await room?.disconnect();
    } catch (_) {}
    try {
      await room?.dispose();
    } catch (_) {}
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _durationTimer?.cancel();
    _disposeRoom();
    super.dispose();
  }
}
