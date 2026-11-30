import 'package:almighty_amp/audio/online_sources/onlineSource.dart';
import 'package:almighty_amp/audio/online_sources/onlineTrack.dart';
import 'package:almighty_amp/audio/online_sources/sourceResolver.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class YoutubeSource extends OnlineSource {
  @override
  bool get hasSuggestions => false;

  @override
  String get name => "Youtube";

  @override
  Future<List<OnlineTrack>> getSearchResults(String query) async {
    var yt = YoutubeExplode();

    try {
      var results = await yt.search.search(query);
      var songs = <OnlineTrack>[];

      for (var result in results) {
        songs.add(OnlineTrack(
            artist: result.author,
            title: result.title,
            hasUrl: false,
            id: result.id.value,
            detailsUrl: result.url,
            thumbnailUrl: result.thumbnails.standardResUrl));
      }

      return songs;
    } finally {
      yt.close();
    }
  }

  @override
  Future<List<String>> getSuggestions(String query) async {
    return [];
  }

  @override
  Future<String> getTrackUri(OnlineTrack track) async {
    return "yt:${track.id}";
  }

  @override
  Future<String> getPreviewUrl(OnlineTrack track) async {
    var urlCache = SourceResolver.getFromCache(track.id);
    if (urlCache != null) return urlCache;

    return getYoutubeUrlFromId(track.id);
  }

  static Future<String> getYoutubeUrlFromId(String id) async {
    var yt = YoutubeExplode();

    try {
      var manifest = await yt.videos.streamsClient.getManifest(id);
      var stream = getHighestBitrateMP4(manifest);
      var url = stream.url.toString();
      SourceResolver.addToCache(id, url);
      return url;
    } finally {
      yt.close();
    }
  }

  static  AudioOnlyStreamInfo getHighestBitrateMP4(StreamManifest manifest) {
    AudioOnlyStreamInfo? stream;

    for (var s in manifest.audioOnly) {
      if (stream == null || (s.codec.mimeType == "audio/mp4" && s.size.totalBytes > stream.size.totalBytes)) {
        stream = s;
      }
    }
    return stream ?? manifest.audioOnly.withHighestBitrate();
  }
}
