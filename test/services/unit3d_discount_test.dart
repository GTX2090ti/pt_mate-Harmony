import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/unit3d_adapter.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.payload);

  final Map<String, dynamic> payload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _payload(List<Map<String, dynamic>> attributes) => {
  'data': [
    for (final item in attributes) {'id': 1, 'attributes': item},
  ],
  'meta': {'total': attributes.length, 'last_page': 1},
};

void main() {
  group('Unit3dAdapter 促销字段', () {
    late Unit3dAdapter adapter;

    setUp(() async {
      adapter = Unit3dAdapter();
      await adapter.init(
        const SiteConfig(
          id: 'unit3d',
          name: 'Unit3D',
          baseUrl: 'https://unit3d.example',
          siteType: SiteType.unit3d,
          apiKey: 'key',
        ),
      );
    });

    Future<DiscountType> discountOf(Map<String, dynamic> attributes) async {
      adapter.setHttpClientAdapterForTesting(_FakeAdapter(_payload([attributes])));
      final result = await adapter.searchTorrents();
      return result.items.single.discount;
    }

    test('freeleech 是下载免费', () async {
      expect(await discountOf({'name': 'a', 'freeleech': true}),
          DiscountType.free);
    });

    test('doubleup 只是双倍上传，下载不免费', () async {
      // UNIT3D 的 doubleup 仅指 2 倍上传，下载量照常计算；
      // 映射成 2xFREE 会让免费中心和「只看下载免费」误收。
      expect(await discountOf({'name': 'a', 'doubleup': true}),
          DiscountType.twoXUpload);
    });

    test('freeleech 与 doubleup 同时成立才是 2xFREE', () async {
      expect(
        await discountOf({'name': 'a', 'freeleech': true, 'doubleup': true}),
        DiscountType.twoXFree,
      );
    });

    test('freeleech_type 的 Double Up 同样只算双倍上传', () async {
      expect(
        await discountOf({'name': 'a', 'freeleech_type': 'Double Up'}),
        DiscountType.twoXUpload,
      );
    });
  });
}
