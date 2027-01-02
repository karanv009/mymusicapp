import 'dart:io';
import 'dart:convert';

Future<String> requestPlan(
  Uri url,
  String token,
  Map<String, String> data,
) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final req = await client.postUrl(url);
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    req.headers.set('Authorization', 'Bearer $token');
    req.add(utf8.encode(jsonEncode(data)));
    final res = await req.close().timeout(const Duration(seconds: 14));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    return await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 4));
  } finally {
    client.close(force: true);
  }
}
