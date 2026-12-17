import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'dart:ui';

import 'package:html/dom.dart' as dom;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:flutter_bbcode/flutter_bbcode.dart';
import 'package:bbob_dart/bbob_dart.dart' as bbob;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import '../utils/url_launcher_helper.dart';
import '../services/api/api_service.dart';
import '../services/storage/storage_service.dart';
import '../models/app_models.dart';
import '../models/anidb_info.dart';
import '../services/downloader/downloader_config.dart';
import '../services/downloader/downloader_service.dart';
import '../services/downloader/downloader_models.dart';
import '../services/local_download_service.dart';
import '../services/downloader/single_download_flow.dart';
import '../widgets/app_accent.dart';
import '../widgets/torrent_download_dialog.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/full_screen_image_viewer.dart';

import 'package:pt_mate/utils/notification_helper.dart';

import '../utils/screen_utils.dart';
import '../utils/detail_page_route.dart';
import '../utils/motion.dart';
import '../utils/sensitive_data_redactor.dart';
import '../services/logging/app_log.dart';

// 自定义Quote标签处理器
class CustomQuoteTag extends WrappedStyleTag {
  final TextStyle headerTextStyle;

  CustomQuoteTag({this.headerTextStyle = const TextStyle()}) : super("quote");

  @override
  List<InlineSpan> wrap(
    FlutterRenderer renderer,
    bbob.Element element,
    List<InlineSpan> spans,
  ) {
    String? author = element.attributes.isNotEmpty
        ? element.attributes.values.first
        : null;

    return [
      WidgetSpan(
        child: CustomQuoteDisplay(
          author: author,
          headerTextStyle: headerTextStyle,
          content: spans,
        ),
      ),
    ];
  }
}

class CustomQuoteDisplay extends StatelessWidget {
  final String? author;
  final TextStyle headerTextStyle;
  final List<InlineSpan> content;

  const CustomQuoteDisplay({
    super.key,
    required this.content,
    this.author,
    this.headerTextStyle = const TextStyle(),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.5),
          width: 1,
        ),
        borderRadius: BorderRadius.circular(8),
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 引用标识头部
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(7),
                topRight: Radius.circular(7),
              ),
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(
                    context,
                  ).colorScheme.outline.withValues(alpha: 0.3),
                  width: 0.5,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.format_quote,
                  size: 16,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  author != null ? '$author 说:' : '引用',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Theme.of(context).colorScheme.primary,
                  ).merge(headerTextStyle),
                ),
              ],
            ),
          ),
          // 引用内容
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            child: RichText(
              text: TextSpan(
                children: content,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurface,
                  fontStyle: FontStyle.italic,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// 自定义IMG标签处理器
class CustomImgTag extends AdvancedTag {
  final SiteConfig? siteConfig;

  CustomImgTag({this.siteConfig}) : super("img");

  @override
  List<InlineSpan> parse(FlutterRenderer renderer, element) {
    if (element.children.isEmpty) {
      return [TextSpan(text: "[$tag]")];
    }

    // 图片URL是第一个子节点的文本内容
    String imageUrl = element.children.first.textContent;

    final image = CachedNetworkImage(
      imageUrl: imageUrl,
      siteConfig: siteConfig,
      fit: BoxFit.contain,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) {
          return child;
        }
        return Container(
          height: 200,
          alignment: Alignment.center,
          child: const CircularProgressIndicator(),
        );
      },
      errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
      imageBuilder: (context, imageData, image) => GestureDetector(
        onTap: () => _showFullScreenImage(context, imageData),
        child: image,
      ),
    );

    if (renderer.peekTapAction() != null) {
      return [
        WidgetSpan(
          child: GestureDetector(onTap: renderer.peekTapAction(), child: image),
        ),
      ];
    }

    return [WidgetSpan(child: image)];
  }

  // 显示全屏图片查看器
  void _showFullScreenImage(BuildContext context, List<int> imageData) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (context) => FullScreenImageViewer.memory(
        imageData: Uint8List.fromList(imageData),
      ),
    );
  }
}

// 自定义Hide标签处理器
class CustomHideTag extends WrappedStyleTag {
  CustomHideTag() : super("hide");

  @override
  List<InlineSpan> wrap(
    FlutterRenderer renderer,
    bbob.Element element,
    List<InlineSpan> spans,
  ) {
    return [WidgetSpan(child: CustomHideDisplay(content: spans))];
  }
}

class CustomHideDisplay extends StatefulWidget {
  final List<InlineSpan> content;

  const CustomHideDisplay({super.key, required this.content});

  @override
  State<CustomHideDisplay> createState() => _CustomHideDisplayState();
}

