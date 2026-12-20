import 'package:flutter_test/flutter_test.dart';
import 'package:y_stream/core/youtube_link.dart';

void main() {
  test('reads video ids from shared YouTube links', () {
    expect(
      parseSharedYoutube('https://youtu.be/dQw4w9wgGcQ')?.videoId,
      'dQw4w9wgGcQ',
    );
    expect(
      parseSharedYoutube(
        'Watch this https://www.youtube.com/watch?v=dQw4w9wgGcQ&feature=share',
      )?.videoId,
      'dQw4w9wgGcQ',
    );
    expect(
      parseSharedYoutube('https://youtube.com/shorts/dQw4w9wgGcQ')?.videoId,
      'dQw4w9wgGcQ',
    );
    expect(
      parseSharedYoutube(
        'https://www.youtube.com/playlist?list=PLabc123',
      )?.playlistId,
      'PLabc123',
    );
    expect(parseSharedYoutube('hello from another app'), isNull);
  });
}
