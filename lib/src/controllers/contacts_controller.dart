import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

/// Pure [ChangeNotifier] controller for the friend / contacts list.
class ContactsController extends ChangeNotifier {
  ContactsController();

  final List<FriendInfo> _friends = [];
  bool _isLoading = false;
  bool _disposed = false;
  Object? _error;

  List<FriendInfo> get friends => List.unmodifiable(_friends);
  bool get isLoading => _isLoading;
  Object? get error => _error;

  static String displayNameOf(FriendInfo info) {
    final remark = info.remark?.trim() ?? '';
    if (remark.isNotEmpty) return remark;
    final nick = info.nickname?.trim() ?? '';
    if (nick.isNotEmpty) return nick;
    return info.userID ?? info.friendUserID ?? '';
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
        ..addAll(list)
        ..sort((a, b) => displayNameOf(a)
            .toLowerCase()
            .compareTo(displayNameOf(b).toLowerCase()));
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

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