class _CustomHideDisplayState extends State<CustomHideDisplay> {
  bool _isVisible = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        setState(() {
          _isVisible = !_isVisible;
        });
      },
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
            width: 1,
          ),
        ),
        child: Stack(
          children: [
            // 内容层
            Container(
              padding: const EdgeInsets.all(8),
              child: RichText(
                text: TextSpan(
                  children: widget.content,
                  style: DefaultTextStyle.of(context).style,
                ),
              ),
            ),
            // 毛玻璃遮罩层
            if (!_isVisible)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 3.0, sigmaY: 3.0),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.surface.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Center(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.visibility,
                              size: 16,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurface.withValues(alpha: 0.7),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '点击显示隐藏内容',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// 自定义Size标签处理器
class CustomSizeTag extends WrappedStyleTag {
  CustomSizeTag() : super("size");

  @override
  List<InlineSpan> wrap(
    FlutterRenderer renderer,
    bbob.Element element,
    List<InlineSpan> spans,
  ) {
    // 获取size属性值
    String? sizeValue = element.attributes['size'];
    if (sizeValue == null || sizeValue.isEmpty) {
      // 如果没有size属性，尝试从第一个属性值中获取
      if (element.attributes.isNotEmpty) {
        sizeValue = element.attributes.values.first;
      } else {
        sizeValue = '14';
      }
    }

    // 解析size值并确定字体大小
    double fontSize = _parseSizeValue(sizeValue);

    // 应用字体大小样式到所有子span
    return spans.map((span) {
      if (span is TextSpan) {
        return TextSpan(
          text: span.text,
          style: (span.style ?? const TextStyle()).copyWith(fontSize: fontSize),
          children: span.children,
        );
      }
      return span;
    }).toList();
  }

  // 解析size值并返回对应的字体大小
  double _parseSizeValue(String sizeValue) {
    // 移除可能的等号和空格
    sizeValue = sizeValue.replaceAll('=', '').trim();

    // 尝试解析为数字
    final double? numValue = double.tryParse(sizeValue);
    if (numValue == null) {
      return 12.8; // 默认字体大小 (14.0 * 0.8)
    }

    if (numValue < 10) {
      // 值在10以下：按照HTML <font> 标签 size 属性映射，统一缩小到80%
      // Font=1:8px, Font=2:10.4px, Font=3:12.8px, Font=4:14.4px, Font=5:19.2px, Font=6:25.6px, Font=7:38.4px
      switch (numValue.toInt()) {
        case 1:
          return 8.0; // 10.0 * 0.8
        case 2:
          return 10.4; // 13.0 * 0.8
        case 3:
          return 12.8; // 16.0 * 0.8
        case 4:
          return 14.4; // 18.0 * 0.8
        case 5:
          return 19.2; // 24.0 * 0.8
        case 6:
          return 25.6; // 32.0 * 0.8
        case 7:
          return 38.4; // 48.0 * 0.8
        default:
          return 12.8; // 默认为 size=3 的大小 (16.0 * 0.8)
      }
    } else if (numValue <= 100) {
      // 值在10-100：作为px绝对值，缩小到80%
      return numValue * 0.8;
    } else {
      // 值大于100：作为百分比倍数（除以100后乘以基础字体大小），缩小到80%
      return 12.8 * (numValue / 100); // 11.2 = 14.0 * 0.8
    }
  }
}

class TorrentDetailPage extends StatefulWidget {
  final TorrentItem torrentItem;
  final SiteFeatures siteFeatures;
  final List<DownloaderConfig> downloaderConfigs;
  final SiteConfig? siteConfig; // 可选的站点配置，用于聚合搜索

  const TorrentDetailPage({
    super.key,
    required this.torrentItem,
    required this.siteFeatures,
    required this.downloaderConfigs,
    this.siteConfig, // 可选参数
  });

  @override
  State<TorrentDetailPage> createState() => _TorrentDetailPageState();
}

class _TorrentDetailPageState extends State<TorrentDetailPage>
    with SingleTickerProviderStateMixin {
  // 静态正则对象，避免在频繁调用的渲染和清理方法中重复编译
  static final RegExp _colorTagRegExp = RegExp(
    r'\[color=([a-zA-Z]+)\]',
    caseSensitive: false,
  );
  static final RegExp _bbcodeTagRegExp = RegExp(r'\[(/?)(\w+)(?:=[^\]]+)?\]');
  static final RegExp _mdImageRegExp = RegExp(r'!\[.*?\]\(([^)]+)\)');
  static final RegExp _mdBoldRegExp = RegExp(r'\*\*([^*]+)\*\*');
  static final RegExp _listTagRegExp = RegExp(
    r'\[\*\]([^\[]*?)(?=\[|\s*$)',
    dotAll: true,
  );
  static final RegExp _urlImgUrlRegExp = RegExp(
    r'\[url\=[^\]]*\](.*?)\[/url\]',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _codeTagRegExp = RegExp(
    r'\[code\]\s*(.*?)\s*\[/code\]',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _imgTagRegExp = RegExp(
    r'\[img\]([^\]]+)\[/img\]',
    caseSensitive: false,
  );
  static final RegExp _openTagRegExp = RegExp(r'\[(\w+)(?:=[^\]]+)?\]');
  static final RegExp _closeTagRegExp = RegExp(r'\[/(\w+)\]');
  static final RegExp _quoteNestingRegExp = RegExp(
    r'\[quote\][^\[]*\[b\][^\[]*\[color[^\]]*\][^\[]*\[size[^\]]*\][^\[]*\[/quote\]',
  );
  static final RegExp _upperImgRegExp = RegExp(r'\[IMG\]');
  static final RegExp _emptySizeRegExp = RegExp(r'\[size\][^\[]*\[/size\]');
  static final RegExp _anyTagRegExp = RegExp(r'\[/?\w+(?:=[^\]]+)?\]');

  bool _loading = true;
  String? _error;
  dynamic _detail;
  bool _showImages = false;

  /// 种子详情正文的展开/收起覆盖值；null 表示按内容自动决定（英文简介默认折叠）。
  bool? _descExpandedOverride;

  /// WebView 主页面加载失败后的自动重试次数（0/1）。
  int _webViewRetry = 0;
  final List<String> _imageUrls = [];
  final Set<String> _expandedAniDbSections = <String>{};
  late bool _isCollected; // 分离收藏状态为独立变量

  /// 详情页右下角「操作」气泡菜单是否展开。
  bool _actionsOpen = false;

  /// 气泡菜单渲染在 Overlay 独立图层：开合只增删这一层，正文不重建，
  /// 鸿蒙上也就不会出现「点按钮整屏闪一下」。
  OverlayEntry? _actionsOverlay;
  final GlobalKey _fabKey = GlobalKey();

  /// 开合代数：用来让排队中的 postFrame 回调失效，避免快速连点时插入多个图层。
  int _actionsEpoch = 0;

  /// 气泡菜单的进场/退场动画由页面持有，Overlay 只把同一组动画挂到图层上。
  /// 连续快速开合时始终只有一个控制器在跑，不会叠加或残留。
  late final AnimationController _actionsAnim = AnimationController(
    vsync: this,
    duration: AppMotion.bubbleEnterDuration,
    reverseDuration: AppMotion.bubbleExitDuration,
  );
  late final Animation<double> _actionsOpacity = CurvedAnimation(
    parent: _actionsAnim,
    curve: AppMotion.bubbleEnterCurve,
    reverseCurve: AppMotion.bubbleExitCurve,
  );
  late final Animation<double> _actionsScale = Tween<double>(
    begin: AppMotion.bubbleScaleFrom,
    end: 1,
  ).animate(_actionsOpacity);

  // 评论相关状态
  bool _commentsLoading = false;
  String? _commentsError;
  TorrentCommentList? _comments;
  final GlobalKey _commentsKey = GlobalKey(); // 用于滚动到评论区

  // BBCode渲染缓存
  String? _cachedRawContent;
  Widget? _cachedBBCodeWidget;

  // WebView相关状态
  InAppWebViewController? _webViewController;
  bool _webViewLoading = false;
  String? _webViewError;

  // 优雅关闭 WebView，避免页面退出或跳转时出现崩溃
  Future<void> _disposeWebView() async {
    final controller = _webViewController;
    _webViewController = null;
    if (controller == null) return;
    try {
      await controller.stopLoading();
    } catch (_) {}
    try {
      await controller.loadUrl(
        urlRequest: URLRequest(url: WebUri('about:blank')),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _removeActionsOverlay();
    _actionsAnim.dispose();
    _disposeWebView();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _isCollected = widget.torrentItem.collection;
    AppLog.action('打开种子详情: ${widget.torrentItem.name}');
    _loadDetail();
    if (widget.siteFeatures.supportCommentDetail) {
      _loadComments();
    }
    _loadAutoLoadImagesSetting();
  }

  Future<void> _loadAutoLoadImagesSetting() async {
    final storage = Provider.of<StorageService>(context, listen: false);
    final autoLoad = await storage.loadAutoLoadImages();
    if (mounted) {
      setState(() {
        _showImages = autoLoad;
      });
    }
  }

  Future<void> _loadDetail() async {
    // 首次进入时 _loading 已是 true，重复 setState 会让第一帧之后再整页重建，
    // 鸿蒙上表现为页面「闪一下」；只有重试（有错误）或再次加载才需要置位。
    if (mounted && (!_loading || _error != null)) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final detail = await ApiService.instance.fetchTorrentDetail(
        widget.torrentItem.id,
        siteConfig: widget.siteConfig, // 传入站点配置
        description: widget.torrentItem.description, // 传入列表可能携带的描述
        detailUrl: widget.torrentItem.detailUrl,
      );
      if (mounted) {
        setState(() {
          _detail = detail;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = SensitiveDataRedactor.redactError(e, maxLength: 500);
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadComments() async {
    if (mounted) {
      setState(() {
        _commentsLoading = true;
        _commentsError = null;
      });
    }

    try {
      final comments = await ApiService.instance.fetchComments(
        widget.torrentItem.id,
        siteConfig: widget.siteConfig,
        pageSize: 100, // 获取较多评论
      );
      if (mounted) {
        setState(() {
          _comments = comments;
          _commentsLoading = false;
        });
      }
    } catch (e) {
      // 当评论 API 不可用时（如 404、API 不存在等），优雅降级为空评论列表
      if (mounted) {
        setState(() {
          // 返回空评论列表而不是显示错误
          _comments = TorrentCommentList(
            pageNumber: 1,
            pageSize: 100,
            total: 0,
            totalPages: 0,
            comments: [],
          );
          _commentsLoading = false;
          _commentsError = null;
        });
      }
    }
  }

  bool get _hasInlineDetailContent {
    final descrHtml = _detail?.descrHtml;
    if (descrHtml != null && descrHtml.isNotEmpty) {
      return true;
    }

    final descr = _detail?.descr?.toString();
    return descr != null && descr.isNotEmpty;
  }

  bool get _shouldShowInlineCommentsSection =>
      widget.siteFeatures.supportCommentDetail && _hasInlineDetailContent;

  Future<void> _ensureCommentsLoaded() async {
    if (!widget.siteFeatures.supportCommentDetail) {
      return;
    }

    if (_comments == null && !_commentsLoading) {
      await _loadComments();
    }
  }

  void _scrollToCommentsSection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }

      final ctx = _commentsKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  Future<void> _openComments() async {
    AppLog.action('打开评论: ${widget.torrentItem.name}');
    await _ensureCommentsLoaded();

    if (!mounted) {
      return;
    }

    if (_hasInlineDetailContent) {
      _scrollToCommentsSection();
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.comment, color: Colors.green),
                    const SizedBox(width: 8),
                    Text(
                      '用户评论 (${_comments?.total ?? widget.torrentItem.comments})',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(8),
                  child: _buildCommentsSection(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onDownload() async {
    AppLog.action('下载种子: ${widget.torrentItem.name}');
    try {
      final siteType = widget.siteConfig?.siteType;
      final confirmed = await confirmSingleDownload(
        deferUrl: siteType == SiteType.piggo,
        resolveUrl: () => ApiService.instance.genDlToken(
          id: widget.torrentItem.id,
          url: widget.torrentItem.downloadUrl,
          siteConfig: widget.siteConfig,
        ),
        confirm: (previewUrl) async {
          if (!mounted) return null;
          return showDialog<Map<String, dynamic>>(
            context: context,
            builder: (_) => TorrentDownloadDialog(
              torrentName: widget.torrentItem.name,
              downloadUrl: previewUrl,
              includesPigGo: siteType == SiteType.piggo,
              isGazelleSite: siteType?.supportsGazelleDownloadToken ?? false,
            ),
          );
        },
      );
      if (confirmed == null || !mounted) return;
      final (url: url, options: result) = confirmed;

      // 3. 判断下载模式
      final downloadToLocal = result['downloadToLocal'] as bool? ?? false;

      if (downloadToLocal) {
        // 本地下载模式
        final savedPath = await LocalDownloadService.instance
            .downloadAndSaveTorrent(
              downloadUrl: url,
              torrentName: widget.torrentItem.name,
              siteConfig: widget.siteConfig,
            );

        if (mounted && savedPath != null) {
          await Future.delayed(const Duration(milliseconds: 100));
          if (mounted) {
            NotificationHelper.showInfo(context, '种子文件已保存到: $savedPath');
          }
        }
      } else {
        // 远程下载器模式
        final target = requireRemoteDownloadTarget(result);
        final clientConfig = target.clientConfig;
        final password = target.password;
        final category = result['category'] as String?;
        final tags = result['tags'] as List<String>?;
        final savePath = result['savePath'] as String?;
        final autoTMM = result['autoTMM'] as bool?;
        final startPaused = result['startPaused'] as bool?;
        final useToken = result['useToken'] as bool?;

        // 4. 发送到下载器
        String finalUrl = url;
        if (widget.siteConfig?.siteType.supportsGazelleDownloadToken == true &&
            useToken == true &&
            !finalUrl.contains('usetoken=1')) {
          finalUrl += '&usetoken=1';
        }

        await DownloaderService.instance.addTask(
          config: clientConfig,
          password: password,
          params: AddTaskParams(
            url: finalUrl,
            category: category,
            tags: tags,
            savePath: savePath,
            autoTMM: autoTMM,
            startPaused: startPaused,
          ),
          siteConfig: widget.siteConfig,
        );

        if (mounted) {
          // 添加短暂延迟，确保对话框完全关闭后再显示SnackBar
          await Future.delayed(const Duration(milliseconds: 100));
          if (mounted) {
            NotificationHelper.showInfo(
              context,
              '已成功发送"${widget.torrentItem.name}"到 ${clientConfig.name}',
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        // 添加短暂延迟，确保对话框完全关闭后再显示SnackBar
        await Future.delayed(const Duration(milliseconds: 100));
        if (mounted) {
          if (e.toString().contains('NEED_PURCHASE')) {
            showDialog(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: const Text('需要购买'),
                content: const Text('该种子为付费种子且您尚未购买，请先前往网页端购买后再下载。'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    style: TextButton.styleFrom(
                      side: BorderSide(
                        color: Theme.of(dialogContext).colorScheme.outline,
                        width: 1.0,
                      ),
                    ),
                    child: const Text('取消'),
                  ),
                  ElevatedButton(
                    onPressed: () async {
                      Navigator.pop(dialogContext);
                      String purchaseUrl =
                          'https://rousi.pro/torrent/${widget.torrentItem.id}';
                      if (widget.siteConfig != null) {
                        var base = widget.siteConfig!.baseUrl;
                        if (!base.endsWith('/')) {
                          base = '$base/';
                        }
                        purchaseUrl = '${base}torrent/${widget.torrentItem.id}';
                      }
                      if (mounted) {
                        await UrlLauncherHelper.launchBrowser(
                          context,
                          purchaseUrl,
                        );
                      }
                    },
                    child: const Text('前往购买'),
                  ),
                ],
              ),
            );
          } else {
            NotificationHelper.showError(
              context,
              '下载失败：${SensitiveDataRedactor.redactError(e)}',
            );
          }
        }
      }
    }
  }

  Future<void> _onToggleCollection() async {
    final newCollectionState = !_isCollected;
    AppLog.action(
      '${newCollectionState ? "收藏" : "取消收藏"}: ${widget.torrentItem.name}',
    );

    // 立即更新UI状态 - 更新收藏状态变量并乐观更新传入的torrentItem对象
    if (mounted) {
      setState(() {
        _isCollected = newCollectionState;
        widget.torrentItem.collection = newCollectionState;
      });
    }

    // 异步后台请求
    try {
      await ApiService.instance.toggleCollection(
        id: widget.torrentItem.id,
        make: newCollectionState,
        siteConfig: widget.siteConfig,
      );
    } catch (e) {
      // 请求失败，恢复原状态 - 恢复收藏状态变量和torrentItem对象
      if (mounted) {
        setState(() {
          _isCollected = !newCollectionState;
          widget.torrentItem.collection = !newCollectionState;
        });
        // 添加短暂延迟，确保UI稳定后再显示SnackBar
        await Future.delayed(const Duration(milliseconds: 50));
        if (mounted) {
          NotificationHelper.showError(
        context,
        '收藏操作失败：${SensitiveDataRedactor.redactError(e)}',
      );
        }
      }
    }
  }

  String preprocessColorTags(String content) {
    // 常见颜色名称到十六进制代码的映射
    final Map<String, String> colorMap = {
      'red': '#FF0000',
      'blue': '#0000FF',
      'green': '#008000',
      'yellow': '#FFFF00',
      'orange': '#FFA500',
      'purple': '#800080',
      'pink': '#FFC0CB',
      'brown': '#A52A2A',
      'black': '#000000',
      'white': '#FFFFFF',
      'gray': '#808080',
      'grey': '#808080',
      'cyan': '#00FFFF',
      'magenta': '#FF00FF',
      'lime': '#00FF00',
      'navy': '#000080',
      'maroon': '#800000',
      'olive': '#808000',
      'teal': '#008080',
      'silver': '#C0C0C0',
      'royalblue': '#4169E1',
    };

    // 处理[color=colorname]标签
    return content.replaceAllMapped(_colorTagRegExp, (match) {
      final colorName = match.group(1)!.toLowerCase();
      final hexColor = colorMap[colorName];
      if (hexColor != null) {
        return '[color=$hexColor]';
      }
      // 如果找不到对应的颜色，使用黑色
      return '[color=#000000]';
    });
  }

  String _fixBBCodeErrors(String content) {
    String fixed = content;

    // 第一步：修复大小写问题（保持IMG标签，因为BBCode解析器支持）
    // 不需要强制转换为小写，解析器本身支持大小写

    // 第二步：清理无效的标签结构
    fixed = _cleanInvalidTags(fixed);

    // 第三步：修复未闭合的标签
    fixed = _fixUnclosedTags(fixed);

    return fixed;
  }

  String _cleanInvalidTags(String content) {
    final tagStack = <String>[];
    final result = StringBuffer();
    final allMatches = _bbcodeTagRegExp.allMatches(content);

    // 定义自闭合标签（不需要结束标签的标签）
    // 注意：BBCode中的img标签实际上需要闭合标签，所以不应该放在这里
    final selfClosingTags = {'br', 'hr'};

    int lastEnd = 0;

    for (final match in allMatches) {
      // 添加标签之前的文本
      result.write(content.substring(lastEnd, match.start));

      final isClosing = match.group(1) == '/';
      final tagName = match.group(2)!.toLowerCase();
      final fullMatch = match.group(0)!;

      if (isClosing) {
        // 处理结束标签
        if (tagStack.contains(tagName)) {
          // 找到对应的开始标签
          final index = tagStack.lastIndexOf(tagName);

          // 如果不是最后一个标签（存在嵌套错误）
          if (index != tagStack.length - 1) {
            // 只删除非自闭合的嵌套错误标签
            final tagsToRemove = <String>[];
            for (int i = index + 1; i < tagStack.length; i++) {
              final tag = tagStack[i];
              if (!selfClosingTags.contains(tag)) {
                tagsToRemove.add(tag);
              }
            }
            if (tagsToRemove.isNotEmpty) {
              debugPrint('删除嵌套错误的标签: $tagsToRemove');
            }
            // 从栈中移除这些标签
            tagStack.removeWhere((tag) => tagsToRemove.contains(tag));
          }

          // 输出当前结束标签
          result.write(fullMatch);

          // 从栈中移除当前标签
          final currentIndex = tagStack.lastIndexOf(tagName);
          if (currentIndex >= 0) {
            tagStack.removeAt(currentIndex);
          }
        } else {
          // 没有对应的开始标签，删除这个结束标签
          debugPrint('删除无效的结束标签: $fullMatch');
          // 不输出这个标签
        }
      } else {
        // 处理开始标签
        if (selfClosingTags.contains(tagName)) {
          // 自闭合标签，直接输出，不加入栈
          result.write(fullMatch);
        } else {
          // 普通标签，添加到栈和结果中
          tagStack.add(tagName);
          result.write(fullMatch);
        }
      }

      lastEnd = match.end;
    }

    // 添加剩余的文本
    result.write(content.substring(lastEnd));

    // 对于未闭合的标签，我们在_fixUnclosedTags中处理

    return result.toString();
  }

  String _fixUnclosedTags(String content) {
    final tagStack = <Map<String, dynamic>>[];
    final allMatches = _bbcodeTagRegExp.allMatches(content);
    final result = StringBuffer();

    // 定义自闭合标签（不需要结束标签的标签）
    final selfClosingTags = {'br', 'hr'};

    int lastEnd = 0;

    for (final match in allMatches) {
      // 添加标签之前的文本
      result.write(content.substring(lastEnd, match.start));

      final isClosing = match.group(1) == '/';
      final tagName = match.group(2)!.toLowerCase();
      final fullMatch = match.group(0)!;

      if (isClosing) {
        // 遇到结束标签时，需要先闭合所有在它之前未闭合的标签
        final tagsToClose = <String>[];
        bool foundMatchingTag = false;

        // 从栈顶开始查找匹配的开始标签
        for (int i = tagStack.length - 1; i >= 0; i--) {
          final stackTag = tagStack[i];
          if (stackTag['name'] == tagName) {
            foundMatchingTag = true;
            // 移除找到的标签
            tagStack.removeAt(i);
            break;
          } else {
            // 记录需要先闭合的标签
            tagsToClose.add(stackTag['name']);
          }
        }

        if (foundMatchingTag) {
          // 先闭合所有嵌套在内部的标签
          for (final tagToClose in tagsToClose) {
            result.write('[/$tagToClose]');
            debugPrint('自动闭合嵌套标签: [/$tagToClose]');
            // 从栈中移除这些标签
            tagStack.removeWhere((tag) => tag['name'] == tagToClose);
          }

          // 然后添加当前的结束标签
          result.write(fullMatch);
        } else {
          // 没有找到匹配的开始标签，这个结束标签是无效的
          // 在_cleanInvalidTags中应该已经处理过了，但为了安全起见还是输出
          result.write(fullMatch);
        }
      } else {
        // 开始标签
        if (!selfClosingTags.contains(tagName)) {
          tagStack.add({
            'name': tagName,
            'fullTag': fullMatch,
            'position': match.start,
          });
        }
        result.write(fullMatch);
      }

      lastEnd = match.end;
    }

    // 添加剩余的文本
    result.write(content.substring(lastEnd));

    // 为栈中剩余的标签（未闭合的标签）按照正确的嵌套顺序添加结束标签
    // 最后打开的标签应该最先闭合（LIFO - Last In, First Out）
    for (int i = tagStack.length - 1; i >= 0; i--) {
      final tag = tagStack[i];
      final tagName = tag['name'];
      result.write('[/$tagName]');
      debugPrint('为文档末尾未闭合的标签添加结束标签: [/$tagName] (原标签: ${tag['fullTag']})');
    }

    return result.toString();
  }

  void _analyzeTagStructure(String content) {
    debugPrint('--- 标签结构分析 ---');

    final allMatches = _bbcodeTagRegExp.allMatches(content);
    final tagStack = <String>[];
    final errors = <String>[];

    int lineNumber = 1;
    int columnNumber = 1;
    int lastIndex = 0;

    for (final match in allMatches) {
      // 计算行号和列号
      final beforeMatch = content.substring(lastIndex, match.start);
      final lines = beforeMatch.split('\n');
      if (lines.length > 1) {
        lineNumber += lines.length - 1;
        columnNumber = lines.last.length + 1;
      } else {
        columnNumber += beforeMatch.length;
      }

      final isClosing = match.group(1) == '/';
      final tagName = match.group(2)!.toLowerCase();
      final fullMatch = match.group(0)!;

      debugPrint('第$lineNumber行第$columnNumber列: $fullMatch');

      if (isClosing) {
        if (tagStack.contains(tagName)) {
          final index = tagStack.lastIndexOf(tagName);
          if (index != tagStack.length - 1) {
            // 标签顺序错误
            final expectedTag = tagStack.last;
            errors.add(
              '第$lineNumber行第$columnNumber列: 标签顺序错误，遇到[/$tagName]但期望[/$expectedTag]',
            );
          }
          tagStack.removeRange(index, tagStack.length);
        } else {
          errors.add('第$lineNumber行第$columnNumber列: 找不到对应的开始标签[$tagName]');
        }
      } else {
        tagStack.add(tagName);
      }

      lastIndex = match.end;
      columnNumber += match.group(0)!.length;
    }

    // 检查未闭合的标签
    for (final tag in tagStack) {
      errors.add('标签[$tag]没有闭合');
    }

    if (errors.isNotEmpty) {
      debugPrint('发现的错误:');
      for (final error in errors) {
        debugPrint('  • $error');
      }
    } else {
      debugPrint('标签结构正常');
    }

    debugPrint('当前标签栈: $tagStack');
  }

  Widget buildBBCodeContent(String content) {
    // 检查缓存是否有效
    final cacheKey = '$content|$_showImages'; // 包含显示图片状态的缓存键
    if (_cachedRawContent == cacheKey && _cachedBBCodeWidget != null) {
      return _cachedBBCodeWidget!;
    }

    String processedContent = content;

    // 修复常见的BBCode格式错误
    processedContent = _fixBBCodeErrors(processedContent);

    // 预处理Markdown格式的图片，转换为BBCode格式
    processedContent = processedContent.replaceAllMapped(
      _mdImageRegExp,
      (match) => '[img]${match.group(1)}[/img]',
    );

    // 预处理Markdown格式的粗体，转换为BBCode格式
    processedContent = processedContent.replaceAllMapped(
      _mdBoldRegExp,
      (match) => '[b]${match.group(1)}[/b]',
    );

    // 预处理[*]标签，转换为BBCode粗体格式
    processedContent = processedContent.replaceAllMapped(
      _listTagRegExp,
      (match) => '[b]${match.group(1)?.trim() ?? ''}[/b]',
    );

    // 预处理[url][img][/img][/url]嵌套标签，提取图片URL
    processedContent = processedContent.replaceAllMapped(
      _urlImgUrlRegExp,
      (match) => match.group(1)!,
    );

    // 预处理[code]标签，转换为等宽字体显示
    processedContent = processedContent.replaceAllMapped(
      _codeTagRegExp,
      (match) =>
          '[font=monospace][color=#666666]${match.group(1)}[/color][/font]',
    );
    // 提取图片URL用于统计
    _imageUrls.clear();
    for (final match in _imgTagRegExp.allMatches(processedContent)) {
      _imageUrls.add(match.group(1)!);
    }

    // 预处理颜色标签
    processedContent = preprocessColorTags(processedContent);

    // 如果不显示图片，替换图片标签为占位符
    if (!_showImages && _imageUrls.isNotEmpty) {
      processedContent = processedContent.replaceAllMapped(_imgTagRegExp, (
        match,
      ) {
        return '[图片已隐藏]';
      });
    }

    // 创建自定义样式表
    final stylesheet = defaultBBStylesheet(
      textStyle: const TextStyle(fontSize: 14, height: 1.5),
    ).copyWith(selectableText: true);

    // 添加自定义Quote标签处理器
    stylesheet.tags['quote'] = CustomQuoteTag();
    stylesheet.tags['QUOTE'] = CustomQuoteTag();

    // 如果显示图片，添加自定义IMG标签处理器
    if (_showImages) {
      stylesheet.tags['img'] = CustomImgTag(siteConfig: widget.siteConfig);
      stylesheet.tags['IMG'] = CustomImgTag(siteConfig: widget.siteConfig);
    }
    // 添加自定义size标签处理逻辑
    stylesheet.tags['size'] = CustomSizeTag();
    stylesheet.tags['SIZE'] = CustomSizeTag();

    // 添加自定义hide标签处理逻辑
    stylesheet.tags['hide'] = CustomHideTag();
    stylesheet.tags['HIDE'] = CustomHideTag();

    // 构建最终的Widget
    final contentWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 添加调试信息
        if (kDebugMode) ...[
          Container(
            padding: const EdgeInsets.all(8),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.yellow.withValues(alpha: 0.3),
              border: Border.all(color: Colors.orange),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'BBCode调试信息:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Text('原始内容长度: ${(_detail?.descr?.length ?? 0)}'),
                Text('处理后内容长度: ${processedContent.length}'),
                Text('是否包含BBCode标签: ${processedContent.contains('[')}'),
                Text(
                  '是否包含图片标签: ${processedContent.toLowerCase().contains('[img]')}',
                ),
                Text(
                  '是否包含引用标签: ${processedContent.toLowerCase().contains('[quote]')}',
                ),
                Text('图片URL数量: ${_imageUrls.length}'),
                Text('样式表标签数量: ${stylesheet.tags.length}'),

                // 显示所有支持的BBCode标签
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.blue.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '支持的标签: ${stylesheet.tags.keys.join(', ')}',
                    style: TextStyle(fontSize: 11, fontFamily: 'monospace'),
                  ),
                ),

                // 检测BBCode标签模式和错误
                Builder(
                  builder: (context) {
                    // 检测所有开始标签
                    final openTags = _openTagRegExp.allMatches(
                      processedContent,
                    );
                    final foundOpenTags = openTags
                        .map((match) => match.group(1))
                        .toList();

                    // 检测所有结束标签
                    final closeTags = _closeTagRegExp.allMatches(
                      processedContent,
                    );
                    final foundCloseTags = closeTags
                        .map((match) => match.group(1))
                        .toList();

                    // 检查标签匹配
                    final tagCounts = <String, int>{};
                    for (final tag in foundOpenTags) {
                      tagCounts[tag!] = (tagCounts[tag] ?? 0) + 1;
                    }
                    for (final tag in foundCloseTags) {
                      tagCounts[tag!] = (tagCounts[tag] ?? 0) - 1;
                    }

                    final unmatchedTags = tagCounts.entries
                        .where((e) => e.value != 0)
                        .toList();
                    final hasErrors = unmatchedTags.isNotEmpty;

                    // 检测嵌套错误
                    final nestingErrors = <String>[];

                    // 检测常见的嵌套错误模式
                    if (_quoteNestingRegExp.hasMatch(processedContent)) {
                      nestingErrors.add('quote标签内嵌套了b/color/size标签但没有正确闭合');
                    }

                    if (_upperImgRegExp.hasMatch(processedContent)) {
                      nestingErrors.add('发现大写IMG标签，应该使用小写img');
                    }

                    if (_emptySizeRegExp.hasMatch(processedContent)) {
                      nestingErrors.add('发现空的size标签');
                    }

                    // 检测标签顺序错误
                    final orderErrors = <String>[];
                    final tagStack = <String>[];
                    final allMatches = _anyTagRegExp.allMatches(
                      processedContent,
                    );

                    for (final match in allMatches) {
                      final fullTag = match.group(0)!;
                      if (fullTag.startsWith('[/')) {
                        // 结束标签
                        final tagName = fullTag
                            .substring(2, fullTag.length - 1)
                            .toLowerCase();
                        if (tagStack.isNotEmpty &&
                            tagStack.last.toLowerCase() == tagName) {
                          tagStack.removeLast();
                        } else {
                          orderErrors.add(
                            '标签顺序错误：遇到$fullTag但期望的是${tagStack.isNotEmpty ? "[/${tagStack.last}]" : "无开始标签"}',
                          );
                        }
                      } else {
                        // 开始标签
                        final tagName = fullTag.substring(
                          1,
                          fullTag.contains('=')
                              ? fullTag.indexOf('=')
                              : fullTag.length - 1,
                        );
                        tagStack.add(tagName);
                      }
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: foundOpenTags.isEmpty
                                ? Colors.red.withValues(alpha: 0.1)
                                : Colors.green.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '检测到的开始标签: ${foundOpenTags.isEmpty ? "无" : foundOpenTags.toSet().join(', ')}',
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.only(top: 2),
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: foundCloseTags.isEmpty
                                ? Colors.red.withValues(alpha: 0.1)
                                : Colors.blue.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '检测到的结束标签: ${foundCloseTags.isEmpty ? "无" : foundCloseTags.toSet().join(', ')}',
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        if (hasErrors)
                          Container(
                            margin: const EdgeInsets.only(top: 2),
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.red),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '⚠️ 标签匹配错误:',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.red,
                                  ),
                                ),
                                ...unmatchedTags.map(
                                  (entry) => Text(
                                    '${entry.key}: ${entry.value > 0 ? "缺少${entry.value}个结束标签" : "多了${-entry.value}个结束标签"}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontFamily: 'monospace',
                                      color: Colors.red,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (nestingErrors.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(top: 2),
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.orange.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.orange),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '⚠️ 嵌套问题:',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.orange,
                                  ),
                                ),
                                ...nestingErrors.map(
                                  (error) => Text(
                                    '• $error',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontFamily: 'monospace',
                                      color: Colors.orange[700],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (orderErrors.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(top: 2),
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.purple.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.purple),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '⚠️ 标签顺序错误:',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.purple,
                                  ),
                                ),
                                ...orderErrors
                                    .take(3)
                                    .map(
                                      (error) => Text(
                                        '• $error',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontFamily: 'monospace',
                                          color: Colors.purple[700],
                                        ),
                                      ),
                                    ),
                                if (orderErrors.length > 3)
                                  Text(
                                    '• ... 还有${orderErrors.length - 3}个错误',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontFamily: 'monospace',
                                      color: Colors.purple[700],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),

                if (processedContent.length < 500)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '内容预览:\n$processedContent',
                      style: TextStyle(fontSize: 12, fontFamily: 'monospace'),
                    ),
                  ),
                if (processedContent.isEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '⚠️ 内容为空！原始数据: ${_detail?.descr ?? "null"}',
                      style: TextStyle(fontSize: 12, color: Colors.red),
                    ),
                  ),

                // 添加控制台日志输出按钮
                Row(
                  children: [
                    ElevatedButton(
                      onPressed: () {
                        debugPrint('=== BBCode Debug Info ===');
                        debugPrint('原始内容长度: ${_detail?.descr?.length ?? 0}');
                        debugPrint('处理后内容长度: ${processedContent.length}');
                        debugPrint('图片URLs数量: ${_imageUrls.length}');
                        debugPrint('样式表标签: ${stylesheet.tags.keys.toList()}');

                        // 输出内容的前500个字符用于调试
                        final originalContent =
                            _detail?.descr?.toString() ?? '';
                        debugPrint('--- 原始内容预览 ---');
                        debugPrint(
                          originalContent.length > 500
                              ? '${originalContent.substring(0, 500)}...'
                              : originalContent,
                        );

                        debugPrint('--- 处理后内容预览 ---');
                        debugPrint(
                          processedContent.length > 500
                              ? '${processedContent.substring(0, 500)}...'
                              : processedContent,
                        );

                        // 调用详细的标签结构分析
                        _analyzeTagStructure(processedContent);

                        debugPrint('========================');
                      },
                      child: Text('输出到控制台', style: TextStyle(fontSize: 12)),
                    ),
                    SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () {
                        debugPrint('=== BBCode 修复功能测试 ===');

                        // 测试1: 图像标签测试（包括大小写）
                        final imgTest =
                            '[img]https://example.com/test1.jpg[/img] [IMG]https://example.com/test2.jpg[/IMG]';
                        debugPrint('图像标签测试:');
                        debugPrint('原始: $imgTest');
                        final processedImg = _fixBBCodeErrors(imgTest);
                        debugPrint('处理后: $processedImg');
                        _analyzeTagStructure(processedImg);

                        debugPrint('---');

                        // 测试2: 标签嵌套错误测试
                        final nestingTest = '[b][color=red]文本[/b][/color]';
                        debugPrint('标签嵌套错误测试:');
                        debugPrint('原始: $nestingTest');
                        final processedNesting = _fixBBCodeErrors(nestingTest);
                        debugPrint('处理后: $processedNesting');
                        _analyzeTagStructure(processedNesting);

                        debugPrint('---');

                        // 测试3: 无效结束标签测试
                        final invalidEndTest = '文本[/color]更多文本[/size]';
                        debugPrint('无效结束标签测试:');
                        debugPrint('原始: $invalidEndTest');
                        final processedInvalid = _fixBBCodeErrors(
                          invalidEndTest,
                        );
                        debugPrint('处理后: $processedInvalid');
                        _analyzeTagStructure(processedInvalid);

                        debugPrint('---');

                        // 测试4: 未闭合标签测试
                        final unclosedTest = '[b]粗体文本[color=red]红色文本';
                        debugPrint('未闭合标签测试:');
                        debugPrint('原始: $unclosedTest');
                        final processedUnclosed = _fixBBCodeErrors(
                          unclosedTest,
                        );
                        debugPrint('处理后: $processedUnclosed');
                        _analyzeTagStructure(processedUnclosed);

                        debugPrint('---');

                        // 测试5: 用户报告的具体案例
                        final userCaseTest =
                            '[URL=https://imgbox.com/uWAzQP5s][IMG]https://thumbs2.imgbox.com/61/46/uWAzQP5s_t.jpg[/IMG][/URL]';
                        debugPrint('用户报告案例测试:');
                        debugPrint('原始: $userCaseTest');
                        final processedUserCase = _fixBBCodeErrors(
                          userCaseTest,
                        );
                        debugPrint('处理后: $processedUserCase');
                        _analyzeTagStructure(processedUserCase);

                        debugPrint('---');

                        // 测试6: 智能标签闭合测试（用户真实案例）
                        final smartClosingTest =
                            '[quote][b][color=Red][size=6] XXXHD original works,XXXHD and XXXHD exclusive! Please do not upload outside here! [/quote]';
                        debugPrint('智能标签闭合测试:');
                        debugPrint('原始: $smartClosingTest');
                        final processedSmart = _fixBBCodeErrors(
                          smartClosingTest,
                        );
                        debugPrint('处理后: $processedSmart');
                        _analyzeTagStructure(processedSmart);

                        debugPrint('---');

                        // 测试7: 复杂嵌套标签测试
                        final complexTest =
                            '[quote] [b][color=#cc33ff][size=6]XXXHD独占发布，禁止转载！[/b] [/quote]';
                        debugPrint('复杂嵌套标签测试:');
                        debugPrint('原始: $complexTest');
                        final processedComplex = _fixBBCodeErrors(complexTest);
                        debugPrint('处理后: $processedComplex');
                        _analyzeTagStructure(processedComplex);

                        // 测试8: Size标签测试（倍数、px、百分比）
                        final sizeTest1 = '[size=2]这是2倍大小的文字[/size]';
                        final sizeTest2 = '[size=16]这是16px大小的文字[/size]';
                        final sizeTest3 = '[size=150]这是150%大小的文字[/size]';
                        final sizeTest4 = '[size=0.5]这是0.5倍大小的文字[/size]';
                        debugPrint('Size标签测试:');
                        debugPrint('倍数测试: $sizeTest1');
                        debugPrint('px测试: $sizeTest2');
                        debugPrint('百分比测试: $sizeTest3');
                        debugPrint('小数倍数测试: $sizeTest4');

                        // 测试9: Size标签嵌套测试
                        final sizeNestedTest =
                            '[size=3][b]粗体大字[/b][/size] 普通文字 [size=0.8][i]斜体小字[/i][/size]';
                        debugPrint('Size嵌套测试: $sizeNestedTest');

                        debugPrint('=== 测试完成 ===');
                      },
                      child: Text('测试BBCode', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        Container(
          // 添加边框来查看BBCodeText的实际占用空间
          decoration: kDebugMode
              ? BoxDecoration(border: Border.all(color: Colors.red, width: 1))
              : null,
          child: BBCodeText(data: processedContent, stylesheet: stylesheet),
        ),
        if (!_showImages && _imageUrls.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Theme.of(
                    context,
                  ).colorScheme.outline.withValues(alpha: 0.3),
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.image,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_imageUrls.length} 张图片已隐藏',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _showImages = true;
                        // 清除缓存，因为图片显示状态改变了
                        _cachedRawContent = null;
                        _cachedBBCodeWidget = null;
                      });
                    },
                    child: const Text('显示'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    // 这里只缓存渲染后的内容组件，不能缓存 State.widget 本身，
    // 否则下次命中缓存时会把整个 TorrentDetailPage 再次嵌进详情内容里。
    _cachedRawContent = cacheKey;
    _cachedBBCodeWidget = contentWidget;
    return contentWidget;
  }

  void _showFullScreenImageFromBytes(List<int> imageData) {
    if (imageData.isEmpty) {
      return;
    }

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (context) => FullScreenImageViewer.memory(
        imageData: Uint8List.fromList(imageData),
      ),
    );
  }

  /// 构建 HTML 原生渲染内容中的图片节点。
  Widget? _buildHtmlImage(dom.Element element) {
    if (element.localName != 'img') {
      return null;
    }

    final imageUrl = element.attributes['src']?.trim() ?? '';
    if (imageUrl.isEmpty) {
      return null;
    }

    final width = double.tryParse(element.attributes['width'] ?? '');
    final height = double.tryParse(element.attributes['height'] ?? '');
    final semanticsLabel =
        element.attributes['alt'] ?? element.attributes['title'];

    return CachedNetworkImage(
      imageUrl: imageUrl,
      siteConfig: widget.siteConfig,
      width: width,
      height: height,
      fit: BoxFit.contain,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) {
          return child;
        }
        return Container(
          width: width,
          height: height ?? 200,
          alignment: Alignment.center,
          child: const CircularProgressIndicator(),
        );
      },
      // 简介里的外链图经常失效；直接隐藏，避免冒出 alt 文本等噪音。
      errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
      imageBuilder: (context, imageData, image) {
        Widget built = image;
        if (semanticsLabel?.isNotEmpty == true) {
          built = Semantics(label: semanticsLabel, image: true, child: built);
        }
        return GestureDetector(
          onTap: () => _showFullScreenImageFromBytes(imageData),
          child: built,
        );
      },
    );
  }

  /// [移植适配-OHOS] 一键复制详情页链接到剪贴板。
  ///
  /// 鸿蒙上 HtmlWidget 渲染的正文链接点击不触发 onTapUrl，
  /// 因此在标题栏提供复制入口，直接复制详情页 URL。
  Future<void> _copyDetailLink() async {
    final url = _detail?.webviewUrl ?? widget.torrentItem.detailUrl ?? '';
    if (url.isEmpty) {
      NotificationHelper.showInfo(context, '暂无可用链接');
      return;
    }
    debugPrint(
      'PTM-DEBUG copyDetail: ${SensitiveDataRedactor.redact(url, maxLength: 200)}',
    );
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: url));
      debugPrint('PTM-DEBUG clipboard ok');
    } catch (e) {
      debugPrint('PTM-DEBUG 复制链接失败：$e');
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('链接已复制'), duration: const Duration(seconds: 2)),
      );
  }

  /// 详情页主体：有「种子信息」数据时拆成「详情 / 种子信息」两栏；
  /// 「种子信息」页只保留 副标题 / 基本信息 / 种子文件 / 同伴 四项。
  Widget _buildBodyWithDetailTabs(Widget detailBody) {
    final rows = _detail?.infoRows ?? const <TorrentInfoRow>[];
    if (_loading || _error != null || rows.isEmpty) return detailBody;
    // 「种子信息」页只展示这四项，其余站点属性（热度表 / 带宽 / 活力度 /
    // 活跃度 / 种子信息等）一律不显示。文件列表不同站点叫法不一，兼容几种写法。
    const visibleLabels = ['副标题', '基本信息', '种子文件', '同伴'];
    const labelAliases = <String, Set<String>>{
      '副标题': {'副标题'},
      '基本信息': {'基本信息'},
      '种子文件': {'种子文件', '文件', '文件列表'},
      '同伴': {'同伴'},
    };
    final visibleRows = <TorrentInfoRow>[];
    for (final label in visibleLabels) {
      final accepted = labelAliases[label]!;
      for (final row in rows) {
        if (accepted.contains(row.label)) {
          visibleRows.add(TorrentInfoRow(label: label, value: row.value));
          break;
        }
      }
    }
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: const TabBar(
              tabs: [
                Tab(text: '详情'),
                Tab(text: '种子信息'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                detailBody,
                SingleChildScrollView(
                  padding: const EdgeInsets.all(8),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (visibleRows.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text('暂无种子信息'),
                              )
                            else
                              for (
                                var i = 0;
                                i < visibleRows.length;
                                i++
                              ) ...[
                                if (i > 0) const Divider(height: 1),
                                _buildDetailSection(visibleRows[i]),
                              ],
                            const SizedBox(height: 8),
                          ],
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
  }

  /// 「种子信息」页里的一个字段块：标题 + 内容。
  Widget _buildDetailSection(TorrentInfoRow row) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            row.label,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            row.value,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  /// 渲染 U2 等 NexusPHP 详情页内嵌的 AniDB 信息块。
  ///
  /// 手机：海报在左、字段在右，窄屏自动收窄；
  /// 平板：加宽海报与标签列，声优/职员两列并排。
  Widget _buildAniDbCard(AniDbInfo info) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.movie_filter_outlined,
                  size: 20,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                const Text(
                  'AniDB 信息',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                if (info.animeId != null)
                  Text(
                    'a${info.animeId}',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (info.pageUrl != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.link, size: 18),
                    tooltip: '复制 AniDB 链接',
                    onPressed: () =>
                        _copyAniDbText(info.pageUrl!, 'AniDB 链接已复制'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 520;
                final fields = _buildAniDbFields(info, isWide);
                final posterUrl = info.posterUrl;
                if (posterUrl == null) return fields;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: isWide ? 132 : 96,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: _AniDbPoster(
                            urls: [
                              posterUrl,
                              if (info.animeId != null)
                                'https://cdn.anidb.net/images/main/${info.animeId}.jpg',
                            ],
                            siteConfig: widget.siteConfig,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: fields),
                  ],
                );
              },
            ),
            for (final section in info.creditSections) ...[
              const SizedBox(height: 14),
              _buildAniDbCredits(section),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAniDbFields(AniDbInfo info, bool isWide) {
    final scheme = Theme.of(context).colorScheme;
    final fields = info.allFields
        .where((field) => field.value.isNotEmpty || field.links.isNotEmpty)
        .toList();
    if (fields.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final field in fields)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: isWide ? 92 : 62,
                  child: Text(
                    field.label,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.3,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: field.links.isNotEmpty
                      ? Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final link in field.links)
                              _buildAniDbLinkChip(link),
                          ],
                        )
                      : Text(
                          field.value,
                          style: const TextStyle(fontSize: 13, height: 1.3),
                        ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildAniDbLinkChip(AniDbLink link) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: link.url == null
          ? null
          : () => _copyAniDbText(link.url!, '${link.text} 链接已复制'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          link.text,
          style: TextStyle(fontSize: 11.5, color: scheme.onSurface),
        ),
      ),
    );
  }

  Widget _buildAniDbCredits(AniDbSection section) {
    final scheme = Theme.of(context).colorScheme;
    final expanded = _expandedAniDbSections.contains(section.title);
    const collapsedLimit = 6;
    final visible = expanded
        ? section.credits
        : section.credits.take(collapsedLimit).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          section.title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 520;
            final columns = isWide ? 2 : 1;
            final itemWidth =
                (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final credit in visible)
                  SizedBox(
                    width: itemWidth,
                    child: isWide
                        ? Row(
                            children: [
                              Expanded(
                                child: Text(
                                  credit.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  credit.role,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          )
                        // 手机上人名和角色分两行，避免角色名被截断成半截。
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                credit.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              Text(
                                credit.role,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                  ),
              ],
            );
          },
        ),
        if (!expanded && section.credits.length > collapsedLimit)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 32),
              ),
              onPressed: () {
                setState(() {
                  _expandedAniDbSections.add(section.title);
                });
              },
              child: Text('展开全部（${section.credits.length}）'),
            ),
          ),
      ],
    );
  }

  Future<void> _copyAniDbText(String text, String message) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {}
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  String get _descriptionPlainText {
    final raw = (_detail?.descrHtml ?? _detail?.descr ?? '').toString();
    final text = raw
        .replaceAll(RegExp(r'<(script|style)[^>]*>.*?</\1>', dotAll: true), ' ')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    return text.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  }

  /// 粗略判断简介是否以英文为主。
  bool get _descriptionLooksEnglish {
    final text = _descriptionPlainText;
    if (text.isEmpty) return false;
    final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
    final cjk = RegExp(r'[\u4e00-\u9fff]').allMatches(text).length;
    return latin > 120 && latin > cjk * 2;
  }

  Widget _buildCollapsedDescription(String preview, bool englishByDefault) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            englishByDefault ? '简介以英文为主，已自动折叠' : '简介较长，已折叠',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          Text(
            preview,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget buildHtmlContent(String html) {
    return HtmlWidget(
      html,
      customWidgetBuilder: _buildHtmlImage,
      onTapUrl: (url) {
        // [移植适配-OHOS] 鸿蒙无法打开外部浏览器（launchBrowser 会失败），
        // 因此点击正文中的链接直接复制链接地址到剪贴板。
        debugPrint(
          'PTM-DEBUG onTapUrl: ${SensitiveDataRedactor.redact(url, maxLength: 200)}',
        );
        try {
          Clipboard.setData(ClipboardData(text: url));
          debugPrint('PTM-DEBUG clipboard ok');
        } catch (e) {
          debugPrint('PTM-DEBUG 复制链接失败：$e');
        }
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('链接已复制'),
              duration: const Duration(seconds: 2),
            ),
          );
        return true;
      },
      customStylesBuilder: (element) {
        // 可以根据需要自定义样式
        return null;
      },
    );
  }

  /// 打开站点原始详情页（应用内 WebView，仅手动触发）。
  void _openSitePage() {
    final url = _detail?.webviewUrl;
    if (url == null || url.isEmpty) {
      NotificationHelper.showInfo(context, '暂无可用链接');
      return;
    }
    AppLog.action('打开站点网页: ${widget.torrentItem.name}');
    Navigator.of(context).push(
      DetailPageRoute(
        builder: (pageContext) => Scaffold(
          appBar: buildAccentAppBar(
            pageContext,
            title: Text(
              widget.torrentItem.name,
              style: const TextStyle(fontSize: 16),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.link),
                tooltip: '复制链接',
                onPressed: _copyDetailLink,
              ),
            ],
          ),
          body: buildWebViewContent(url),
        ),
      ),
    );
  }

  /// 详情页右下角「操作」气泡菜单：点开后从 FAB 向左铺开一行气泡按钮。
  ///
  /// 相比底部弹层，气泡不遮挡正文、手指不用下移，且能一眼看到全部动作。
  /// 气泡按站点能力动态生成，顺序固定：下载 / 收藏 / 评论 / 网页。
  List<Widget> _buildActionBubbles() {
    final scheme = Theme.of(context).colorScheme;
    final canOpenSitePage = _detail?.webviewUrl != null;

    Widget bubble({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool primary = false,
      bool active = false,
    }) {
      final Color bg = primary
          ? scheme.primary
          : active
          ? scheme.primaryContainer
          : scheme.surfaceContainerHigh;
      final Color fg = primary
          ? scheme.onPrimary
          : active
          ? scheme.onPrimaryContainer
          : scheme.onSurface;
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Tooltip(
          message: label,
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
            onTap: () {
              _closeActions();
              onTap();
            },
              child: SizedBox(
                width: 48,
                height: 48,
                child: Icon(icon, size: 22, color: fg),
              ),
            ),
          ),
        ),
      );
    }

    return <Widget>[
      bubble(
        icon: Icons.download_outlined,
        label: '下载',
        primary: true,
        onTap: _onDownload,
      ),
      if (widget.siteFeatures.supportCollection)
        bubble(
          icon: _isCollected ? Icons.favorite : Icons.favorite_border,
          label: _isCollected ? '已收藏' : '收藏',
          active: _isCollected,
          onTap: _onToggleCollection,
        ),
      if (widget.siteFeatures.supportCommentDetail)
        bubble(icon: Icons.comment_outlined, label: '评论', onTap: _openComments),
      if (canOpenSitePage)
        bubble(icon: Icons.travel_explore, label: '网页', onTap: _openSitePage),
    ];
  }

  /// 正文状态键：只有状态真正变化才触发 AnimatedSwitcher 过渡。
  String get _bodyStateKey {
    if (_loading) return 'loading';
    if (_error != null) return 'error';
    return 'content';
  }

  /// 加载中的骨架屏：版式与真实内容一致（信息卡 + 正文卡），
  /// 避免「空屏 + 突然出现内容」造成的跳变与闪烁。
  Widget _buildDetailSkeleton() {
    final scheme = Theme.of(context).colorScheme;
    Widget bar(double widthFactor, {double height = 10}) {
      return FractionallySizedBox(
        widthFactor: widthFactor,
        alignment: Alignment.centerLeft,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      );
    }

    // 版式对齐真实内容：padding 4 + 居中 + maxWidth 900；卡片必须撑满宽度，
    // 否则 Card 会被最宽的那根灰条拉出不同宽度，两张卡右边缘对不齐（错位）。
    return SingleChildScrollView(
      key: const ValueKey('detail-skeleton'),
      padding: const EdgeInsets.all(4),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bar(0.42, height: 14),
                        const SizedBox(height: 16),
                        bar(0.95),
                        const SizedBox(height: 10),
                        bar(0.88),
                        const SizedBox(height: 10),
                        bar(0.66),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bar(0.3, height: 12),
                        const SizedBox(height: 14),
                        bar(0.92),
                        const SizedBox(height: 10),
                        bar(0.8),
                        const SizedBox(height: 10),
                        bar(0.86),
                        const SizedBox(height: 10),
                        bar(0.7),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 正文只做重绘隔离，不再承载遮罩：气泡已经移到 Overlay 图层。
  Widget _isolateBody(Widget child) {
    return RepaintBoundary(child: child);
  }

  void _toggleActions() {
    if (_actionsOpen) {
      _closeActions();
    } else {
      _openActionsOverlay();
    }
  }

  /// 把气泡插到根 Overlay 上，位置跟随 FAB（从其正上方向上铺开）。
  void _openActionsOverlay() {
    _removeActionsOverlay();
    final epoch = _actionsEpoch;
    setState(() => _actionsOpen = true);
    // 需要等这一帧布局完成，才能拿到 FAB 的全局位置。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 快速连点（开→关→开）时旧回调必须作废，否则会插入第二个图层。
      if (!mounted || epoch != _actionsEpoch || !_actionsOpen) return;
      final fabBox = _fabKey.currentContext?.findRenderObject() as RenderBox?;
      if (fabBox == null || !fabBox.hasSize) {
        setState(() => _actionsOpen = false);
        return;
      }
      final overlay = Overlay.of(context, rootOverlay: true);

      _actionsOverlay = OverlayEntry(
        builder: (overlayContext) {
          // 位置每次重建都重新算：旋转、分屏、输入法弹出后气泡仍贴着 FAB。
          final box =
              _fabKey.currentContext?.findRenderObject() as RenderBox?;
          if (box == null || !box.hasSize) return const SizedBox.shrink();
          final origin = box.localToGlobal(Offset.zero);
          final fabSize = box.size;
          final screenSize = MediaQuery.sizeOf(overlayContext);
          final screenWidth = screenSize.width;
          final screenHeight = screenSize.height;
          // 气泡列固定 48 宽，居中对齐到 FAB，右边缘相对屏幕的偏移。
          const bubbleSize = 48.0;
          final columnRight = origin.dx + (fabSize.width + bubbleSize) / 2;

          return Stack(
            children: [
              // 点空白处收起：纯手势，不上色。
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeActions,
                ),
              ),
              Positioned(
                // 气泡从 FAB 正上方向上铺开：竖向居中于 FAB，底部贴着 FAB 顶部。
                right: screenWidth - columnRight,
                bottom: screenHeight - origin.dy + 8,
                child: ConstrainedBox(
                  // 限制在 FAB 上方可用高度内滚动，避免顶到状态栏或溢出。
                  constraints: BoxConstraints(
                    maxHeight: origin.dy > 8 ? origin.dy - 8 : 0.0,
                  ),
                  child: _BubbleMenuAppear(
                    opacity: _actionsOpacity,
                    scale: _actionsScale,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      reverse: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        // 纵向反向：download 在最下方贴近 FAB，其余依次向上。
                        verticalDirection: VerticalDirection.up,
                        children: _buildActionBubbles(),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
      overlay.insert(_actionsOverlay!);
      // 图层插入后再启动动画，确保第一帧从 scale/opacity 起点开始。
      if (AppMotion.reduceMotion(context)) {
        _actionsAnim.value = 1;
      } else {
        _actionsAnim.forward(from: 0);
      }
    });
  }

  /// 关闭气泡：先播放退场动画，结束后再移除 Overlay 图层。
  ///
  /// 退场期间重复调用直接返回，避免快速连点把动画瞬间切断；
  /// 若期间又重新打开，代数会变化，旧回调不会误删新图层。
  Future<void> _closeActions() async {
    if (!_actionsOpen) return;
    final epoch = _actionsEpoch;
    setState(() => _actionsOpen = false);

    if (AppMotion.reduceMotion(context)) {
      _removeActionsOverlay();
      return;
    }
    try {
      await _actionsAnim.reverse().orCancel;
    } on TickerCanceled {
      // 动画被新的 forward 打断（快速重新打开），交给新的开合流程。
      return;
    }
    if (!mounted || epoch != _actionsEpoch || _actionsOpen) return;
    _removeActionsOverlay();
  }

  void _removeActionsOverlay() {
    // 代数自增即让排队中的 postFrame 回调和退场回调失效。
    _actionsEpoch++;
    _actionsOverlay?.remove();
    _actionsOverlay = null;
    _actionsAnim.stop();
  }

  /// 站点没有可原生渲染的简介时的占位。
  ///
  /// 以前这里会直接把站点详情页塞进内嵌 WebView——从列表点进来后整页变成
  /// 站点网页，观感等同「跳去浏览器」。现在不再自动加载网页：详情页只展示
  /// 本地解析出的种子信息，需要看原页面由用户自己点右下角按钮。
  Widget _buildNoInlineDetailFallback() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outline.withValues(alpha: 0.3)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.article_outlined, size: 44, color: scheme.primary),
            const SizedBox(height: 14),
            Text('本站点未提供内联简介', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '简介只在站点网页里，这里不再自动加载。可切到「种子信息」查看已解析的属性，'
              '或复制链接到外部浏览器查看原始页面。',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _copyDetailLink,
              icon: const Icon(Icons.link),
              label: const Text('复制详情链接'),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildWebViewContent(String webviewUrl) {
    // 检查是否为Android平台
    if (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      // 非Android平台显示按钮打开系统浏览器
      return Center(
        child: Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Theme.of(
                context,
              ).colorScheme.outline.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.open_in_browser,
                size: 48,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text('种子详情页面', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                '当前平台无法唤起系统浏览器，请复制链接地址',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () async {
                  // [移植适配-OHOS] 鸿蒙无法唤起外部浏览器（launchBrowser 失败），
                  // 改为点击直接复制详情页链接到剪贴板。
                  debugPrint(
                    'PTM-DEBUG copyBtn: ${SensitiveDataRedactor.redact(webviewUrl, maxLength: 200)}',
                  );
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await Clipboard.setData(ClipboardData(text: webviewUrl));
                    debugPrint('PTM-DEBUG clipboard ok');
                  } catch (e) {
                    debugPrint('PTM-DEBUG 复制链接失败：$e');
                  }
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text('链接已复制'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                },
                icon: const Icon(Icons.copy),
                label: const Text('复制链接'),
              ),
            ],
          ),
        ),
      );
    }

    // Android平台显示内嵌WebView
    return Column(
      children: [
        // WebView加载状态指示器
        if (_webViewLoading)
          Container(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Text('正在加载网页...'),
              ],
            ),
          ),

        // WebView错误显示
        if (_webViewError != null)
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '网页加载失败',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _webViewError!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _webViewError = null;
                          _webViewLoading = true;
                        });
                        _webViewController?.reload();
                      },
                      child: Text('重试'),
                    ),
                  ],
                ),
              ],
            ),
          ),

        // WebView容器
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              // 先铺底色：鸿蒙上 platform view 首帧上屏前是透明的，
              // 露出下层会看到一帧闪烁。
              color: Theme.of(context).colorScheme.surface,
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.outline.withValues(alpha: 0.3),
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: InAppWebView(
                  initialUrlRequest: URLRequest(
                    url: WebUri(webviewUrl),
                    headers:
                        widget.siteConfig?.cookie != null &&
                            widget.siteConfig!.cookie!.isNotEmpty
                        ? {'Cookie': widget.siteConfig!.cookie!}
                        : null,
                  ),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    domStorageEnabled: true,
                    allowsInlineMediaPlayback: true,
                    mediaPlaybackRequiresUserGesture: false,
                    useOnDownloadStart: true,
                    useShouldOverrideUrlLoading: true,
                    forceDark: Theme.of(context).brightness == Brightness.dark
                        ? ForceDark.ON
                        : ForceDark.OFF,
                    algorithmicDarkeningAllowed:
                        Theme.of(context).brightness == Brightness.dark,
                  ),
                  onWebViewCreated: (controller) async {
                    if (!mounted) return;
                    _webViewController = controller;

                    if (widget.siteConfig?.cookie != null &&
                        widget.siteConfig!.cookie!.isNotEmpty) {
                      final cookieManager = CookieManager.instance();
                      final baseUrl = widget.siteConfig!.baseUrl;
                      final baseUri = Uri.parse(baseUrl);
                      final cookiePairs = widget.siteConfig!.cookie!.split(';');
                      for (final pair in cookiePairs) {
                        // 按第一个 '=' 切分：JWT 等 Cookie 值里含 '='，
                        // 用 split('=') + length==2 会把这些 Cookie 整条丢掉。
                        final separator = pair.indexOf('=');
                        if (separator <= 0) continue;
                        final name = pair.substring(0, separator).trim();
                        final value = pair.substring(separator + 1).trim();
                        if (name.isEmpty) continue;
                        await cookieManager.setCookie(
                          url: WebUri(baseUrl),
                          name: name,
                          value: value,
                          domain: baseUri.host,
                          isHttpOnly: true,
                        );
                      }
                    }
                  },
                  onLoadStart: (controller, url) {
                    if (!mounted) return;
                    setState(() {
                      _webViewLoading = true;
                      _webViewError = null;
                    });
                  },
                  onLoadStop: (controller, url) {
                    if (!mounted) return;
                    setState(() {
                      _webViewLoading = false;
                      _webViewRetry = 0;
                    });
                  },
                  onProgressChanged: (controller, progress) {
                    // 可以在这里显示加载进度
                  },
                  onReceivedError: (controller, request, error) {
                    if (!mounted) return;
                    debugPrint(
                      'WebView错误: ${error.description}, '
                      'URL: ${SensitiveDataRedactor.redact(request.url.toString(), maxLength: 200)}, '
                      'isForMainFrame: ${request.isForMainFrame}',
                    );
                    // 只有主页面加载错误才显示错误信息，子资源错误忽略
                    if (request.isForMainFrame == true) {
                      // 连接被拒等错误常常是瞬时抖动：先自动重试一次再报错。
                      if (_webViewRetry < 1) {
                        _webViewRetry += 1;
                        setState(() {
                          _webViewLoading = true;
                          _webViewError = null;
                        });
                        Future.delayed(const Duration(milliseconds: 900), () {
                          if (mounted) _webViewController?.reload();
                        });
                        return;
                      }
                      setState(() {
                        _webViewLoading = false;
                        _webViewError = '加载错误: ${error.description}';
                      });
                    } else {
                      // 子资源加载失败，只打印日志，不影响页面显示
                      debugPrint(
                        '子资源加载失败，忽略: '
                        '${SensitiveDataRedactor.redact(request.url.toString(), maxLength: 200)}',
                      );
                    }
                  },
                  shouldOverrideUrlLoading: (controller, navigationAction) async {
                    final url = navigationAction.request.url.toString();

                    // 如果是下载链接，使用系统浏览器打开
                    if (url.contains('download') || url.contains('.torrent')) {
                      // 可以在这里处理下载逻辑
                      return NavigationActionPolicy.CANCEL;
                    }

                    return NavigationActionPolicy.ALLOW;
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCommentsSection() {
    if (_commentsLoading) {
      return const Padding(
        padding: EdgeInsets.all(4.0),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_commentsError != null) {
      return Padding(
        padding: EdgeInsets.all(4.0),
        child: Center(
          child: Column(
            children: [
              Text(
                '加载评论失败: $_commentsError',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              ElevatedButton(onPressed: _loadComments, child: const Text('重试')),
            ],
          ),
        ),
      );
    }

    if (_comments == null || _comments!.comments.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(4.0),
        child: Center(child: Text('暂无评论')),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _comments!.comments.length,
      separatorBuilder: (context, index) => const Divider(),
      itemBuilder: (context, index) {
        final comment = _comments!.comments[index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 4.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.primaryContainer,
                    child: Text(
                      comment.author.isNotEmpty
                          ? comment.author[0].toUpperCase()
                          : '?',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          comment.author,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          DateFormat(
                            'yyyy-MM-dd HH:mm',
                          ).format(comment.createdDate),
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '#${_comments!.total - index}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.outline,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              buildBBCodeContent(comment.text),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCommentsCard() {
    return Card(
      key: _commentsKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                const Icon(Icons.comment, color: Colors.green),
                const SizedBox(width: 8),
                Text(
                  '用户评论 (${_comments?.total ?? widget.torrentItem.comments})',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          _buildCommentsSection(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final descText = _descriptionPlainText;
    final descLong = descText.length > 240;
    final descCollapsedByDefault = descLong && _descriptionLooksEnglish;
    final descExpanded = _descExpandedOverride ?? !descCollapsedByDefault;
    final descPreview = descText.length > 140
        ? '${descText.substring(0, 140)}…'
        : descText;
    final descToggle = descLong
        ? TextButton.icon(
            onPressed: () =>
                setState(() => _descExpandedOverride = !descExpanded),
            icon: Icon(
              descExpanded ? Icons.unfold_less : Icons.unfold_more,
              size: 18,
            ),
            label: Text(descExpanded ? '收起' : '展开'),
          )
        : null;
    return PopScope(
      // iOS 原生侧滑需要允许路由直接退出；其他平台保留网页历史返回。
      canPop: Theme.of(context).platform == TargetPlatform.iOS,
      onPopInvokedWithResult: (bool didPop, dynamic result) async {
        if (didPop) return;

        if (_webViewController != null) {
          try {
            final canGoBack = await _webViewController!.canGoBack();
            if (canGoBack) {
              await _webViewController!.goBack();
              return;
            }
          } catch (_) {}
          await _disposeWebView();
        }

        if (context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: buildAccentAppBar(
          context,
          title: Builder(
            builder: (context) {
              final isLargeScreen = ScreenUtils.isLargeScreen(context);
              final maxLines = isLargeScreen ? 1 : 2;
              return Text(
                widget.torrentItem.name,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, height: 1.35),
                strutStyle: const StrutStyle(
                  forceStrutHeight: true,
                  height: 1.35,
                  leading: 0.15,
                ),
              );
            },
          ),
          toolbarHeight: ScreenUtils.isLargeScreen(context)
              ? kToolbarHeight
              : 72,
          actions: [
            // [移植适配-OHOS] 一键复制详情页链接（不依赖 HtmlWidget 链接点击）
            IconButton(
              icon: const Icon(Icons.link),
              tooltip: '复制链接',
              onPressed: _copyDetailLink,
            ),
          ],
        ),
        body: _isolateBody(
          // 状态切换（加载中 → 内容 / 错误）用淡入淡出过渡。原来是硬切：
          // 骨架/spinner 的整棵子树被直接换成 TabBarView，第一帧重绘看起来
          // 就是「闪一下」。key 不变时不触发切换动画，避免评论等后续
          // setState 反复闪。
          AnimatedSwitcher(
            duration: AppMotion.scaledDuration(
              context,
              AppMotion.crossfadeDuration,
            ),
            switchInCurve: AppMotion.crossfadeInCurve,
            switchOutCurve: AppMotion.crossfadeOutCurve,
            // 让新旧状态都铺满正文区域：交叉淡化期间尺寸一致，不会因为
            // 骨架/错误页高度不同而产生布局跳动。
            layoutBuilder: (currentChild, previousChildren) => Stack(
              fit: StackFit.expand,
              children: [...previousChildren, ?currentChild],
            ),
            child: KeyedSubtree(
              key: ValueKey(_bodyStateKey),
              child: _buildBodyWithDetailTabs(
          _loading
              ? _buildDetailSkeleton()
              : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error, size: 64, color: Colors.red),
                      const SizedBox(height: 16),
                      Text('加载失败: $_error'),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _loadDetail,
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                )
              : _detail?.descrHtml != null && _detail!.descrHtml!.isNotEmpty
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(4),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_detail?.aniDbInfo is AniDbInfo) ...[
                            _buildAniDbCard(_detail!.aniDbInfo as AniDbInfo),
                            const SizedBox(height: 12),
                          ],
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.info,
                                        color: Colors.blue,
                                      ),
                                      const SizedBox(width: 8),
                                      const Text(
                                        '种子详情',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const Spacer(),
                                      ?descToggle,
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  if (descExpanded)
                                    buildHtmlContent(_detail!.descrHtml!)
                                  else
                                    _buildCollapsedDescription(
                                      descPreview,
                                      descCollapsedByDefault,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (_shouldShowInlineCommentsSection) ...[
                            const SizedBox(height: 16),
                            _buildCommentsCard(),
                          ],
                          // 底部留白，防止被FAB遮挡
                          const SizedBox(height: 80),
                        ],
                      ),
                    ),
                  ),
                )
              : _detail?.descr != null && _detail!.descr.toString().isNotEmpty
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(4),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_detail?.aniDbInfo is AniDbInfo) ...[
                            _buildAniDbCard(_detail!.aniDbInfo as AniDbInfo),
                            const SizedBox(height: 12),
                          ],
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.info,
                                        color: Colors.blue,
                                      ),
                                      const SizedBox(width: 8),
                                      const Text(
                                        '种子详情',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const Spacer(),
                                      ?descToggle,
                                      if (!_showImages)
                                        TextButton.icon(
                                          onPressed: () {
                                            setState(() {
                                              _showImages = true;
                                            });
                                          },
                                          icon: const Icon(Icons.image),
                                          label: const Text('显示图片'),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  if (descExpanded)
                                    buildBBCodeContent(
                                      _detail?.descr?.toString() ?? '暂无描述',
                                    )
                                  else
                                    _buildCollapsedDescription(
                                      descPreview,
                                      descCollapsedByDefault,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (_shouldShowInlineCommentsSection) ...[
                            const SizedBox(height: 16),
                            _buildCommentsCard(),
                          ],
                          // 底部留白，防止被FAB遮挡
                          const SizedBox(height: 160),
                        ],
                      ),
                    ),
                  ),
                )
              : _detail?.aniDbInfo is AniDbInfo
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(4),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildAniDbCard(_detail!.aniDbInfo as AniDbInfo),
                          const SizedBox(height: 80),
                        ],
                      ),
                    ),
                  ),
                )
              : _detail?.webviewUrl != null
              ? _buildNoInlineDetailFallback()
              : const Center(child: Text('暂无详情')),
          ),
            ),
          ),
        ),
        floatingActionButton: Builder(
          builder: (context) {
            // 气泡不再挂在 FAB 旁边：开合会重建正文。改成点按钮后在 Overlay
            // 图层上按 FAB 位置铺开（见 _openActionsOverlay），正文零重建。
            return FloatingActionButton(
              key: _fabKey,
              heroTag: 'detail-actions',
              onPressed: _toggleActions,
              tooltip: _actionsOpen ? '收起操作' : '操作',
              child: Icon(_actionsOpen ? Icons.close : Icons.more_horiz),
            );
          },
        ),
      ),
    );
  }
}

