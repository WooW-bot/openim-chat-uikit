import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

/// Unified WeChat-style list page for both small-class interactive courses
/// (`kind == 'course'`, capped) and large one-way live courses
/// (`kind == 'live_course'`, unlimited).
///
/// Only allowlisted/admin accounts (`canCreateCourse`) see the "开课" button.
/// Tapping "开课" opens a WeChat action sheet to choose 小班课 or 大班课.
class CourseListPage extends StatefulWidget {
  const CourseListPage({
    super.key,
    required this.fetchCourses,
    required this.fetchCanCreateCourse,
    this.onCreateCourse,
    this.onCreateLiveCourse,
    required this.onJoinCourse,
    this.title = '网课',
    this.defaultMaxParticipants = 30,
    this.maxParticipantsLimit = 50,
  });

  final Future<List<Map<String, dynamic>>> Function() fetchCourses;
  final Future<bool> Function() fetchCanCreateCourse;
  final Future<void> Function(String title, int maxParticipants)? onCreateCourse;
  final Future<void> Function(String title, String playUrl)? onCreateLiveCourse;
  final void Function(Map<String, dynamic> course) onJoinCourse;
  final String title;
  final int defaultMaxParticipants;
  final int maxParticipantsLimit;

  @override
  State<CourseListPage> createState() => _CourseListPageState();
}

class _CourseListPageState extends State<CourseListPage> {
  List<Map<String, dynamic>> _courses = const [];
  bool _loading = true;
  bool _canCreate = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<dynamic>([
        widget.fetchCourses(),
        widget.fetchCanCreateCourse(),
      ]);
      if (!mounted) return;
      setState(() {
        _courses = results[0] as List<Map<String, dynamic>>;
        _canCreate = results[1] as bool;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _onTapCreate() async {
    final chosen = await showWeChatActionSheet<String>(
      context: context,
      title: '选择开课类型',
      items: const [
        WeChatActionSheetItem(
          label: '小班课（互动连麦 · 限人数）',
          value: 'course',
        ),
        WeChatActionSheetItem(
          label: '大班课（单向直播 · 不限人数）',
          value: 'live_course',
        ),
      ],
    );
    if (chosen == null || !mounted) return;
    await _showCreateDialog(isLive: chosen == 'live_course');
  }

  Future<void> _showCreateDialog({required bool isLive}) async {
    final titleCtrl = TextEditingController();
    final maxCtrl =
        TextEditingController(text: '${widget.defaultMaxParticipants}');
    final urlCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (dlgCtx) {
        final theme = ChatThemeData.of(dlgCtx);
        return Dialog(
          backgroundColor: theme.surfaceColor,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 40),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isLive ? '发起大班课直播' : '发起小班课',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: titleCtrl,
                      autofocus: true,
                      maxLength: 32,
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 15,
                      ),
                      decoration: InputDecoration(
                        hintText: isLive
                            ? '课程标题（例如：2026 年度技术公开课）'
                            : '课程标题（例如：Flutter 架构实践课）',
                        hintStyle: TextStyle(
                          color: theme.hintTextColor,
                          fontSize: 14,
                        ),
                        counterText: '',
                        filled: true,
                        fillColor: theme.inputFillColor,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (isLive)
                      TextField(
                        controller: urlCtrl,
                        keyboardType: TextInputType.url,
                        style: TextStyle(
                          color: theme.primaryTextColor,
                          fontSize: 15,
                        ),
                        decoration: InputDecoration(
                          hintText: '直播流地址（HLS/FLV，可留空）',
                          hintStyle: TextStyle(
                            color: theme.hintTextColor,
                            fontSize: 14,
                          ),
                          filled: true,
                          fillColor: theme.inputFillColor,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      )
                    else
                      TextField(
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
                          hintText: '最大人数（2～${widget.maxParticipantsLimit}）',
                          hintStyle: TextStyle(
                            color: theme.hintTextColor,
                            fontSize: 14,
                          ),
                          filled: true,
                          fillColor: theme.inputFillColor,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide.none,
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
                            isLive ? '开播' : '开课',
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
    final title = titleCtrl.text.trim().isEmpty
        ? (isLive ? '大班课直播' : '小班课')
        : titleCtrl.text.trim();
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
        backgroundColor: theme.surfaceColor,
        elevation: 0,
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
              child: const Text(
                '开课',
                style: TextStyle(
                  color: Color(0xFF07C160),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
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
                              Icons.school_outlined,
                              size: 48,
                              color: theme.hintTextColor,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _canCreate
                                  ? '暂无进行中的课程，点右上角「开课」'
                                  : '暂无进行中的课程',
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
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _courses.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: theme.dividerColor,
                      indent: 16,
                    ),
                    itemBuilder: (_, i) {
                      final course = _courses[i];
                      final isLive = course['kind'] == 'live_course';
                      final title = (course['title'] ??
                              (isLive ? '大班课直播' : '小班课'))
                          .toString();
                      final count =
                          (course['participantCount'] as num?)?.toInt() ?? 0;
                      final maxP = isLive
                          ? 0
                          : ((course['maxParticipants'] as num?)?.toInt() ??
                              widget.defaultMaxParticipants);
                      final isFull = !isLive && maxP > 0 && count >= maxP;
                      final roomID = (course['meetingID'] ?? '').toString();
                      final accent = isLive
                          ? const Color(0xFFFA5151)
                          : const Color(0xFF07C160);
                      return ListTile(
                        tileColor: theme.surfaceColor,
                        leading: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            isLive
                                ? Icons.live_tv_rounded
                                : Icons.school_rounded,
                            color: accent,
                            size: 22,
                          ),
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.primaryTextColor,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isLive ? '大班课' : '小班课',
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          isLive
                              ? '直播号 $roomID · $count 人在看'
                              : '课程号 $roomID · $count / $maxP 人',
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 12.5,
                          ),
                        ),
                        trailing: FilledButton(
                          onPressed: isFull
                              ? null
                              : () => widget.onJoinCourse(course),
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            disabledBackgroundColor: theme.dividerColor,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 0,
                            ),
                            minimumSize: const Size(56, 30),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: Text(
                            isFull ? '已满' : (isLive ? '观看' : '进入'),
                            style: TextStyle(
                              color: isFull
                                  ? theme.hintTextColor
                                  : Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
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
