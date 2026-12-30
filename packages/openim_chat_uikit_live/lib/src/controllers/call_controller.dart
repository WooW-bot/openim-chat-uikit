import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

import '../models/call_models.dart';

/// Pure [ChangeNotifier] controller for 1v1 audio/video calls backed by
/// OpenIM online-only custom signaling (`200..204`) and LiveKit.
///
/// Wire-compatible with `openim-flutter-demo`'s `openim_live` package.
class CallController extends ChangeNotifier {
  CallController({
    required this.fetchCertificate,
    this.eventBridge,
    this.onIncomingCall,
    this.onResolvePeerInfo,
    this.onBusyLine,
    this.onOtherDeviceHandled,
    this.onNotice,
    this.onError,
  });

  /// Fetches LiveKit `{url, token}` credentials for [roomID] and [userID].
  final Future<CallCertificate> Function(String roomID, String userID)
      fetchCertificate;

  final UIKitEventBridge? eventBridge;

  /// Triggered when an incoming 1v1 call invitation (`customType: 200`) arrives.
  /// Host apps typically push `CallPage` inside this callback.
  final void Function(CallController controller)? onIncomingCall;

  /// Optional resolver for peer display name and avatar on incoming calls.
  final Future<({String name, String? avatar})> Function(String userID)?
      onResolvePeerInfo;

  /// Optional non-fatal notice callback (e.g. camera unavailable fallback).
  final void Function(String message)? onNotice;

  /// Optional error callback for surfacing toast/snackbar messages.
  final void Function(Object error)? onError;

  /// Called when the server reports the callee is already in another call.
  final void Function(List<String> busyUserIDs)? onBusyLine;

  /// Called when another logged-in device of the current user accepts or
  /// rejects the incoming invitation.
  final void Function(bool accepted)? onOtherDeviceHandled;

  StreamSubscription<Message>? _signalSub;
  EventsListener<RoomEvent>? _roomListener;
  Room? _room;
  Timer? _ringTimer;
  Timer? _durationTimer;
  final Stopwatch _callStopwatch = Stopwatch();

