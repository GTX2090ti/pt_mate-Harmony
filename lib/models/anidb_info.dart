/// AniDB 动画信息。
///
/// U2 等 NexusPHP 站点会在种子详情页嵌入一段 AniDB 信息块
/// （海报 + 基本资料 + 主役声优 + 主要职员），这里把它解析成结构化数据，
/// 由详情页渲染成独立的「AniDB 信息」卡片。
library;

class AniDbLink {
  final String text;
  final String? url;

  const AniDbLink({required this.text, this.url});
}

class AniDbField {
  final String label;
  final String value;
  final List<AniDbLink> links;

  const AniDbField({
    required this.label,
    required this.value,
    this.links = const [],
  });
}

class AniDbCredit {
  /// 人名（声优 / 职员）
  final String name;

  /// 角色名或职务
  final String role;

  const AniDbCredit({required this.name, required this.role});
}

class AniDbSection {
  final String title;
  final List<AniDbField> fields;
  final List<AniDbCredit> credits;

  const AniDbSection({
    required this.title,
    this.fields = const [],
    this.credits = const [],
  });

  bool get isEmpty => fields.isEmpty && credits.isEmpty;
}

class AniDbInfo {
  final String? animeId;
  final String? pageUrl;
  final String? posterUrl;
  final List<AniDbSection> sections;

  const AniDbInfo({
    this.animeId,
    this.pageUrl,
    this.posterUrl,
    this.sections = const [],
  });

  bool get isEmpty => sections.isEmpty && posterUrl == null;

  /// 全部分区里的字段（用于在手机上把基础资料平铺展示）。
  List<AniDbField> get allFields =>
      sections.expand((section) => section.fields).toList(growable: false);

  /// 声优 / 职员分区。
  List<AniDbSection> get creditSections =>
      sections.where((section) => section.credits.isNotEmpty).toList();
}