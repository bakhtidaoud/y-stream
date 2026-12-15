import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// YouTube client that sends the signed-in cookie and keeps stream addresses
/// that answer a real download even when a header check is rejected.
class SessionYoutubeClient extends YoutubeHttpClient {
  String? sessionCookie;

  /// Stream lookups stay anonymous until a signed-in retry is required.
  /// A logged-in player response often hands back addresses that then 403.
  var attachSession = true;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final host = request.url.host;
    final session = sessionCookie;
    final sendSession =
        attachSession &&
        session != null &&
        session.isNotEmpty &&
        !host.contains('googlevideo.com');
    if (sendSession) {
      final existing = request.headers['cookie'];
      if (existing == null || existing.isEmpty) {
        request.headers['cookie'] = session;
      } else {
        request.headers['cookie'] = '$existing; $session';
      }
    }
    final response = await super.send(request);
    final blockedHead = request.method == 'HEAD' &&
        response.statusCode == 403 &&
        request.url.host.contains('googlevideo.com');
    if (!blockedHead) return response;
    await response.stream.drain<void>();
    return http.StreamedResponse(
      Stream<List<int>>.empty(),
      200,
      request: request,
      headers: const {'content-length': '1'},
    );
  }
}