  CallState _state = CallState.idle;
  CallType _callType = CallType.audio;
  CallInvitation? _invitation;
  String? _peerUserID;
  String _peerName = '';
  String? _peerAvatar;
  int _durationSeconds = 0;
  bool _micEnabled = true;
  bool _cameraEnabled = true;
  bool _speakerEnabled = false;
  bool _isFrontCamera = true;
  bool _isOutgoing = false;
  static const Duration _toggleCooldown = Duration(milliseconds: 300);
  final AsyncActionGuard _cameraToggleGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);
  final AsyncActionGuard _cameraSwitchGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);
  final AsyncActionGuard _micToggleGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);
  final AsyncActionGuard _speakerToggleGuard =
      AsyncActionGuard(cooldown: _toggleCooldown);
  bool _finishing = false;
  bool _disposed = false;
  LocalVideoTrack? _localVideoTrack;
  RemoteVideoTrack? _remoteVideoTrack;
  bool _remoteVideoMuted = false;
  int _roomSeq = 0;

  CallState get state => _state;
  CallType get callType => _callType;
  String? get peerUserID => _peerUserID;
  String get peerName => _peerName.isNotEmpty ? _peerName : (_peerUserID ?? '');
  String? get peerAvatar => _peerAvatar;
  int get durationSeconds => _durationSeconds;
  bool get micEnabled => _micEnabled;
  bool get cameraEnabled => _cameraEnabled;
  bool get speakerEnabled => _speakerEnabled;
  bool get isBusy => _state != CallState.idle && _state != CallState.ended;
  bool get isOutgoing => _isOutgoing;
  LocalVideoTrack? get localVideoTrack => _localVideoTrack;
  RemoteVideoTrack? get remoteVideoTrack => _remoteVideoTrack;
  bool get remoteVideoMuted => _remoteVideoMuted;

  String get formattedDuration {
    final m = (_durationSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (_durationSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String get _selfUserID => OpenIM.iMManager.userID;

  int get _platformID {
    if (Platform.isIOS) return 1;
    if (Platform.isAndroid) return 2;
    if (Platform.isMacOS) return 4;
    if (Platform.isWindows) return 3;
    return 7;
  }

  /// Starts listening for incoming call signaling messages.
  void startListening() {
    _signalSub?.cancel();
    final bridge = eventBridge ?? UIKitEventBridge.instance;
    _signalSub = bridge.onlineOnlyMessages.listen(_handleOnlineMessage);
  }

  void stopListening() {
    _signalSub?.cancel();
    _signalSub = null;
  }

  /// Initiates an outgoing 1v1 audio or video call.
  Future<void> startCall({
    required String peerUserID,
    required CallType type,
    String? peerName,
    String? peerAvatar,
  }) async {
    if (_disposed || isBusy) return;
    _isOutgoing = true;
    _callType = type;
    _peerUserID = peerUserID;
    _peerName = peerName?.trim() ?? '';
    _peerAvatar = peerAvatar;
    _durationSeconds = 0;
    _micEnabled = true;
    _cameraEnabled = type == CallType.video;
    _speakerEnabled = type == CallType.video;
    _isFrontCamera = true;
    _localVideoTrack = null;
    _remoteVideoTrack = null;
    _remoteVideoMuted = false;

    final roomID =
        'call_${_selfUserID}_${peerUserID}_${DateTime.now().millisecondsSinceEpoch}_${_roomSeq++}';
    final invitation = CallInvitation(
      inviterUserID: _selfUserID,
      inviteeUserIDList: [peerUserID],
      roomID: roomID,
      mediaType: type == CallType.video ? 'video' : 'audio',
      sessionType: 1,
      timeout: 30,
      platformID: _platformID,
    );
    _invitation = invitation;
    _setState(CallState.calling);
    _startRingTimeout(invitation.timeout);

    try {
      final cert = await fetchCertificate(roomID, _selfUserID);
      if (_disposed || _state == CallState.ended || _state == CallState.idle) {
        return;
      }
      if (cert.busyLineUserIDList.isNotEmpty) {
        onBusyLine?.call(cert.busyLineUserIDList);
        await _finish(recordState: null);
        return;
      }
      await _connectRoom(cert);
      if (_disposed || _state == CallState.ended || _state == CallState.idle) {
        return;
      }
      await _sendSignal(
        customType: CallSignalingType.invite,
        invitation: invitation,
        recvUserID: peerUserID,
      );
    } catch (e) {
      debugPrint('CallController.startCall failed: $e');
      onError?.call(e);
      await _finish(recordState: null);
    }
  }

  /// Accepts an incoming 1v1 call invitation.
  Future<void> accept() async {
    final inv = _invitation;
    if (_disposed || inv == null || _state != CallState.incoming) return;
    _cancelRingTimer();
    _setState(CallState.connecting);

    try {
      final cert = await fetchCertificate(inv.roomID, _selfUserID);
      if (_disposed || _state == CallState.ended || _state == CallState.idle) {
        return;
      }
      await _connectRoom(cert);
      if (_disposed || _state == CallState.ended || _state == CallState.idle) {
        return;
      }
      await _sendSignal(
        customType: CallSignalingType.accept,
        invitation: inv,
        recvUserID: inv.inviterUserID,
      );
      if (_state == CallState.connecting) {
        _setState(CallState.connected);
        _startDurationTimer();
      }
    } catch (e) {
      debugPrint('CallController.accept failed: $e');
      if (!_disposed && _state != CallState.ended && _state != CallState.idle) {
        unawaited(_sendSignal(
          customType: CallSignalingType.reject,
          invitation: inv,
          recvUserID: inv.inviterUserID,
        ));
      }
      onError?.call(e);
      await _finish(recordState: null);
    }
  }

  /// Rejects an incoming 1v1 call invitation.
  Future<void> reject() async {
    final inv = _invitation;
    if (_disposed || _finishing || inv == null) return;
    _cancelRingTimer();
    unawaited(_sendSignal(
      customType: CallSignalingType.reject,
      invitation: inv,
      recvUserID: inv.inviterUserID,
    ));
    await _finish(recordState: 'reject');
  }

  /// Cancels an outgoing call before the peer answers.
  Future<void> cancel() async {
    final inv = _invitation;
    if (_disposed || _finishing || inv == null) return;
    _cancelRingTimer();
    final recv = _peerUserID ?? inv.inviteeUserIDList.firstOrNull;
    if (recv != null && recv.isNotEmpty) {
      unawaited(_sendSignal(
        customType: CallSignalingType.cancel,
        invitation: inv,
        recvUserID: recv,
      ));
    }
    await _finish(recordState: 'cancel');
  }

  /// Hangs up an active call and records its duration.
  Future<void> hangup() async {
    final inv = _invitation;
    if (_disposed || _finishing || inv == null) return;
    if (_state == CallState.calling) {
      await cancel();
      return;
    }
    if (_state == CallState.incoming) {
      await reject();
      return;
    }
    final recv = _peerUserID;
    if (recv != null && recv.isNotEmpty) {
      unawaited(_sendSignal(
        customType: CallSignalingType.hangup,
        invitation: inv,
        recvUserID: recv,
      ));
    }
    await _finish(recordState: 'hangup');
  }

  Future<void> toggleMic() => _micToggleGuard.run(() async {
        final room = _room;
        if (_disposed || room == null || !isBusy) return;
        final prev = _micEnabled;
        final next = !prev;
        _micEnabled = next;
        _safeNotify();
        try {
          await room.localParticipant?.setMicrophoneEnabled(next);
        } catch (e) {
          debugPrint('toggleMic failed: $e');
          if (_disposed || _room != room || !isBusy) return;
          _micEnabled = prev;
          _safeNotify();
        }
      });

  Future<void> toggleCamera() => _cameraToggleGuard.run(() async {
        final room = _room;
        if (_disposed || room == null || !isBusy) return;
        final prev = _cameraEnabled;
        final next = !prev;
        _cameraEnabled = next;
        _safeNotify();
        try {
          await room.localParticipant?.setCameraEnabled(next);
          if (!_disposed && _room == room && isBusy) {
            _syncLocalVideoTrack();
          }
        } catch (e) {
          debugPrint('toggleCamera failed: $e');
          if (_disposed || _room != room || !isBusy) return;
          _cameraEnabled = prev;
          _safeNotify();
          if (next) {
            onNotice?.call('摄像头不可用，请检查权限或是否被占用');
          }
        }
      });

  Future<void> toggleSpeaker() => _speakerToggleGuard.run(() async {
        if (_disposed || !isBusy) return;
        final prev = _speakerEnabled;
        final next = !prev;
        _speakerEnabled = next;
        _safeNotify();
        try {
          await AudioManager.instance.setSpeakerOutputPreferred(next);
        } catch (e) {
          debugPrint('toggleSpeaker failed: $e');
          if (_disposed || !isBusy) return;
          _speakerEnabled = prev;
          _safeNotify();
        }
      });

  Future<void> switchCamera() => _cameraSwitchGuard.run(() async {
        final track = _localVideoTrack;
        if (_disposed || track == null || !isBusy) return;
        final nextFront = !_isFrontCamera;
        try {
          await track.setCameraPosition(
            nextFront ? CameraPosition.front : CameraPosition.back,
          );
          if (!_disposed && _localVideoTrack == track && isBusy) {
            _isFrontCamera = nextFront;
            _safeNotify();
          }
        } catch (e) {
          debugPrint('switchCamera failed: $e');
          if (!_disposed && _localVideoTrack == track && isBusy) {
            onNotice?.call('无法切换摄像头');
          }
        }
      });

  void _handleOnlineMessage(Message msg) {
    if (_disposed || msg.contentType != MessageType.custom) return;
    final raw = msg.customElem?.data;
    if (raw == null || raw.isEmpty) return;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final customType = (decoded['customType'] as num?)?.toInt();
      if (!CallSignalingType.isCallSignal(customType)) return;
      final data = decoded['data'];
      if (data is! Map) return;

      final inv = CallInvitation.fromJson(Map<String, dynamic>.from(data));
      if (inv.sessionType != 1) return; // 1v1 only for now.

      switch (customType) {
        case CallSignalingType.invite:
          if (inv.inviterUserID == _selfUserID) return;
          if (isBusy) {
            // Notify caller immediately so they do not wait 30s to timeout
            // when the backend /user/rtc/get_token omits busyLineUserIDList.
            unawaited(_sendSignal(
              customType: CallSignalingType.busy,
              invitation: inv,
              recvUserID: inv.inviterUserID,
            ));
            return;
          }
          _isOutgoing = false;
          _invitation = inv;
          _callType = inv.callType;
          _peerUserID = inv.inviterUserID;
          _peerName = '';
          _peerAvatar = null;
          _durationSeconds = 0;
          _micEnabled = true;
          _cameraEnabled = inv.callType == CallType.video;
          _speakerEnabled = inv.callType == CallType.video;
          _isFrontCamera = true;
          _localVideoTrack = null;
          _remoteVideoTrack = null;
          _remoteVideoMuted = false;
          _setState(CallState.incoming);
          _startRingTimeout(inv.timeout + 2);
          _resolvePeer(inv.inviterUserID);
          onIncomingCall?.call(this);
          break;
        case CallSignalingType.accept:
          if (!_matchesActiveRoom(inv)) return;
          _cancelRingTimer();
          if (_state == CallState.incoming) {
            // Only treat as handled on another device if sent by self userID.
            if (msg.sendID == _selfUserID) {
              onOtherDeviceHandled?.call(true);
              _finish(recordState: null);
            }
            return;
          }
          if (_isOutgoing && _state != CallState.connected) {
            _setState(CallState.connected);
            _startDurationTimer();
          }
          break;
        case CallSignalingType.reject:
          if (!_matchesActiveRoom(inv)) return;
          _cancelRingTimer();
          if (_state == CallState.incoming) {
            if (msg.sendID == _selfUserID) {
              onOtherDeviceHandled?.call(false);
              _finish(recordState: null);
            }
            return;
          }
          // Callee already wrote the single 901 'reject' record.
          _finish(recordState: null);
          break;
        case CallSignalingType.cancel:
          if (!_matchesActiveRoom(inv)) return;
          _cancelRingTimer();
          // Caller already wrote the single 901 'cancel'/'timeout' record.
          _finish(recordState: null);
          break;
        case CallSignalingType.hangup:
          if (!_matchesActiveRoom(inv)) return;
          _cancelRingTimer();
          _finish(recordState: null);
          break;
        case CallSignalingType.busy:
          if (!_matchesActiveRoom(inv)) return;
          if (!_isOutgoing || _state != CallState.calling) return;
          _cancelRingTimer();
          final busyId = msg.sendID ?? inv.inviteeUserIDList.firstOrNull ?? '';
          onBusyLine?.call(busyId.isEmpty ? const [] : [busyId]);
          _finish(recordState: null);
          break;
      }
    } catch (e) {
      debugPrint('CallController._handleOnlineMessage failed: $e');
    }
  }

  bool _matchesActiveRoom(CallInvitation incoming) =>
      _invitation != null && _invitation!.roomID == incoming.roomID;

  Future<void> _resolvePeer(String userID) async {
    final resolver = onResolvePeerInfo;
    if (resolver == null) return;
    try {
      final info = await resolver(userID);
      if (_disposed || _peerUserID != userID) return;
      _peerName = info.name;
      _peerAvatar = info.avatar;
      _safeNotify();
    } catch (_) {}
  }

  Future<void> _connectRoom(CallCertificate cert) async {
    await _disposeRoom();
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
    _roomListener = listener;

    listener
      ..on<TrackSubscribedEvent>((event) {
        if (event.track is RemoteVideoTrack) {
          _remoteVideoTrack = event.track as RemoteVideoTrack;
          _remoteVideoMuted = event.publication.muted;
          _safeNotify();
        }
      })
      ..on<TrackUnsubscribedEvent>((event) {
        if (event.track == _remoteVideoTrack) {
          _remoteVideoTrack = null;
          _remoteVideoMuted = false;
          _safeNotify();
        }
      })
      ..on<TrackMutedEvent>((event) {
        if (event.participant is RemoteParticipant &&
            event.publication.kind == TrackType.VIDEO) {
          _remoteVideoMuted = true;
          _safeNotify();
        }
      })
      ..on<TrackUnmutedEvent>((event) {
        if (event.participant is RemoteParticipant &&
            event.publication.kind == TrackType.VIDEO) {
          _remoteVideoMuted = false;
          _safeNotify();
        }
      })
      ..on<LocalTrackPublishedEvent>((_) {
        _syncLocalVideoTrack();
      })
      ..on<ParticipantDisconnectedEvent>((_) {
        if (_state == CallState.connected) {
          _finish(recordState: null);
        }
      })
      ..on<RoomDisconnectedEvent>((_) {
        if (isBusy && !_finishing) {
          onNotice?.call('通话连接已断开');
          _finish(recordState: null);
        }
      });

    await room.connect(
      cert.url,
      cert.token,
      connectOptions: const ConnectOptions(autoSubscribe: true),
    );
    await room.localParticipant?.setMicrophoneEnabled(_micEnabled);
    if (_callType == CallType.video && _cameraEnabled) {
      try {
        await room.localParticipant?.setCameraEnabled(true);
      } catch (e) {
        // Gracefully degrade to receive-only video when no camera is available
        // (e.g. iOS Simulator or camera occupied by another app).
        debugPrint('CallController._connectRoom setCameraEnabled failed: $e');
        if (!_disposed && _room == room && isBusy) {
          _cameraEnabled = false;
          _safeNotify();
          onNotice?.call('摄像头不可用，已切换为仅接收画面');
        }
      }
    }
    try {
      await AudioManager.instance.setSpeakerOutputPreferred(_speakerEnabled);
    } catch (_) {}
    _syncLocalVideoTrack();
  }

  void _syncLocalVideoTrack() {
    final pubs = _room?.localParticipant?.videoTrackPublications ?? const [];
    LocalVideoTrack? found;
    for (final p in pubs) {
      if (p.track is LocalVideoTrack) {
        found = p.track as LocalVideoTrack;
        break;
      }
    }
    if (found != _localVideoTrack) {
      _localVideoTrack = found;
      _safeNotify();
    }
  }

  Future<void> _sendSignal({
    required int customType,
    required CallInvitation invitation,
    required String recvUserID,
  }) async {
    try {
      final payload = jsonEncode({
        'customType': customType,
        'data': invitation.toJson(),
      });
      final msg = await OpenIM.iMManager.messageManager.createCustomMessage(
        data: payload,
        extension: '',
        description: '',
      );
      await OpenIM.iMManager.messageManager.sendMessage(
        message: msg,
        offlinePushInfo: OfflinePushInfo(),
        userID: recvUserID,
        isOnlineOnly: true,
      );
    } catch (e) {
      debugPrint('CallController._sendSignal($customType) failed: $e');
    }
  }

  Future<void> _insertCallRecord(
    String recordState, {
    required CallInvitation invitation,
    required String recvUserID,
    required int durationSeconds,
  }) async {
    if (recvUserID.isEmpty) return;
    try {
      final payload = jsonEncode({
        'customType': CallSignalingType.callRecord,
        'data': {
          'state': recordState,
          'type': invitation.mediaType,
          'duration': durationSeconds,
        },
      });
      final msg = await OpenIM.iMManager.messageManager.createCustomMessage(
        data: payload,
        extension: '',
        description: invitation.mediaType == 'video' ? '[视频通话]' : '[语音通话]',
      );
      await OpenIM.iMManager.messageManager.sendMessage(
        message: msg,
        offlinePushInfo: OfflinePushInfo(),
        userID: recvUserID,
      );
    } catch (e) {
      debugPrint('CallController._insertCallRecord failed: $e');
    }
  }

  void _startRingTimeout(int seconds) {
    _cancelRingTimer();
    _ringTimer = Timer(Duration(seconds: seconds), () {
      if (_disposed || !isBusy) return;
      if (_state == CallState.calling || _state == CallState.incoming) {
        final inv = _invitation;
        final recv = _peerUserID;
        if (_isOutgoing && inv != null && recv != null && recv.isNotEmpty) {
          unawaited(_sendSignal(
            customType: CallSignalingType.cancel,
            invitation: inv,
            recvUserID: recv,
          ));
          _finish(recordState: 'timeout');
        } else {
          // Callee safety timeout exits silently so caller writes the single 901 record.
          _finish(recordState: null);
        }
      }
    });
  }

  void _cancelRingTimer() {
    _ringTimer?.cancel();
    _ringTimer = null;
  }

  void _startDurationTimer() {
    _durationTimer?.cancel();
    _callStopwatch
      ..reset()
      ..start();
    _durationSeconds = 0;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      final elapsed = _callStopwatch.elapsed.inSeconds;
      if (elapsed != _durationSeconds) {
        _durationSeconds = elapsed;
        _safeNotify();
      }
    });
  }

  Future<void> _finish({required String? recordState}) async {
    if (_finishing) return;
    _finishing = true;
    _cancelRingTimer();
    _durationTimer?.cancel();
    _durationTimer = null;

    final inv = _invitation;
    final recv = _peerUserID;
    final duration = _callStopwatch.isRunning
        ? _callStopwatch.elapsed.inSeconds
        : _durationSeconds;
    _callStopwatch
      ..stop()
      ..reset();

    _localVideoTrack = null;
    _remoteVideoTrack = null;
    _remoteVideoMuted = false;
    _invitation = null;

    // Close CallPage immediately; do not block UI teardown on network record
    // sending or WebRTC room disposal.
    _setState(CallState.ended);
    scheduleMicrotask(() {
      if (!_disposed && _state == CallState.ended) {
        _setState(CallState.idle);
      }
    });

    if (recordState != null && inv != null && recv != null && recv.isNotEmpty) {
      unawaited(_insertCallRecord(
        recordState,
        invitation: inv,
        recvUserID: recv,
        durationSeconds: duration,
      ));
    }
    try {
      await _disposeRoom();
    } finally {
      _finishing = false;
    }
  }

  Future<void> _disposeRoom() async {
    final listener = _roomListener;
    final room = _room;
    _roomListener = null;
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

  void _setState(CallState next) {
    if (_state == next) return;
    _state = next;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stopListening();
    _cancelRingTimer();
    _durationTimer?.cancel();
    _disposeRoom();
    super.dispose();
  }
}
