import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

/// Unified WeChat-style list page for both capped multi-party video meetings
/// (`kind == 'course'`) and unlimited one-way public live streams
/// (`kind == 'live_course'`).
///
/// Only allowlisted/admin accounts (`canCreateCourse`) see the "发起" button.
/// Tapping "发起" opens a WeChat action sheet to choose 视频会议 or 公开直播.
class CourseListPage extends StatefulWidget {
  const CourseListPage({
    super.key,
    required this.fetchCourses,
    required this.fetchCanCreateCourse,
    this.onCreateCourse,
    this.onCreateLiveCourse,
    required this.onJoinCourse,
    this.title = '音视频',
    this.defaultCreatorName,
    this.defaultMaxParticipants = 30,
    this.maxParticipantsLimit = 50,
    this.isActive = true,
    this.pollInterval = const Duration(seconds: 6),
  });

  final Future<List<Map<String, dynamic>>> Function() fetchCourses;
  final Future<bool> Function() fetchCanCreateCourse;
  final Future<void> Function(String title, int maxParticipants)? onCreateCourse;
  final Future<void> Function(String title, String playUrl)? onCreateLiveCourse;
  final void Function(Map<String, dynamic> course) onJoinCourse;
  final String title;
  final String? defaultCreatorName;
  final int defaultMaxParticipants;
  final int maxParticipantsLimit;
  final bool isActive;
  final Duration pollInterval;

  @override
  State<CourseListPage> createState() => _CourseListPageState();
}

