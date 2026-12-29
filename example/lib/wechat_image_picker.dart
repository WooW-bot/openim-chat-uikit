import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

const Color _kWeChatGreen = Color(0xFF07C160);

/// 微信风格相册选图返回结果（含用户是否勾选「原图」）。
class WeChatImagePickerResult {
  const WeChatImagePickerResult({
    required this.assets,
    required this.sendOriginal,
  });

  final List<AssetEntity> assets;
  final bool sendOriginal;
}

/// 直接打开微信风格多图选择器，底部栏原生提供「预览 / ○ 原图 / 发送(N)」。
Future<WeChatImagePickerResult?> pickWeChatImages(
  BuildContext context, {
  int maxAssets = 9,
}) async {
  const requestOption = PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.image,
      mediaLocation: false,
    ),
  );
  final permission = await PhotoManager.requestPermissionExtend(
    requestOption: requestOption,
  );
  if (!context.mounted) return null;
  if (!permission.hasAccess) {
    final goSettings = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('需要相册权限'),
        content: const Text('请在系统设置中允许访问照片，以便在聊天中选择并发送图片。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('去设置'),
          ),
        ],
      ),
    );
    if (goSettings == true) {
      await PhotoManager.openSetting();
    }
    return null;
  }

  final provider = DefaultAssetPickerProvider(
    maxAssets: maxAssets,
    requestType: RequestType.image,
  );
  final sendOriginal = ValueNotifier<bool>(false);
  final delegate = _WeChatAssetPickerDelegate(
    provider: provider,
    initialPermission: permission,
    sendOriginal: sendOriginal,
    permissionRequestOption: requestOption,
    themeColor: _kWeChatGreen,
  );

  final assets = await AssetPicker.pickAssetsWithDelegate<
      AssetEntity,
      AssetPathEntity,
      DefaultAssetPickerProvider>(
    context,
    delegate: delegate,
    permissionRequestOption: requestOption,
  );
  final isOriginal = sendOriginal.value;
  sendOriginal.dispose();
  if (assets == null || assets.isEmpty) return null;
  return WeChatImagePickerResult(
    assets: assets,
    sendOriginal: isOriginal,
  );
}

class _WeChatAssetPickerDelegate extends DefaultAssetPickerBuilderDelegate {
  _WeChatAssetPickerDelegate({
    required super.provider,
    required super.initialPermission,
    required this.sendOriginal,
    required this.permissionRequestOption,
    super.themeColor,
  });

  final ValueNotifier<bool> sendOriginal;
  final PermissionRequestOption permissionRequestOption;

  @override
  Future<void> viewAsset(
    BuildContext context,
    int? index,
    AssetEntity currentAsset,
  ) async {
    final p = provider;
    final revert = shouldRevertGrid ?? false;
    final selected = p.selectedAssets;
    final List<AssetEntity> current;
    final int effectiveIndex;
    if (index == null) {
      current = revert ? selected.reversed.toList(growable: false) : selected;
      effectiveIndex = current.indexOf(currentAsset);
    } else {
      current = p.currentAssets;
      effectiveIndex = revert ? current.length - index - 1 : index;
    }
    if (current.isEmpty || effectiveIndex < 0) return;

    final result = await AssetPickerViewer.pushToViewer(
      context,
      currentIndex: effectiveIndex,
      previewAssets: current,
      themeData: theme,
      previewThumbnailSize: previewThumbnailSize,
      selectPredicate: selectPredicate,
      selectedAssets: selected,
      selectorProvider: p,
      specialPickerType: specialPickerType,
      maxAssets: p.maxAssets,
      shouldReversePreview: revert,
      shouldAutoplayPreview: shouldAutoplayPreview,
      permissionRequestOption: permissionRequestOption,
      useRootNavigator: viewerUseRootNavigator,
      pageRouteSettings: viewerPageRouteSettings,
      pageRouteBuilder: viewerPageRouteBuilder,
    );
    if (result != null && context.mounted) {
      Navigator.maybeOf(context)?.maybePop(result);
    }
  }

  @override
  Widget bottomActionBar(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final barColor = theme.bottomAppBarTheme.color ?? const Color(0xFF222222);
    final children = <Widget>[
      if (isPermissionLimited) accessLimitedBottomTip(context),
      if (hasBottomActions)
        Container(
          height: bottomActionBarHeight + bottomPadding,
          padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
            bottom: bottomPadding,
          ),
          color: barColor.withValues(
            alpha: isAppleOS(context) ? 0.9 : 1.0,
          ),
          child: Row(
            children: <Widget>[
              if (isPreviewEnabled) previewButton(context),
              const Spacer(),
              _OriginalToggle(
                sendOriginal: sendOriginal,
                provider: provider,
              ),
              const Spacer(),
              confirmButton(context),
            ],
          ),
        ),
    ];
    Widget child = Column(
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
    if (isAppleOS(context)) {
      child = ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: appleOSBlurRadius,
            sigmaY: appleOSBlurRadius,
          ),
          child: child,
        ),
      );
    }
    return child;
  }
}

class _OriginalToggle extends StatefulWidget {
  const _OriginalToggle({
    required this.sendOriginal,
    required this.provider,
  });

  final ValueNotifier<bool> sendOriginal;
  final DefaultAssetPickerProvider provider;

  @override
  State<_OriginalToggle> createState() => _OriginalToggleState();
}

class _OriginalToggleState extends State<_OriginalToggle> {
  final Map<String, int> _sizeCache = <String, int>{};
  int? _totalBytes;
  String _lastKey = '';

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}M';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).round()}K';
    }
    return '${bytes}B';
  }

  void _refreshSizeIfNeeded() {
    if (!widget.sendOriginal.value || widget.provider.selectedAssets.isEmpty) {
      _lastKey = '';
      if (_totalBytes != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _totalBytes != null) {
            setState(() => _totalBytes = null);
          }
        });
      }
      return;
    }
    final assets = List<AssetEntity>.from(widget.provider.selectedAssets);
    final key = assets.map((e) => e.id).join(',');
    if (key == _lastKey) return;
    _lastKey = key;

    () async {
      var sum = 0;
      for (final asset in assets) {
        final cached = _sizeCache[asset.id];
        if (cached != null) {
          sum += cached;
          continue;
        }
        try {
          final file = await asset.originFile;
          final len = file != null ? await file.length() : 0;
          _sizeCache[asset.id] = len;
          sum += len;
        } catch (_) {}
      }
      if (!mounted || key != _lastKey || !widget.sendOriginal.value) return;
      setState(() => _totalBytes = sum > 0 ? sum : null);
    }();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([widget.sendOriginal, widget.provider]),
      builder: (context, _) {
        final selected = widget.sendOriginal.value;
        _refreshSizeIfNeeded();
        final label = (selected && _totalBytes != null)
            ? '原图(${_formatBytes(_totalBytes!)})'
            : '原图';
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.sendOriginal.value = !selected,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? _kWeChatGreen : Colors.transparent,
                    border: Border.all(
                      color: selected ? _kWeChatGreen : Colors.white70,
                      width: 1.5,
                    ),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check,
                          size: 13,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
