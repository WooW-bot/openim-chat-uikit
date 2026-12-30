import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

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
    this.onNotice,
    this.onError,
  });

  final MeetingInfo meeting;
  final Future<CallCertificate> Function(String roomID, String userID)
      fetchCertificate;

  /// Optional non-fatal notice callback (e.g. camera unavailable fallback).
  final void Function(String message)? onNotice;

  final void Function(Object error)? onError;

  static const Duration _toggleCooldown = Duration(milliseconds: 300);
  static const int _autoMuteThreshold = 6;
  static const int _maxVideoPublishers = 16;
  final AsyncActionGuard _micToggleGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);
  final AsyncActionGuard _cameraToggleGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);
  final AsyncActionGuard _cameraSwitchGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);
  final AsyncActionGuard _speakerToggleGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);
  final AsyncActionGuard _screenShareGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);

  Room? _room;
  EventsListener<RoomEvent>? _listener;
  Timer? _durationTimer;
  final Stopwatch _meetingStopwatch = Stopwatch();

  bool _connecting = false;
  bool _connected = false;
  bool _disconnected = false;
  bool _leaving = false;
  bool _micEnabled = true;
  bool _cameraEnabled = true;
  bool _screenShareEnabled = false;
  bool _speakerEnabled = true;
  bool _isFrontCamera = true;
  bool _disposed = false;
  bool _canEndRoom = false;
  int _durationSeconds = 0;
  Set<String> _activeSpeakerIds = const {};
  List<MeetingParticipant> _participants = const [];

  bool get isConnecting => _connecting;
  bool get isConnected => _connected;
  bool get isDisconnected => _disconnected;
  bool get isHost => meeting.creatorUserID == _selfUserID;
  bool get canEnd => isHost || _canEndRoom;

  void setCanEndRoom(bool value) {
    if (_canEndRoom == value) return;
    _canEndRoom = value;
    _safeNotify();
  }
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
    _leaving = false;
    _safeNotify();

    try {
      final cert = await fetchCertificate(meeting.meetingID, _selfUserID);
      if (_disposed) return;

      final room = Room(
        roomOptions: const RoomOptions(
          adaptiveStream: true,
          dynacast: true,
          defaultCameraCaptureOptions: CameraCaptureOptions(
            params: VideoParametersPresets.h540_169,
          ),
          defaultVideoPublishOptions: VideoPublishOptions(
            simulcast: true,
          ),
        ),
      );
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
          final wasConnected = _connected;
          _connected = false;
          _durationTimer?.cancel();
          _meetingStopwatch.stop();
          if (wasConnected && !_leaving && !_disposed) {
            _disconnected = true;
            onNotice?.call('会议连接已断开');
          }
          _safeNotify();
        });

      await room.connect(
        cert.url,
        cert.token,
        connectOptions: const ConnectOptions(autoSubscribe: true),
      );
      if (_disposed || _room != room) {
        await _disposeRoom();
        return;
      }

      if (room.remoteParticipants.length >= _autoMuteThreshold) {
        _micEnabled = false;
        _cameraEnabled = false;
        onNotice?.call('当前参会人数较多，已默认静音并关闭摄像头');
      }

      if (_micEnabled) {
        try {
          await room.localParticipant?.setMicrophoneEnabled(true);
        } catch (e) {
          debugPrint('MeetingController enable mic failed: $e');
          _micEnabled = false;
          onNotice?.call('麦克风不可用，已静音入会');
        }
      }
      if (_cameraEnabled) {
        try {
          await room.localParticipant?.setCameraEnabled(true);
        } catch (e) {
          debugPrint('MeetingController enable camera failed: $e');
          _cameraEnabled = false;
          onNotice?.call('摄像头不可用，已关闭摄像头入会');
        }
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
    _leaving = true;
    _durationTimer?.cancel();
    _durationTimer = null;
    _meetingStopwatch
      ..stop()
      ..reset();
    _connected = false;
    unawaited(_setAndroidScreenShareService(false));
    _safeNotify();
    await _disposeRoom();
  }

  Future<void> toggleMic() => _micToggleGuard.run(() async {
        final room = _room;
        if (_disposed || room == null || !_connected) return;
        final prev = _micEnabled;
        final next = !prev;
        _micEnabled = next;
        _safeNotify();
        try {
          await room.localParticipant?.setMicrophoneEnabled(next);
          if (!_disposed && _room == room && _connected) {
            _syncParticipants();
          }
        } catch (e) {
          debugPrint('MeetingController.toggleMic failed: $e');
          if (_disposed || _room != room || !_connected) return;
          _micEnabled = prev;
          _safeNotify();
          if (next) {
            onNotice?.call('麦克风不可用，请检查权限');
          }
        }
      });

  Future<void> toggleCamera() => _cameraToggleGuard.run(() async {
        final room = _room;
        if (_disposed || room == null || !_connected) return;
        final prev = _cameraEnabled;
        final next = !prev;
        if (next) {
          final activeRemoteVideoCount = room.remoteParticipants.values
              .where(
                (p) => p.videoTrackPublications.any(
                  (pub) =>
                      !pub.isScreenShare && pub.track != null && !pub.muted,
                ),
              )
              .length;
          if (activeRemoteVideoCount >= _maxVideoPublishers) {
            onNotice?.call('当前开启摄像头人数已达上限（$_maxVideoPublishers 人）');
            return;
          }
        }
        _cameraEnabled = next;
        _safeNotify();
        try {
          await room.localParticipant?.setCameraEnabled(next);
          if (!_disposed && _room == room && _connected) {
            _syncParticipants();
          }
        } catch (e) {
          debugPrint('MeetingController.toggleCamera failed: $e');
          if (_disposed || _room != room || !_connected) return;
          _cameraEnabled = prev;
          _safeNotify();
          if (next) {
            onNotice?.call('摄像头不可用，请检查权限或是否被占用');
          }
        }
      });

  Future<void> switchCamera() => _cameraSwitchGuard.run(() async {
        final room = _room;
        if (_disposed || room == null || !_connected || !_cameraEnabled) return;
        final pubs = room.localParticipant?.videoTrackPublications ?? const [];
        LocalVideoTrack? localTrack;
        for (final p in pubs) {
          if (!p.isScreenShare && p.track is LocalVideoTrack) {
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
          if (!_disposed && _room == room && _connected) {
            _isFrontCamera = nextFront;
            _safeNotify();
          }
        } catch (e) {
          debugPrint('MeetingController.switchCamera failed: $e');
          if (!_disposed && _room == room && _connected) {
            onNotice?.call('无法切换摄像头');
          }
        }
      });

  Future<void> toggleSpeaker() => _speakerToggleGuard.run(() async {
        if (_disposed || !_connected) return;
        final prev = _speakerEnabled;
        final next = !prev;
        _speakerEnabled = next;
        _safeNotify();
        try {
          await AudioManager.instance.setSpeakerOutputPreferred(next);
        } catch (e) {
          debugPrint('MeetingController.toggleSpeaker failed: $e');
          if (_disposed || !_connected) return;
          _speakerEnabled = prev;
          _safeNotify();
        }
      });

  static const MethodChannel _screenShareChannel =
      MethodChannel('openim_chat_uikit/screen_share');

  static Future<void> _setAndroidScreenShareService(bool start) async {
    if (!Platform.isAndroid) return;
    try {
      await _screenShareChannel.invokeMethod<void>(start ? 'start' : 'stop');
    } catch (_) {}
  }

  Future<void> toggleScreenShare() => _screenShareGuard.run(() async {
        final room = _room;
        if (_disposed || room == null || !_connected) return;
        final next = !_screenShareEnabled;
        try {
          if (next) {
            await _setAndroidScreenShareService(true);
            await Future<void>.delayed(const Duration(milliseconds: 120));
          }
          await room.localParticipant?.setScreenShareEnabled(next);
          if (!next) {
            await _setAndroidScreenShareService(false);
          }
          if (!_disposed && _room == room && _connected) {
            _screenShareEnabled = next;
            _syncParticipants();
          }
        } catch (e) {
          debugPrint('MeetingController.toggleScreenShare failed: $e');
          if (next) {
            await _setAndroidScreenShareService(false);
          }
          if (!_disposed && _room == room && _connected) {
            onNotice?.call(next ? '无法开启屏幕共享' : '停止屏幕共享失败');
          }
        }
      });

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
      final wasSharing = _screenShareEnabled;
      _screenShareEnabled = sharing;
      if (wasSharing && !sharing) {
        unawaited(_setAndroidScreenShareService(false));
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
    _meetingStopwatch
      ..reset()
      ..start();
    _durationSeconds = 0;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      final elapsed = _meetingStopwatch.elapsed.inSeconds;
      if (elapsed != _durationSeconds) {
        _durationSeconds = elapsed;
        _safeNotify();
      }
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
    _leaving = true;
    _durationTimer?.cancel();
    _meetingStopwatch
      ..stop()
      ..reset();
    _disposeRoom();
    super.dispose();
  }
}
