import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

import '../models/call_models.dart';
import '../models/voice_room_models.dart';

/// Pure [ChangeNotifier] controller for a multi-party audio-only voice room
/// with Host / Speaker / Audience seats and hand-raise requests synced over
/// LiveKit DataChannel.
class VoiceRoomController extends ChangeNotifier {
  VoiceRoomController({
    required this.roomInfo,
    required this.fetchCertificate,
    this.onNotice,
    this.onError,
  });

  final VoiceRoomInfo roomInfo;
  final Future<CallCertificate> Function(String roomID, String userID)
      fetchCertificate;
  final void Function(String message)? onNotice;
  final void Function(Object error)? onError;

  static const Duration _actionCooldown = Duration(milliseconds: 300);
  final AsyncActionGuard _micGuard =
      AsyncActionGuard(cooldown: _actionCooldown);
  final AsyncActionGuard _speakerGuard =
      AsyncActionGuard(cooldown: _actionCooldown);
  final AsyncActionGuard _seatGuard =
      AsyncActionGuard(cooldown: _actionCooldown);

  Room? _room;
  EventsListener<RoomEvent>? _listener;
  Timer? _durationTimer;
  final Stopwatch _stopwatch = Stopwatch();

  bool _connecting = false;
  bool _connected = false;
  bool _disconnected = false;
  bool _leaving = false;
  bool _disposed = false;
  bool _canEndRoom = false;
  bool _micEnabled = false;
  bool _speakerEnabled = true;
  bool _handRaised = false;
  int _durationSeconds = 0;

  static const int _maxChatMessages = 200;
  final Set<String> _speakerIds = {};
  final Set<String> _handRaisedIds = {};
  final Map<String, ({String name, String? faceUrl})> _profiles = {};
  final Set<String> _fetchingProfiles = {};
  Set<String> _activeSpeakerIds = const {};
  List<VoiceRoomParticipant> _participants = const [];
  final List<VoiceRoomChatMessage> _chatMessages = [];

  bool get isConnecting => _connecting;
  bool get isConnected => _connected;
  bool get isDisconnected => _disconnected;
  bool get isHost => roomInfo.creatorUserID == _selfUserID;
  bool get canEnd => isHost || _canEndRoom;

  void setCanEndRoom(bool value) {
    if (_canEndRoom == value) return;
    _canEndRoom = value;
    _safeNotify();
  }
  bool get isSpeaker => isHost || _speakerIds.contains(_selfUserID);
  bool get micEnabled => _micEnabled;
  bool get speakerEnabled => _speakerEnabled;
  bool get handRaised => _handRaised;
  int get durationSeconds => _durationSeconds;
  List<VoiceRoomParticipant> get participants => _participants;
  List<VoiceRoomChatMessage> get chatMessages =>
      List.unmodifiable(_chatMessages);

  List<VoiceRoomParticipant> get onStageParticipants =>
      _participants.where((p) => p.onStage).toList();

  List<VoiceRoomParticipant> get audienceParticipants =>
      _participants.where((p) => !p.onStage).toList();

  List<VoiceRoomParticipant> get raisedHandParticipants =>
      _participants.where((p) => !p.onStage && p.handRaised).toList();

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
    _disconnected = false;
    _safeNotify();

