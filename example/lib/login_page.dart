import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

import 'im_bootstrap.dart';
import 'session_store.dart';

typedef HomePageBuilder = Widget Function(String chatApiAddr, String chatToken);

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.homeBuilder,
    this.onSessionInvalidated,
    this.initialNotice,
  });

  final HomePageBuilder homeBuilder;
  final VoidCallback? onSessionInvalidated;
  final String? initialNotice;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  // 服务器地址（点击右上角齿轮图标可修改）
  final _chatApiCtrl = TextEditingController(text: 'http://192.168.1.242:10008');
  final _apiCtrl = TextEditingController(text: 'http://192.168.1.242:10002');
  final _wsCtrl = TextEditingController(text: 'ws://192.168.1.242:10001');
  final _dataDirCtrl = TextEditingController();

  // 账号输入
  String _areaCode = '+86';
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _userIdCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _loading = false;
  String? _error;

  static const _areaCodes = ['+86', '+852', '+853', '+886', '+855', '+1', '+44', '+81'];

  bool get _isPhoneTab => _tabCtrl.index == 0;
  bool get _isEmailTab => _tabCtrl.index == 1;

  bool get _canSubmit {
    if (_loading) return false;
    if (_isPhoneTab) {
      return _phoneCtrl.text.trim().isNotEmpty &&
          _passwordCtrl.text.isNotEmpty;
    }
    if (_isEmailTab) {
      return _emailCtrl.text.trim().isNotEmpty &&
          _passwordCtrl.text.isNotEmpty;
    }
    return _userIdCtrl.text.trim().isNotEmpty &&
        _tokenCtrl.text.trim().isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _error = widget.initialNotice;
    _tabCtrl = TabController(length: 3, vsync: this);
    _tabCtrl.addListener(() {
      if (!_tabCtrl.indexIsChanging) {
        setState(() => _error = null);
      }
    });
    for (final c in [
      _chatApiCtrl,
      _phoneCtrl,
      _emailCtrl,
      _passwordCtrl,
      _userIdCtrl,
      _tokenCtrl,
    ]) {
      c.addListener(() => setState(() {}));
    }
    _initDefaultDataDir();
  }

  Future<void> _initDefaultDataDir() async {
    try {
      final saved = await SessionStore.loadServerConfig();
      if (mounted) {
        if (saved.chatApiAddr.isNotEmpty) _chatApiCtrl.text = saved.chatApiAddr;
        if (saved.apiAddr.isNotEmpty) _apiCtrl.text = saved.apiAddr;
        if (saved.wsAddr.isNotEmpty) _wsCtrl.text = saved.wsAddr;
        if (saved.dataDir.isNotEmpty && _dataDirCtrl.text.trim().isEmpty) {
          _dataDirCtrl.text = saved.dataDir;
        }
      }
      if (_dataDirCtrl.text.trim().isEmpty) {
        final dir = await SessionStore.defaultDataDir();
        if (mounted && _dataDirCtrl.text.trim().isEmpty) {
          _dataDirCtrl.text = dir;
        }
      }
    } catch (e) {
      debugPrint('[LoginPage] resolve server/dataDir failed: $e');
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _chatApiCtrl.dispose();
    _apiCtrl.dispose();
    _wsCtrl.dispose();
    _dataDirCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _userIdCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<({String userID, String imToken, String chatToken})> _chatLogin({
    required String chatApiAddr,
    String areaCode = '',
    String phoneNumber = '',
    String email = '',
    required String password,
    required int platformID,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$chatApiAddr/account/login');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 10));
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      final passwordMd5 = md5.convert(utf8.encode(password)).toString();
      final payload = <String, dynamic>{
        'password': passwordMd5,
        'platform': platformID,
      };
      if (email.isNotEmpty) {
        payload['email'] = email;
      } else {
        payload['areaCode'] = areaCode;
        payload['phoneNumber'] = phoneNumber;
      }
      req.write(jsonEncode(payload));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final body = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      if (decoded['errCode'] != 0) {
        throw StateError(
          '${decoded['errCode']} ${decoded['errMsg']} ${decoded['errDlt'] ?? ''}'
              .trim(),
        );
      }
      final data = Map<String, dynamic>.from(decoded['data'] as Map);
      return (
        userID: (data['userID'] ?? '').toString(),
        imToken: (data['imToken'] ?? '').toString(),
        chatToken: (data['chatToken'] ?? '').toString(),
      );
    } finally {
      client.close();
    }
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    final chatApiAddr = _chatApiCtrl.text.trim();
    final apiAddr = _apiCtrl.text.trim();
    final wsAddr = _wsCtrl.text.trim();
    final rawDataDir = _dataDirCtrl.text.trim();
    final platformID = resolveIMPlatformID();

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final dataDir = rawDataDir.isNotEmpty
          ? rawDataDir
          : await SessionStore.defaultDataDir();
      if (mounted && _dataDirCtrl.text.trim().isEmpty) {
        _dataDirCtrl.text = dataDir;
      }
      String userID;
      String imToken;
      String chatToken = '';

      if (_isPhoneTab || _isEmailTab) {
        final password = _passwordCtrl.text;
        final phone = _phoneCtrl.text.trim();
        final email = _emailCtrl.text.trim();
        if (chatApiAddr.isEmpty ||
            password.isEmpty ||
            (_isPhoneTab && phone.isEmpty) ||
            (_isEmailTab && email.isEmpty)) {
          setState(() {
            _error = _isEmailTab ? '请填写邮箱和密码' : '请填写手机号和密码';
            _loading = false;
          });
          return;
        }
        final cert = await _chatLogin(
          chatApiAddr: chatApiAddr,
          areaCode: _isPhoneTab ? _areaCode : '',
          phoneNumber: _isPhoneTab ? phone : '',
          email: _isEmailTab ? email : '',
          password: password,
          platformID: platformID,
        );
        userID = cert.userID;
        imToken = cert.imToken;
        chatToken = cert.chatToken;
      } else {
        userID = _userIdCtrl.text.trim();
        imToken = _tokenCtrl.text.trim();
        if (userID.isEmpty || imToken.isEmpty) {
          setState(() {
            _error = '请填写 User ID 和 Token';
            _loading = false;
          });
          return;
        }
      }

      await initAndLoginIM(
        userID: userID,
        imToken: imToken,
        apiAddr: apiAddr,
        wsAddr: wsAddr,
        dataDir: dataDir,
        platformID: platformID,
        onSessionInvalidated: widget.onSessionInvalidated,
      );

      await SessionStore.save(
        SessionData(
          userID: userID,
          imToken: imToken,
          chatToken: chatToken,
          chatApiAddr: chatApiAddr,
          apiAddr: apiAddr,
          wsAddr: wsAddr,
          dataDir: dataDir,
          platformID: platformID,
        ),
      );

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => widget.homeBuilder(chatApiAddr, chatToken),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showAreaCodePicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: _areaCodes
              .map(
                (code) => ListTile(
                  title: Text(code),
                  trailing: code == _areaCode
                      ? Icon(
                          Icons.check,
                          color: ChatThemeData.of(context).primaryColor,
                        )
                      : null,
                  onTap: () {
                    setState(() => _areaCode = code);
                    Navigator.pop(ctx);
                  },
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  void _showServerSettings() {
    final theme = ChatThemeData.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '服务器设置',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: theme.primaryTextColor,
              ),
            ),
            const SizedBox(height: 16),
            _sheetField('Chat API', _chatApiCtrl),
            _sheetField('IM API Addr', _apiCtrl),
            _sheetField('IM WS Addr', _wsCtrl),
            _sheetField('Data Dir', _dataDirCtrl),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primaryColor,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('完成'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sheetField(String label, TextEditingController ctrl) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: ctrl,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: theme.pageBackground,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          extendBodyBehindAppBar: true,
          backgroundColor: theme.pageBackground,
          body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                theme.primaryColor.withValues(alpha: isDark ? 0.22 : 0.12),
                theme.pageBackground,
                theme.pageBackground,
              ],
              stops: const [0.0, 0.32, 1.0],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                // 右上角服务器设置入口
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: '服务器设置',
                    icon: Icon(
                      Icons.settings_outlined,
                      color: theme.secondaryTextColor,
                    ),
                    onPressed: _showServerSettings,
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      children: [
                        const SizedBox(height: 28),
                        // 品牌 Logo 与欢迎语（参考 openim-flutter-demo）
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color:
                                    theme.primaryColor.withValues(alpha: 0.28),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Image.asset(
                              'assets/images/payim_logo.png',
                              width: 72,
                              height: 72,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '欢迎使用 PaiChat',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: theme.primaryColor,
                          ),
                        ),
                        const SizedBox(height: 40),
                        // Tab 切换：手机号 / IM Token
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TabBar(
                            controller: _tabCtrl,
                            isScrollable: true,
                            tabAlignment: TabAlignment.start,
                            indicatorColor: theme.primaryColor,
                            indicatorWeight: 2.5,
                            labelColor: theme.primaryColor,
                            unselectedLabelColor: theme.secondaryTextColor,
                            dividerColor: theme.dividerColor,
                            labelPadding: const EdgeInsets.only(right: 24),
                            overlayColor:
                                WidgetStateProperty.all(Colors.transparent),
                            tabs: const [
                              Tab(text: '手机号登录'),
                              Tab(text: '邮箱登录'),
                              Tab(text: 'IM Token'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (_isPhoneTab) ...[
                          _buildPhoneInput(theme),
                          const SizedBox(height: 16),
                          _buildPasswordInput(theme),
                        ] else if (_isEmailTab) ...[
                          _buildSimpleInput(
                            theme: theme,
                            controller: _emailCtrl,
                            hintText: '请输入邮箱',
                            prefixIcon: Icons.email_outlined,
                            keyboardType: TextInputType.emailAddress,
                          ),
                          const SizedBox(height: 16),
                          _buildPasswordInput(theme),
                        ] else ...[
                          _buildSimpleInput(
                            theme: theme,
                            controller: _userIdCtrl,
                            hintText: '请输入 User ID',
                            prefixIcon: Icons.person_outline,
                          ),
                          const SizedBox(height: 16),
                          _buildSimpleInput(
                            theme: theme,
                            controller: _tokenCtrl,
                            hintText: '请输入 IM Token',
                            prefixIcon: Icons.key_outlined,
                            maxLines: 3,
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _error!,
                              style: TextStyle(
                                fontSize: 13,
                                color: theme.dangerColor,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 36),
                        // 登录主按钮
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            onPressed: _canSubmit ? _login : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.primaryColor,
                              disabledBackgroundColor:
                                  theme.primaryColor.withValues(alpha: 0.4),
                              foregroundColor: Colors.white,
                              disabledForegroundColor:
                                  Colors.white.withValues(alpha: 0.85),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: _loading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    '登录',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          '当前服务器：${_chatApiCtrl.text.trim()}',
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.secondaryTextColor,
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildPhoneInput(ChatThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: theme.surfaceColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: _showAreaCodePicker,
            borderRadius:
                const BorderRadius.horizontal(left: Radius.circular(10)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _areaCode,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: theme.primaryTextColor,
                    ),
                  ),
                  Icon(
                    Icons.arrow_drop_down,
                    size: 18,
                    color: theme.secondaryTextColor,
                  ),
                ],
              ),
            ),
          ),
          Container(width: 1, height: 22, color: theme.dividerColor),
          Expanded(
            child: TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              style: TextStyle(fontSize: 15, color: theme.primaryTextColor),
              decoration: InputDecoration(
                hintText: '请输入手机号',
                hintStyle: TextStyle(color: theme.secondaryTextColor),
                border: InputBorder.none,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                suffixIcon: _phoneCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          Icons.cancel,
                          size: 18,
                          color: theme.secondaryTextColor,
                        ),
                        onPressed: _phoneCtrl.clear,
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPasswordInput(ChatThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: theme.surfaceColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: TextField(
        controller: _passwordCtrl,
        obscureText: _obscurePassword,
        style: TextStyle(fontSize: 15, color: theme.primaryTextColor),
        onSubmitted: (_) {
          if (_canSubmit) _login();
        },
        decoration: InputDecoration(
          hintText: '请输入密码',
          hintStyle: TextStyle(color: theme.secondaryTextColor),
          border: InputBorder.none,
          prefixIcon: Icon(
            Icons.lock_outline,
            size: 20,
            color: theme.secondaryTextColor,
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          suffixIcon: IconButton(
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 20,
              color: theme.secondaryTextColor,
            ),
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
          ),
        ),
      ),
    );
  }

  Widget _buildSimpleInput({
    required ChatThemeData theme,
    required TextEditingController controller,
    required String hintText,
    required IconData prefixIcon,
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: theme.surfaceColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        maxLines: maxLines,
        style: TextStyle(fontSize: 15, color: theme.primaryTextColor),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: TextStyle(color: theme.secondaryTextColor),
          border: InputBorder.none,
          prefixIcon: Icon(prefixIcon, size: 20, color: theme.secondaryTextColor),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        ),
      ),
    );
  }
}
