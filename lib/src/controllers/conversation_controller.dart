import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../event_bridge.dart';
import '../utils/message_formatter.dart';

/// Pure [ChangeNotifier] controller for the conversation list.
///
/// Zero external state-management dependencies. Listen to [totalUnread] with
/// a [ValueListenableBuilder] when only the unread badge needs to rebuild.
class ConversationController extends ChangeNotifier {
  ConversationController({UIKitEventBridge? eventBridge}) {
    if (eventBridge != null) {
      _convSub = eventBridge.conversationsChanged.listen(upsertConversations);
      _unreadSub = eventBridge.totalUnreadChanged.listen((count) {
        if (!_disposed) totalUnread.value = count;
      });
    }
  }

  final List<ConversationInfo> _conversations = [];
  final ValueNotifier<int> totalUnread = ValueNotifier<int>(0);

  StreamSubscription<List<ConversationInfo>>? _convSub;
  StreamSubscription<int>? _unreadSub;

  bool _isLoading = false;
  bool _disposed = false;
  Object? _error;

  List<ConversationInfo> get conversations => List.unmodifiable(_conversations);
  bool get isLoading => _isLoading;
  Object? get error => _error;

  Future<void> load() async {
    if (_disposed) return;
    _isLoading = true;
    _error = null;
    _safeNotify();

    try {
      final list =
          await OpenIM.iMManager.conversationManager.getAllConversationList();
      if (_disposed) return;
      _conversations
        ..clear()
        ..addAll(list);
      _sortAndRecalc();
    } catch (e) {
      if (_disposed) return;
      _error = e;
    } finally {
      if (!_disposed) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  /// Inserts or updates conversations pushed by the SDK listener.
  void upsertConversations(List<ConversationInfo> updated) {
    if (_disposed || updated.isEmpty) return;
    for (final item in updated) {
      final idx = _conversations
          .indexWhere((c) => c.conversationID == item.conversationID);
      if (idx >= 0) {
        _conversations[idx] = item;
      } else {
        _conversations.add(item);
      }
    }
    _sortAndRecalc();
    _safeNotify();
  }

  Future<void> markRead(String conversationID) async {
    await OpenIM.iMManager.conversationManager
        .markConversationMessageAsRead(conversationID: conversationID);
    final idx =
        _conversations.indexWhere((c) => c.conversationID == conversationID);
    final shouldResetAt = idx >= 0 &&
        _conversations[idx].isGroupChat &&
        (_conversations[idx].groupAtType ?? GroupAtType.atNormal) !=
            GroupAtType.atNormal;
    if (shouldResetAt) {
      try {
        await OpenIM.iMManager.conversationManager.setConversation(
          conversationID,
          ConversationReq(groupAtType: GroupAtType.atNormal),
        );
      } catch (_) {}
    }
    if (_disposed) return;
    final currentIdx =
        _conversations.indexWhere((c) => c.conversationID == conversationID);
    if (currentIdx >= 0) {
      final changed = _conversations[currentIdx].unreadCount != 0 ||
          (_conversations[currentIdx].groupAtType ?? GroupAtType.atNormal) !=
              GroupAtType.atNormal;
      if (changed) {
        _conversations[currentIdx].unreadCount = 0;
        _conversations[currentIdx].groupAtType = GroupAtType.atNormal;
        _recalcUnread();
        _safeNotify();
      }
    }
  }

  Future<void> togglePin(ConversationInfo info) async {
    final nextPinned = !(info.isPinned ?? false);
    await OpenIM.iMManager.conversationManager.setConversation(
      info.conversationID,
      ConversationReq(isPinned: nextPinned),
    );
    if (_disposed) return;
    final idx = _conversations
        .indexWhere((c) => c.conversationID == info.conversationID);
    if (idx >= 0) {
      _conversations[idx].isPinned = nextPinned;
      _sortAndRecalc();
      _safeNotify();
    }
  }

  Future<void> deleteConversation(String conversationID) async {
    await OpenIM.iMManager.conversationManager
        .hideConversation(conversationID: conversationID);
    if (_disposed) return;
    final before = _conversations.length;
    _conversations.removeWhere((c) => c.conversationID == conversationID);
    if (_conversations.length != before) {
      _recalcUnread();
      _safeNotify();
    }
  }

  int _effectiveSortTime(ConversationInfo c) {
    final msgTime = c.latestMsgSendTime ?? 0;
    final hasDraft =
        MessageFormatter.parseDraftText(c.draftText).trim().isNotEmpty;
    if (!hasDraft) return msgTime;
    final draftTime = c.draftTextTime ?? 0;
    return draftTime > msgTime ? draftTime : msgTime;
  }

  void _sortAndRecalc() {
    _conversations.sort((a, b) {
      final pinA = (a.isPinned ?? false) ? 1 : 0;
      final pinB = (b.isPinned ?? false) ? 1 : 0;
      if (pinA != pinB) return pinB.compareTo(pinA);
      return _effectiveSortTime(b).compareTo(_effectiveSortTime(a));
    });
    _recalcUnread();
  }

  void _recalcUnread() {
    var sum = 0;
    for (final c in _conversations) {
      if ((c.recvMsgOpt ?? 0) != 0) continue;
      sum += c.unreadCount;
    }
    totalUnread.value = sum;
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _convSub?.cancel();
    _unreadSub?.cancel();
    totalUnread.dispose();
    super.dispose();
  }
}