    try {
      final cert = await fetchCertificate(roomInfo.roomID, _selfUserID);
      if (_disposed) return;

      final room = Room(
        roomOptions: const RoomOptions(
          adaptiveStream: true,
          dynacast: true,
        ),
      );
      final listener = room.createListener();
      _room = room;
      _listener = listener;

      listener
        ..on<ParticipantConnectedEvent>((event) {
          _syncParticipants();
          if (isHost) {
            unawaited(_broadcastState(targetIds: [event.participant.identity]));
          }
        })
        ..on<ParticipantDisconnectedEvent>((event) {
          final id = event.participant.identity;
          _speakerIds.remove(id);
          _handRaisedIds.remove(id);
          _syncParticipants();
        })
        ..on<TrackMutedEvent>((_) => _syncParticipants())
        ..on<TrackUnmutedEvent>((_) => _syncParticipants())
        ..on<TrackSubscribedEvent>((_) => _syncParticipants())
        ..on<TrackUnsubscribedEvent>((_) => _syncParticipants())
        ..on<ActiveSpeakersChangedEvent>((event) {
          _activeSpeakerIds = event.speakers.map((p) => p.identity).toSet();
          _syncParticipants();
        })
        ..on<DataReceivedEvent>(_handleDataReceived)
        ..on<RoomDisconnectedEvent>((_) {
          final wasConnected = _connected;
          _connected = false;
          _durationTimer?.cancel();
          _stopwatch.stop();
          if (wasConnected && !_leaving && !_disposed) {
            _disconnected = true;
            onNotice?.call('语音房连接已断开');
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

      if (isHost) {
        _speakerIds.add(_selfUserID);
        _micEnabled = true;
        try {
          await room.localParticipant?.setMicrophoneEnabled(true);
        } catch (e) {
          debugPrint('VoiceRoomController host mic failed: $e');
          _micEnabled = false;
          onNotice?.call('麦克风不可用，已静音进房');
        }
      } else {
        _micEnabled = false;
        _handRaised = false;
        try {
          await room.localParticipant?.setMicrophoneEnabled(false);
        } catch (_) {}
      }

      try {
        await AudioManager.instance.setSpeakerOutputPreferred(_speakerEnabled);
      } catch (_) {}

      _connected = true;
      _durationSeconds = 0;
      _startTimer();
      _syncParticipants();

      if (isHost) {
        unawaited(_broadcastState());
      } else {
        unawaited(_publishJson({'type': 'request_sync'}));
      }
    } catch (e) {
      debugPrint('VoiceRoomController.join failed: $e');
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
    _stopwatch
      ..stop()
      ..reset();
    _connected = false;
    _safeNotify();
    await _disposeRoom();
  }

  Future<void> toggleMic() => _micGuard.run(() async {
        final room = _room;
        if (_disposed || room == null || !_connected) return;
        if (!isSpeaker) {
          onNotice?.call('请先举手申请上麦');
          return;
        }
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
          debugPrint('VoiceRoomController.toggleMic failed: $e');
          if (_disposed || _room != room || !_connected) return;
          _micEnabled = prev;
          _safeNotify();
          if (next) {
            onNotice?.call('麦克风不可用，请检查权限');
          }
        }
      });

  Future<void> toggleSpeaker() => _speakerGuard.run(() async {
        if (_disposed || !_connected) return;
        final prev = _speakerEnabled;
        final next = !prev;
        _speakerEnabled = next;
        _safeNotify();
        try {
          await AudioManager.instance.setSpeakerOutputPreferred(next);
        } catch (e) {
          debugPrint('VoiceRoomController.toggleSpeaker failed: $e');
          if (_disposed || !_connected) return;
          _speakerEnabled = prev;
          _safeNotify();
        }
      });

  /// Audience raises or lowers their hand to request speaking on stage.
  Future<void> toggleRaiseHand() => _seatGuard.run(() async {
        if (_disposed || !_connected || isSpeaker) return;
        final next = !_handRaised;
        _handRaised = next;
        if (next) {
          _handRaisedIds.add(_selfUserID);
        } else {
          _handRaisedIds.remove(_selfUserID);
        }
        _syncParticipants();
        await _publishJson({
          'type': next ? 'raise_hand' : 'cancel_hand',
          'userID': _selfUserID,
        });
        onNotice?.call(next ? '已举手，等待房主同意' : '已取消举手');
      });

  /// Speaker voluntarily steps down to the audience.
  Future<void> stepDown() => _seatGuard.run(() async {
        if (_disposed || !_connected || isHost || !isSpeaker) return;
        _speakerIds.remove(_selfUserID);
        _micEnabled = false;
        try {
          await _room?.localParticipant?.setMicrophoneEnabled(false);
        } catch (_) {}
        _syncParticipants();
        await _publishJson({
          'type': 'step_down',
          'userID': _selfUserID,
        });
        onNotice?.call('已下麦');
      });

  /// Sends an in-room text chat message to all participants over DataChannel.
  Future<void> sendChatMessage(String text) async {
    final trimmed = text.trim();
    if (_disposed || !_connected || trimmed.isEmpty) return;
    final local = _room?.localParticipant;
    final selfName = OpenIM.iMManager.userInfo.nickname?.trim();
    final name = (selfName != null && selfName.isNotEmpty)
        ? selfName
        : (local != null && local.name.isNotEmpty ? local.name : _selfUserID);
    final ts = DateTime.now().millisecondsSinceEpoch;

    _appendChatMessage(
      VoiceRoomChatMessage(
        senderID: _selfUserID,
        senderName: name,
        text: trimmed,
        timestamp: ts,
        isHost: isHost,
        isSelf: true,
      ),
    );
    await _publishJson({
      'type': 'chat',
      'userID': _selfUserID,
      'name': name,
      'text': trimmed,
      'ts': ts,
    });
  }

  void _appendChatMessage(VoiceRoomChatMessage msg) {
    _chatMessages.add(msg);
    if (_chatMessages.length > _maxChatMessages) {
      _chatMessages.removeRange(0, _chatMessages.length - _maxChatMessages);
    }
    _safeNotify();
  }

  /// Host promotes [userID] onto the stage.
  Future<void> promoteToSpeaker(String userID) => _seatGuard.run(() async {
        if (_disposed || !_connected || !isHost || userID.isEmpty) return;
        _speakerIds.add(userID);
        _handRaisedIds.remove(userID);
        _syncParticipants();
        await _broadcastState();
      });

  /// Host dismisses [userID]'s raised hand request.
  Future<void> rejectRaiseHand(String userID) => _seatGuard.run(() async {
        if (_disposed || !_connected || !isHost || userID.isEmpty) return;
        _handRaisedIds.remove(userID);
        _syncParticipants();
        await _publishJson({'type': 'reject_hand', 'userID': userID});
        await _broadcastState();
      });

  /// Host moves [userID] back down to the audience.
  Future<void> demoteToAudience(String userID) => _seatGuard.run(() async {
        if (_disposed ||
            !_connected ||
            !isHost ||
            userID.isEmpty ||
            userID == roomInfo.creatorUserID) {
          return;
        }
        _speakerIds.remove(userID);
        _handRaisedIds.remove(userID);
        _syncParticipants();
        await _broadcastState();
      });

  void _handleDataReceived(DataReceivedEvent event) {
    if (_disposed) return;
    try {
      final raw = utf8.decode(event.data);
      final map = jsonDecode(raw);
      if (map is! Map) return;
      final type = map['type']?.toString();
      final userID = (map['userID'] ?? event.participant?.identity ?? '')
          .toString();

      switch (type) {
        case 'request_sync':
          if (isHost) {
            final target = event.participant?.identity;
            unawaited(
              _broadcastState(targetIds: target != null ? [target] : null),
            );
          }
          break;
        case 'raise_hand':
          if (isHost && userID.isNotEmpty && !_speakerIds.contains(userID)) {
            _handRaisedIds.add(userID);
            _syncParticipants();
            unawaited(_broadcastState());
          }
          break;
        case 'cancel_hand':
          if (isHost && userID.isNotEmpty) {
            _handRaisedIds.remove(userID);
            _syncParticipants();
            unawaited(_broadcastState());
          }
          break;
        case 'step_down':
          if (isHost &&
              userID.isNotEmpty &&
              userID != roomInfo.creatorUserID) {
            _speakerIds.remove(userID);
            _syncParticipants();
            unawaited(_broadcastState());
          }
          break;
        case 'reject_hand':
          if (userID == _selfUserID && _handRaised) {
            _handRaised = false;
            _handRaisedIds.remove(_selfUserID);
            _syncParticipants();
            onNotice?.call('房主暂未同意上麦');
          }
          break;
        case 'chat':
          final text = (map['text'] ?? '').toString().trim();
          if (text.isEmpty || userID.isEmpty) return;
          final rawName = (map['name'] ?? '').toString().trim();
          final fallbackName = event.participant?.name.isNotEmpty == true
              ? event.participant!.name
              : userID;
          final ts = (map['ts'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch;
          _appendChatMessage(
            VoiceRoomChatMessage(
              senderID: userID,
              senderName: rawName.isNotEmpty ? rawName : fallbackName,
              text: text,
              timestamp: ts,
              isHost: userID == roomInfo.creatorUserID,
              isSelf: userID == _selfUserID,
            ),
          );
          break;
        case 'sync_state':
          if (isHost) return;
          final wasSpeaker = isSpeaker;
          final nextSpeakers = (map['speakers'] is List)
              ? (map['speakers'] as List).map((e) => e.toString()).toSet()
              : <String>{};
          final nextHands = (map['hands'] is List)
              ? (map['hands'] as List).map((e) => e.toString()).toSet()
              : <String>{};
          nextSpeakers.add(roomInfo.creatorUserID);

          _speakerIds
            ..clear()
            ..addAll(nextSpeakers);
          _handRaisedIds
            ..clear()
            ..addAll(nextHands);
          _handRaised = _handRaisedIds.contains(_selfUserID);

          final nowSpeaker = isSpeaker;
          if (!wasSpeaker && nowSpeaker) {
            _handRaised = false;
            _handRaisedIds.remove(_selfUserID);
            onNotice?.call('你已上麦，可以开启麦克风发言');
          } else if (wasSpeaker && !nowSpeaker) {
            _micEnabled = false;
            unawaited(
              _room?.localParticipant
                      ?.setMicrophoneEnabled(false)
                      .catchError((_) => null) ??
                  Future.value(),
            );
            onNotice?.call('你已被房主抱下麦');
          }
          _syncParticipants();
          break;
      }
    } catch (e) {
      debugPrint('VoiceRoomController._handleDataReceived failed: $e');
    }
  }

  Future<void> _broadcastState({List<String>? targetIds}) async {
    _speakerIds.add(roomInfo.creatorUserID);
    await _publishJson(
      {
        'type': 'sync_state',
        'speakers': _speakerIds.toList(),
        'hands': _handRaisedIds.toList(),
      },
      targetIds: targetIds,
    );
  }

  Future<void> _publishJson(
    Map<String, dynamic> payload, {
    List<String>? targetIds,
  }) async {
    final local = _room?.localParticipant;
    if (local == null) return;
    try {
      await local.publishData(
        utf8.encode(jsonEncode(payload)),
        reliable: true,
        destinationIdentities: targetIds,
      );
    } catch (e) {
      debugPrint('VoiceRoomController._publishJson failed: $e');
    }
  }

  void _syncParticipants() {
    final room = _room;
    if (room == null || _disposed) return;

    VoiceRoomRole roleOf(String id) {
      if (id == roomInfo.creatorUserID) return VoiceRoomRole.host;
      if (_speakerIds.contains(id)) return VoiceRoomRole.speaker;
      return VoiceRoomRole.audience;
    }

    final list = <VoiceRoomParticipant>[];
    final ids = <String>[];
    final local = room.localParticipant;
    if (local != null) {
      ids.add(local.identity);
      final profile = _profiles[local.identity];
      final displayName = (profile != null && profile.name.isNotEmpty)
          ? profile.name
          : (local.name.isNotEmpty ? local.name : local.identity);
      list.add(
        VoiceRoomParticipant(
          identity: local.identity,
          name: displayName,
          faceUrl: profile?.faceUrl,
          isLocal: true,
          role: roleOf(local.identity),
          micEnabled: _micEnabled,
          isSpeaking: _activeSpeakerIds.contains(local.identity),
          handRaised: _handRaised,
        ),
      );
    }

    for (final remote in room.remoteParticipants.values) {
      ids.add(remote.identity);
      final profile = _profiles[remote.identity];
      final displayName = (profile != null && profile.name.isNotEmpty)
          ? profile.name
          : (remote.name.isNotEmpty ? remote.name : remote.identity);
      list.add(
        VoiceRoomParticipant(
          identity: remote.identity,
          name: displayName,
          faceUrl: profile?.faceUrl,
          isLocal: false,
          role: roleOf(remote.identity),
          micEnabled: remote.isMicrophoneEnabled(),
          isSpeaking: _activeSpeakerIds.contains(remote.identity),
          handRaised: _handRaisedIds.contains(remote.identity),
        ),
      );
    }

    _participants = list;
    _safeNotify();
    _ensureProfiles(ids);
  }

  void _ensureProfiles(Iterable<String> userIds) {
    final selfId = _selfUserID;
    var updatedSync = false;
    final missing = <String>[];

    for (final id in userIds) {
      if (id.isEmpty) continue;
      if (id == selfId && !_profiles.containsKey(id)) {
        final info = OpenIM.iMManager.userInfo;
        final nick = info.nickname?.trim() ?? '';
        final face = info.faceURL?.trim();
        if (nick.isNotEmpty || (face != null && face.isNotEmpty)) {
          _profiles[id] = (
            name: nick,
            faceUrl: (face != null && face.isNotEmpty) ? face : null,
          );
          updatedSync = true;
          continue;
        }
      }
      if (!_profiles.containsKey(id) && _fetchingProfiles.add(id)) {
        missing.add(id);
      }
    }

    if (updatedSync) {
      // Re-run once synchronously to reflect local user info immediately.
      _applyCachedProfiles();
    }

    if (missing.isEmpty) return;

    unawaited(() async {
      try {
        final users = await OpenIM.iMManager.userManager.getUsersInfo(
          userIDList: missing,
        );
        if (_disposed) return;
        var changed = false;
        for (final u in users) {
          final id = u.userID?.trim() ?? '';
          if (id.isEmpty) continue;
          final nick = u.nickname?.trim() ?? '';
          final face = u.faceURL?.trim();
          _profiles[id] = (
            name: nick,
            faceUrl: (face != null && face.isNotEmpty) ? face : null,
          );
          changed = true;
        }
        if (changed) {
          _applyCachedProfiles();
        }
      } catch (e) {
        debugPrint('VoiceRoomController._ensureProfiles failed: $e');
        for (final id in missing) {
          _fetchingProfiles.remove(id);
        }
      }
    }());
  }

  void _applyCachedProfiles() {
    if (_disposed || _participants.isEmpty) return;
    _participants = _participants.map((p) {
      final profile = _profiles[p.identity];
      if (profile == null) return p;
      final nextName = profile.name.isNotEmpty ? profile.name : p.name;
      return VoiceRoomParticipant(
        identity: p.identity,
        name: nextName,
        faceUrl: profile.faceUrl ?? p.faceUrl,
        isLocal: p.isLocal,
        role: p.role,
        micEnabled: p.micEnabled,
        isSpeaking: p.isSpeaking,
        handRaised: p.handRaised,
      );
    }).toList();
    _safeNotify();
  }

  void _startTimer() {
    _durationTimer?.cancel();
    _stopwatch
      ..reset()
      ..start();
    _durationSeconds = 0;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      final elapsed = _stopwatch.elapsed.inSeconds;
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
    _stopwatch
      ..stop()
      ..reset();
    _disposeRoom();
    super.dispose();
  }
}
