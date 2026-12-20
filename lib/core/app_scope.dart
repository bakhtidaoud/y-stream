import 'package:material_ui/material_ui.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../controllers/local_music_controller.dart';
import '../controllers/network_controller.dart';
import '../services/auth_service.dart';
import '../services/browse_cache.dart';
import '../services/download_service.dart';
import '../services/innertube_api_service.dart';
import '../services/media_session_controller.dart';
import '../services/search_service.dart';
import '../services/settings_service.dart';
import '../services/stream_extractor_service.dart';
import '../services/youtube_session_client.dart';
import 'getx.dart';
import 'mini_player_route.dart';

class YStreamServices {
  YStreamServices()
    : http = SessionYoutubeClient(),
      auth = AuthService(),
      settings = SettingsService(),
      cache = BrowseCache() {
    youtube = YoutubeExplode(httpClient: http);
    innertube = InnertubeApiService(
      () => auth.snapshot,
      youtube: youtube,
      language: () => settings.languageCode,
    );
    auth.attachProfileLoader(innertube.fetchUserProfile);
    streams = StreamExtractorService(
      youtube,
      http,
      () => auth.snapshot.cookieHeader,
    );
    search = SearchService(youtube, innertube: innertube);
    media = MediaSessionController(streams: streams, settings: settings);
    downloads = DownloadService(settings, cache);
    network = NetworkController();
    localMusic = LocalMusicController(settings);
    Get.put<AuthService>(auth, permanent: true);
    Get.put<SettingsService>(settings, permanent: true);
    Get.put<DownloadService>(downloads, permanent: true);
    Get.put<MediaSessionController>(media, permanent: true);
    Get.put<NetworkController>(network, permanent: true);
    Get.put<LocalMusicController>(localMusic, permanent: true);
  }

  final SessionYoutubeClient http;
  late final YoutubeExplode youtube;
  final AuthService auth;
  final SettingsService settings;
  final BrowseCache cache;
  late final InnertubeApiService innertube;
  late final StreamExtractorService streams;
  late final SearchService search;
  late final MediaSessionController media;
  late final DownloadService downloads;
  late final NetworkController network;
  late final LocalMusicController localMusic;
  final RouteObserver<ModalRoute<void>> routeObserver =
      RouteObserver<ModalRoute<void>>();
  final MiniPlayerRoute miniPlayerRoute = MiniPlayerRoute();

  Future<void> dispose() async {
    await media.disposePlayer();
    await downloads.disposeService();
    youtube.close();
    innertube.close();
    search.close();
    await Get.deleteAll(force: true);
  }
}

class YStreamScope extends InheritedWidget {
  const YStreamScope({super.key, required this.services, required super.child});

  final YStreamServices services;

  static YStreamServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<YStreamScope>();
    assert(scope != null, 'YStreamScope is missing above this widget');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(YStreamScope oldWidget) =>
      !identical(services, oldWidget.services);
}
