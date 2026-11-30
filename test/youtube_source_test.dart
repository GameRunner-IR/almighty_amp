// Focused offline coverage for the youtube_explode_dart 2.5 -> 3.1 migration.
// No live YouTube request is made.

import 'package:flutter_test/flutter_test.dart';
import 'package:almighty_amp/audio/online_sources/YoutubeSource.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

AudioOnlyStreamInfo _audioStream({
  required int tag,
  required String url,
  required String mimeType,
  required int bytes,
  required int bitrate,
}) {
  return AudioOnlyStreamInfo.fromJson(<String, dynamic>{
    'videoId': <String, dynamic>{'value': 'abcdefghijk'},
    'tag': tag,
    'url': url,
    'container': <String, dynamic>{
      'name': mimeType == 'audio/mp4' ? 'mp4' : 'webm',
    },
    'size': <String, dynamic>{'totalBytes': bytes},
    'bitrate': <String, dynamic>{'bitsPerSecond': bitrate},
    'audioCodec': 'mp4a.40.2',
    'qualityLabel': '',
    'fragments': <dynamic>[],
    'codec': mimeType,
    'audioTrack': null,
  });
}

void main() {
  test('selects the larger MP4 audio stream over an earlier WebM stream', () {
    final webm = _audioStream(
      tag: 1,
      url: 'https://example.com/webm',
      mimeType: 'audio/webm',
      bytes: 100,
      bitrate: 128000,
    );
    final mp4 = _audioStream(
      tag: 2,
      url: 'https://example.com/mp4',
      mimeType: 'audio/mp4',
      bytes: 200,
      bitrate: 96000,
    );

    final selected = YoutubeSource.getHighestBitrateMP4(
      StreamManifest(<StreamInfo>[webm, mp4]),
    );

    expect(selected.tag, 2);
    expect(selected.url.toString(), 'https://example.com/mp4');
  });

  test('keeps the first stream when no larger MP4 candidate exists', () {
    final mp4 = _audioStream(
      tag: 1,
      url: 'https://example.com/mp4',
      mimeType: 'audio/mp4',
      bytes: 100,
      bitrate: 96000,
    );
    final largerWebm = _audioStream(
      tag: 2,
      url: 'https://example.com/webm',
      mimeType: 'audio/webm',
      bytes: 999,
      bitrate: 128000,
    );

    final selected = YoutubeSource.getHighestBitrateMP4(
      StreamManifest(<StreamInfo>[mp4, largerWebm]),
    );

    expect(selected.tag, 1);
    expect(selected.url.toString(), 'https://example.com/mp4');
  });

  test('VideoId still accepts the existing YouTube URL formats', () {
    const id = 'abcdefghijk';

    expect(VideoId.parseVideoId(id), id);
    expect(VideoId.parseVideoId('https://www.youtube.com/watch?v=$id'), id);
    expect(VideoId.parseVideoId('https://youtu.be/$id'), id);
    expect(VideoId.parseVideoId('https://www.youtube.com/embed/$id'), id);
    expect(VideoId.parseVideoId('https://www.youtube.com/shorts/$id'), id);
    expect(VideoId.parseVideoId('https://www.youtube.com/live/$id'), id);
  });
}