/// AniDB 海报：优先用站点内嵌图，失败后回退到 AniDB 官方 CDN。
class _AniDbPoster extends StatefulWidget {
  final List<String> urls;
  final SiteConfig? siteConfig;

  const _AniDbPoster({required this.urls, this.siteConfig});

  @override
  State<_AniDbPoster> createState() => _AniDbPosterState();
}

class _AniDbPosterState extends State<_AniDbPoster> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls.where((url) => url.isNotEmpty).toList();
    if (urls.isEmpty) return const SizedBox.shrink();
    final index = _index.clamp(0, urls.length - 1);
    return CachedNetworkImage(
      imageUrl: urls[index],
      siteConfig: widget.siteConfig,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) {
        if (index + 1 < urls.length) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _index < urls.length - 1) {
              setState(() => _index += 1);
            }
          });
        }
        return const SizedBox.shrink();
      },
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
    );
  }
}

/// 气泡菜单的淡入 + 缩放，仅作用在 Overlay 图层，不触碰正文。
///
/// 动画由详情页的 [AnimationController] 驱动：进场/退场共用同一组曲线，
/// 快速开合时不会出现多个动画实例叠加。
class _BubbleMenuAppear extends StatelessWidget {
  const _BubbleMenuAppear({
    required this.opacity,
    required this.scale,
    required this.child,
  });

  final Animation<double> opacity;
  final Animation<double> scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: opacity,
      child: ScaleTransition(
        scale: scale,
        alignment: AppMotion.bubbleScaleOrigin,
        child: child,
      ),
    );
  }
}
