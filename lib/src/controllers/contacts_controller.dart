import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:lpinyin/lpinyin.dart';

import '../event_bridge.dart';

/// Pure [ChangeNotifier] controller for the WeChat-style contacts list.
///
/// Groups friends by pinyin initial (`A`–`Z`, `#`) and optionally subscribes to
/// [UIKitEventBridge] for live friend/blacklist/application updates.
class ContactsController extends ChangeNotifier {
  ContactsController({UIKitEventBridge? eventBridge}) {
    if (eventBridge != null) {
      _friendAddSub = eventBridge.friendAdded.listen(_upsertFriend);
      _friendDelSub = eventBridge.friendDeleted.listen(_removeFriend);
      _friendChangedSub = eventBridge.friendInfoChanged.listen(_upsertFriend);
      _blackAddSub = eventBridge.blackAdded.listen(
        (info) => _removeById(info.userID),
      );
      _blackDelSub = eventBridge.blackDeleted.listen((_) => load());
      _appAddSub = eventBridge.friendApplicationAdded.listen((info) {
        if (_disposed) return;
        final selfId = OpenIM.iMManager.userID;
        if (selfId.isNotEmpty && info.toUserID != selfId) return;
        friendApplicationCount.value++;
      });
    }
  }

  final List<FriendInfo> _friends = [];
  final Map<String, List<FriendInfo>> _grouped = {};
  final ValueNotifier<int> friendApplicationCount = ValueNotifier<int>(0);

  StreamSubscription<FriendInfo>? _friendAddSub;
  StreamSubscription<FriendInfo>? _friendDelSub;
  StreamSubscription<FriendInfo>? _friendChangedSub;
  StreamSubscription<BlacklistInfo>? _blackAddSub;
  StreamSubscription<BlacklistInfo>? _blackDelSub;
  StreamSubscription<FriendApplicationInfo>? _appAddSub;

  bool _isLoading = false;
  bool _disposed = false;
  Object? _error;

  List<FriendInfo> get friends => List.unmodifiable(_friends);
  List<String> get sectionTags => List.unmodifiable(_grouped.keys);
  Map<String, List<FriendInfo>> get groupedFriends =>
      Map.unmodifiable(_grouped);
  bool get isLoading => _isLoading;
  Object? get error => _error;

  static String displayNameOf(FriendInfo info) {
    final remark = info.remark?.trim() ?? '';
    if (remark.isNotEmpty) return remark;
    final nick = info.nickname?.trim() ?? '';
    if (nick.isNotEmpty) return nick;
    return info.userID ?? info.friendUserID ?? '';
  }

  static String initialTagOf(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '#';
    final short = PinyinHelper.getShortPinyin(trimmed);
    if (short.isEmpty) return '#';
    final first = short[0].toUpperCase();
    return RegExp(r'^[A-Z]$').hasMatch(first) ? first : '#';
  }

  Future<void> load({bool filterBlack = true}) async {
    if (_disposed) return;
    _isLoading = true;
    _error = null;
    _safeNotify();

    try {
      final list = await OpenIM.iMManager.friendshipManager
          .getFriendList(filterBlack: filterBlack);
      if (_disposed) return;
      _friends
        ..clear()
        ..addAll(list);
      _rebuildGroups();
      await refreshFriendApplicationCount();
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

  /// Syncs the badge count of unhandled incoming friend requests from storage.
  Future<void> refreshFriendApplicationCount() async {
    if (_disposed) return;
    try {
      final reqs = await OpenIM.iMManager.friendshipManager
          .getFriendApplicationListAsRecipient();
      if (_disposed) return;
      friendApplicationCount.value =
          reqs.where((r) => (r.handleResult ?? 0) == 0).length;
    } catch (_) {}
  }

  void _upsertFriend(FriendInfo info) {
    if (_disposed) return;
    final id = info.userID ?? info.friendUserID;
    if (id != null && id.isNotEmpty) {
      _friends.removeWhere((f) => (f.userID ?? f.friendUserID) == id);
    }
    _friends.add(info);
    _rebuildGroups();
    _safeNotify();
  }

  void _removeFriend(FriendInfo info) {
    _removeById(info.userID ?? info.friendUserID);
  }

  void _removeById(String? id) {
    if (_disposed || id == null || id.isEmpty) return;
    final before = _friends.length;
    _friends.removeWhere((f) => (f.userID ?? f.friendUserID) == id);
    if (_friends.length != before) {
      _rebuildGroups();
      _safeNotify();
    }
  }

  void _rebuildGroups() {
    final buckets = <String, List<FriendInfo>>{};
    for (final f in _friends) {
      final tag = initialTagOf(displayNameOf(f));
      (buckets[tag] ??= []).add(f);
    }
    for (final list in buckets.values) {
      list.sort(
        (a, b) => displayNameOf(a)
            .toLowerCase()
            .compareTo(displayNameOf(b).toLowerCase()),
      );
    }
    final sortedKeys = buckets.keys.toList()
      ..sort((a, b) {
        if (a == '#') return 1;
        if (b == '#') return -1;
        return a.compareTo(b);
      });
    _grouped
      ..clear()
      ..addEntries(sortedKeys.map((k) => MapEntry(k, buckets[k]!)));
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _friendAddSub?.cancel();
    _friendDelSub?.cancel();
    _friendChangedSub?.cancel();
    _blackAddSub?.cancel();
    _blackDelSub?.cancel();
    _appAddSub?.cancel();
    friendApplicationCount.dispose();
    super.dispose();
  }
}