class _CourseListPageState extends State<CourseListPage>
    with WidgetsBindingObserver {
  List<Map<String, dynamic>> _courses = const [];
  bool _loading = true;
  bool _canCreate = false;
  bool _fetching = false;
  Timer? _pollTimer;
  bool _appResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _syncPolling();
  }

  @override
  void didUpdateWidget(covariant CourseListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive && _appResumed) {
        _load(silent: true);
      }
      _syncPolling();
    } else if (oldWidget.pollInterval != widget.pollInterval) {
      _syncPolling();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    if (_appResumed && widget.isActive) {
      _load(silent: true);
    }
    _syncPolling();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _syncPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!widget.isActive || !_appResumed || widget.pollInterval <= Duration.zero) {
      return;
    }
    _pollTimer = Timer.periodic(widget.pollInterval, (_) {
      _load(silent: true);
    });
  }

  Future<void> _load({bool silent = false}) async {
    if (_fetching) return;
    _fetching = true;
    try {
      final results = await Future.wait<dynamic>([
        widget.fetchCourses(),
        widget.fetchCanCreateCourse(),
      ]);
      if (!mounted) return;
      final raw = results[0] as List<Map<String, dynamic>>;
      final visible = raw.where((c) {
        final kind = (c['kind'] ?? '').toString();
        if (kind == 'course' && c.containsKey('participantCount')) {
          final count = (c['participantCount'] as num?)?.toInt() ?? 0;
          return count > 0;
        }
        return true;
      }).toList();
      setState(() {
        _courses = visible;
        _canCreate = results[1] as bool;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      if (!silent) {
        setState(() => _loading = false);
      }
    } finally {
      _fetching = false;
    }
  }

  Future<void> _onTapCreate() async {
    final chosen = await showWeChatActionSheet<String>(
      context: context,
      title: '选择发起类型',
      items: const [
        WeChatActionSheetItem(
          label: '视频会议（互动连麦 · 限人数）',
          value: 'course',
        ),
        WeChatActionSheetItem(
          label: '公开直播（单向观看 · 不限人数）',
          value: 'live_course',
        ),
      ],
    );
    if (chosen == null || !mounted) return;
    await _showCreateDialog(isLive: chosen == 'live_course');
  }

  Future<void> _showCreateDialog({required bool isLive}) async {
    final creatorName = widget.defaultCreatorName?.trim() ?? '';
    final defaultTitle = creatorName.isNotEmpty
        ? '$creatorName的${isLive ? '直播' : '会议'}'
        : (isLive ? '公开直播' : '视频会议');
    final titleCtrl = TextEditingController();
    final maxCtrl =
        TextEditingController(text: '${widget.defaultMaxParticipants}');
    final urlCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (dlgCtx) {
        final theme = ChatThemeData.of(dlgCtx);
        final isDark = Theme.of(dlgCtx).brightness == Brightness.dark;
        final fieldFill =
            isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF5F5F5);
        Widget labeledField({
          required String label,
          required Widget field,
        }) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 48,
                child: Text(
                  label,
                  style: TextStyle(
                    color: theme.secondaryTextColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: field),
            ],
          );
        }
        return Dialog(
          backgroundColor: theme.surfaceColor,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 36),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isLive ? '发起公开直播' : '发起视频会议',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 18),
                    labeledField(
                      label: '标题',
                      field: TextField(
                        controller: titleCtrl,
                        autofocus: true,
                        maxLength: 32,
                        style: TextStyle(
                          color: theme.primaryTextColor,
                          fontSize: 15,
                        ),
                        decoration: InputDecoration(
                          hintText: defaultTitle,
                          hintStyle: TextStyle(
                            color: theme.hintTextColor,
                            fontSize: 14,
                          ),
                          counterText: '',
                          filled: true,
                          fillColor: fieldFill,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (isLive)
                      labeledField(
                        label: '流地址',
                        field: TextField(
                          controller: urlCtrl,
                          keyboardType: TextInputType.url,
                          style: TextStyle(
                            color: theme.primaryTextColor,
                            fontSize: 15,
                          ),
                          decoration: InputDecoration(
                            hintText: 'HLS/FLV，可留空',
                            hintStyle: TextStyle(
                              color: theme.hintTextColor,
                              fontSize: 14,
                            ),
                            filled: true,
                            fillColor: fieldFill,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      )
                    else
                      labeledField(
                        label: '人数',
                        field: TextField(
                          controller: maxCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: TextStyle(
                            color: theme.primaryTextColor,
                            fontSize: 15,
                          ),
                          decoration: InputDecoration(
                            hintText: '2～${widget.maxParticipantsLimit}',
                            hintStyle: TextStyle(
                              color: theme.hintTextColor,
                              fontSize: 14,
                            ),
                            suffixText: '人',
                            suffixStyle: TextStyle(
                              color: theme.secondaryTextColor,
                              fontSize: 14,
                            ),
                            filled: true,
                            fillColor: fieldFill,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Divider(
                height: 0.5,
                thickness: 0.5,
                color: theme.dividerColor,
              ),
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => Navigator.of(dlgCtx).pop(false),
                        child: Center(
                          child: Text(
                            '取消',
                            style: TextStyle(
                              color: theme.primaryTextColor,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                    VerticalDivider(
                      width: 0.5,
                      thickness: 0.5,
                      color: theme.dividerColor,
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () => Navigator.of(dlgCtx).pop(true),
                        child: Center(
                          child: Text(
                            isLive ? '开播' : '发起',
                            style: const TextStyle(
                              color: Color(0xFF576B95),
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final title =
        titleCtrl.text.trim().isEmpty ? defaultTitle : titleCtrl.text.trim();
    if (isLive) {
      await widget.onCreateLiveCourse?.call(title, urlCtrl.text.trim());
    } else {
      final parsedMax =
          int.tryParse(maxCtrl.text.trim()) ?? widget.defaultMaxParticipants;
      final maxP = parsedMax.clamp(2, widget.maxParticipantsLimit);
      await widget.onCreateCourse?.call(title, maxP);
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          widget.title,
          style: TextStyle(
            color: theme.primaryTextColor,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (_canCreate)
            TextButton(
              onPressed: _onTapCreate,
              child: Text(
                '发起',
                style: TextStyle(
                  color: theme.primaryTextColor,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: ColoredBox(
            color: theme.dividerColor,
            child: const SizedBox(height: 0.5, width: double.infinity),
          ),
        ),
      ),
      body: RefreshIndicator(
        color: const Color(0xFF07C160),
        onRefresh: _load,
        child: _loading
            ? const Center(child: CupertinoActivityIndicator())
            : _courses.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 160),
                      Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.videocam_outlined,
                              size: 48,
                              color: theme.hintTextColor,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _canCreate
                                  ? '暂无进行中的会议或直播，点右上角「发起」'
                                  : '暂无进行中的会议或直播',
                              style: TextStyle(
                                color: theme.secondaryTextColor,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    itemCount: _courses.length,
                    separatorBuilder: (_, __) => ColoredBox(
                      color: theme.surfaceColor,
                      child: Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: theme.dividerColor,
                        indent: 72,
                      ),
                    ),
                    itemBuilder: (_, i) {
                      final course = _courses[i];
                      final isLive = course['kind'] == 'live_course';
                      final title = (course['title'] ??
                              (isLive ? '公开直播' : '视频会议'))
                          .toString();
                      final count =
                          (course['participantCount'] as num?)?.toInt() ?? 0;
                      final maxP = isLive
                          ? 0
                          : ((course['maxParticipants'] as num?)?.toInt() ??
                              widget.defaultMaxParticipants);
                      final isFull = !isLive && maxP > 0 && count >= maxP;
                      final roomID = (course['meetingID'] ?? '').toString();
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      final tagBg = isDark
                          ? const Color(0xFF2C2C2E)
                          : const Color(0xFFF2F2F2);
                      final iconColor = isLive
                          ? const Color(0xFFFA5151)
                          : const Color(0xFF07C160);
                      return Material(
                        color: theme.surfaceColor,
                        child: InkWell(
                          onTap: isFull
                              ? null
                              : () => widget.onJoinCourse(course),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: iconColor.withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Icon(
                                    isLive
                                        ? Icons.live_tv_rounded
                                        : Icons.videocam_rounded,
                                    color: iconColor,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: theme.primaryTextColor,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w400,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: tagBg,
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                            ),
                                            child: Text(
                                              isLive ? '公开直播' : '视频会议',
                                              style: TextStyle(
                                                color: theme.secondaryTextColor,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w400,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        isLive
                                            ? '$count 人在看 · $roomID'
                                            : '$count/$maxP 人 · $roomID',
                                        style: TextStyle(
                                          color: theme.secondaryTextColor,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isFull
                                      ? '已满'
                                      : (isLive ? '观看' : '进入'),
                                  style: TextStyle(
                                    color: isFull
                                        ? theme.hintTextColor
                                        : theme.secondaryTextColor,
                                    fontSize: 13.5,
                                  ),
                                ),
                                if (!isFull) ...[
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.chevron_right,
                                    size: 18,
                                    color: theme.hintTextColor,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}
