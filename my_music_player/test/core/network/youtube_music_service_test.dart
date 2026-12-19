import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/network/youtube_music_service.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

Map<String, dynamic> flexColumn(List<Map<String, dynamic>> runs) => {
      'musicResponsiveListItemFlexColumnRenderer': {
        'text': {'runs': runs},
      },
    };

Map<String, dynamic> browseRun(
  String text,
  String browseId,
  String pageType,
) =>
    {
      'text': text,
      'navigationEndpoint': {
        'browseEndpoint': {
          'browseId': browseId,
          'browseEndpointContextSupportedConfigs': {
            'browseEndpointContextMusicConfig': {'pageType': pageType},
          },
        },
      },
    };

Map<String, dynamic> thumbnail(List<String> urls) => {
      'musicThumbnailRenderer': {
        'thumbnail': {
          'thumbnails': urls
              .asMap()
              .entries
              .map((entry) => {
                    'url': entry.value,
                    'width': (entry.key + 1) * 100,
                    'height': (entry.key + 1) * 100,
                  })
              .toList(),
        },
      },
    };

Map<String, dynamic> trackItem(String videoId, String title,
        {String? artist}) =>
    {
      'musicResponsiveListItemRenderer': {
        'playlistItemData': {'videoId': videoId},
        'flexColumns': [
          flexColumn([
            {'text': title},
          ]),
          if (artist != null)
            flexColumn([
              {'text': artist},
            ]),
        ],
      },
    };

Map<String, dynamic> albumBrowse({
  required List<Map<String, dynamic>> items,
  String? continuation,
  Map<String, dynamic>? extraSection,
}) =>
    {
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicResponsiveHeaderRenderer': {
                          'title': {
                            'runs': [
                              {'text': 'Album C'},
                            ],
                          },
                          'straplineTextOne': {
                            'runs': [
                              {'text': 'Artist C'},
                            ],
                          },
                          'subtitle': {
                            'runs': [
                              {'text': 'Album'},
                              {'text': ' • '},
                              {'text': '2022'},
                            ],
                          },
                          'secondSubtitle': {
                            'runs': [
                              {'text': '10 songs'},
                              {'text': ' • '},
                              {'text': '40 minutes'},
                            ],
                          },
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
          'secondaryContents': {
            'sectionListRenderer': {
              'contents': [
                {
                  'musicShelfRenderer': {
                    'contents': items,
                    if (continuation != null)
                      'continuations': [
                        {
                          'nextContinuationData': {
                            'continuation': continuation
                          },
                        },
                      ],
                  },
                },
                if (extraSection != null) extraSection,
              ],
            },
          },
        },
      },
    };

Map<String, dynamic> albumContinuation(
  List<Map<String, dynamic>> items, {
  String? continuation,
}) =>
    {
      'continuationContents': {
        'musicShelfContinuation': {
          'contents': items,
          if (continuation != null)
            'continuations': [
              {
                'nextContinuationData': {'continuation': continuation},
              },
            ],
        },
      },
    };

Map<String, dynamic> playlistBrowse({
  required List<Map<String, dynamic>> items,
  String? continuation,
}) =>
    {
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'secondaryContents': {
            'sectionListRenderer': {
              'contents': [
                {
                  'musicPlaylistShelfRenderer': {
                    'header': {
                      'title': {
                        'runs': [
                          {'text': 'Playlist C'},
                        ],
                      },
                      'straplineTextOne': {
                        'runs': [
                          {'text': 'Author C'},
                        ],
                      },
                    },
                    'contents': items,
                    if (continuation != null)
                      'continuations': [
                        {
                          'nextContinuationData': {
                            'continuation': continuation
                          },
                        },
                      ],
                  },
                },
              ],
            },
          },
        },
      },
    };

Map<String, dynamic> playlistContinuation(
  List<Map<String, dynamic>> items, {
  String? continuation,
}) =>
    {
      'continuationContents': {
        'musicPlaylistShelfContinuation': {
          'contents': items,
          if (continuation != null)
            'continuations': [
              {
                'nextContinuationData': {'continuation': continuation},
              },
            ],
        },
      },
    };

void main() {
  late YoutubeMusicService service;

  setUp(() {
    service = YoutubeMusicService();
  });

  tearDown(() {
    service.close();
  });

  test('parse search songs menjadi Track-compatible map', () {
    final response = {
      'contents': {
        'tabbedSearchResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicShelfRenderer': {
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'thumbnail': thumbnail(
                                  ['https://x/60.jpg', 'https://x/800.jpg'],
                                ),
                                'flexColumns': [
                                  flexColumn([
                                    {
                                      'text': 'Song A',
                                      'navigationEndpoint': {
                                        'watchEndpoint': {'videoId': 'vid1'},
                                      },
                                    },
                                  ]),
                                  flexColumn([
                                    browseRun(
                                      'Artist A',
                                      'UC1',
                                      'MUSIC_PAGE_TYPE_ARTIST',
                                    ),
                                    {'text': ' • '},
                                    browseRun(
                                      'Album A',
                                      'MPRE1',
                                      'MUSIC_PAGE_TYPE_ALBUM',
                                    ),
                                    {'text': ' • '},
                                    {'text': '3:24'},
                                  ]),
                                ],
                              },
                            },
                          ],
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };

    final results = service.parseSearchResponse(response, 'songs');

    expect(results, hasLength(1));
    expect(results.first['result_type'], 'song');
    expect(results.first['source_id'], 'vid1');
    expect(results.first['title'], 'Song A');
    expect(results.first['artist'], 'Artist A');
    expect(results.first['album'], 'Album A');
    expect(results.first['duration_ms'], 204000);
    expect(results.first['thumbnail_url'], 'https://x/800.jpg');
    expect(results.first['source'], 'youtube');

    final track = Track.fromJson(results.first);
    expect(track.sourceId, 'vid1');
    expect(track.title, 'Song A');
    expect(track.source.name, 'youtube');
    expect(track.durationMs, 204000);
  });

  test('parse search artists/albums/playlists', () {
    final artistResponse = {
      'contents': {
        'tabbedSearchResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicShelfRenderer': {
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'thumbnail':
                                    thumbnail(['https://x/artist.jpg']),
                                'navigationEndpoint': {
                                  'browseEndpoint': {'browseId': 'UC2'},
                                },
                                'flexColumns': [
                                  flexColumn([
                                    {'text': 'Artist B'}
                                  ]),
                                  flexColumn([
                                    {'text': 'Artist'},
                                    {'text': ' • '},
                                    {'text': '6.2M monthly audience'},
                                  ]),
                                ],
                              },
                            },
                          ],
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };
    final artists = service.parseSearchResponse(artistResponse, 'artists');
    expect(artists.first['result_type'], 'artist');
    expect(artists.first['browse_id'], 'UC2');
    expect(artists.first['name'], 'Artist B');
    expect(artists.first['subscribers'], '6.2M monthly audience');

    final albumResponse = {
      'contents': {
        'tabbedSearchResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicShelfRenderer': {
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'navigationEndpoint': {
                                  'browseEndpoint': {'browseId': 'MPRE2'},
                                },
                                'flexColumns': [
                                  flexColumn([
                                    {'text': 'Album B'}
                                  ]),
                                  flexColumn([
                                    {'text': 'Album'},
                                    {'text': ' • '},
                                    browseRun(
                                      'Artist B',
                                      'UC2',
                                      'MUSIC_PAGE_TYPE_ARTIST',
                                    ),
                                    {'text': ' • '},
                                    {'text': '2024'},
                                  ]),
                                ],
                              },
                            },
                          ],
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };
    final albums = service.parseSearchResponse(albumResponse, 'albums');
    expect(albums.first['result_type'], 'album');
    expect(albums.first['browse_id'], 'MPRE2');
    expect(albums.first['artist'], 'Artist B');
    expect(albums.first['year'], '2024');

    final playlistResponse = {
      'contents': {
        'tabbedSearchResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicShelfRenderer': {
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'navigationEndpoint': {
                                  'browseEndpoint': {'browseId': 'VLPL1'},
                                },
                                'flexColumns': [
                                  flexColumn([
                                    {'text': 'Playlist B'}
                                  ]),
                                  flexColumn([
                                    {'text': 'Author B'},
                                    {'text': ' • '},
                                    {'text': '30K views'},
                                  ]),
                                ],
                              },
                            },
                          ],
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };
    final playlists =
        service.parseSearchResponse(playlistResponse, 'playlists');
    expect(playlists.first['result_type'], 'playlist');
    expect(playlists.first['browse_id'], 'VLPL1');
    expect(playlists.first['author'], 'Author B');
  });

  test('parse album memakai fallback artist dari header', () {
    final response = {
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicResponsiveHeaderRenderer': {
                          'title': {
                            'runs': [
                              {'text': 'Album C'},
                            ],
                          },
                          'straplineTextOne': {
                            'runs': [
                              {'text': 'Artist C'},
                            ],
                          },
                          'subtitle': {
                            'runs': [
                              {'text': 'Album'},
                              {'text': ' • '},
                              {'text': '2022'},
                            ],
                          },
                          'secondSubtitle': {
                            'runs': [
                              {'text': '10 songs'},
                              {'text': ' • '},
                              {'text': '40 minutes'},
                            ],
                          },
                          'thumbnail': thumbnail(['https://x/album.jpg']),
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
          'secondaryContents': {
            'sectionListRenderer': {
              'contents': [
                {
                  'musicShelfRenderer': {
                    'contents': [
                      {
                        'musicResponsiveListItemRenderer': {
                          'playlistItemData': {'videoId': 'vid2'},
                          'flexColumns': [
                            flexColumn([
                              {'text': 'Track C'}
                            ]),
                            flexColumn([]),
                          ],
                          'fixedColumns': [
                            {
                              'musicResponsiveListItemFixedColumnRenderer': {
                                'text': {
                                  'runs': [
                                    {'text': '4:05'},
                                  ],
                                },
                              },
                            },
                          ],
                        },
                      },
                    ],
                  },
                },
              ],
            },
          },
        },
      },
    };

    final album = service.parseAlbumResponse(response, 'MPRE3');

    expect(album['browse_id'], 'MPRE3');
    expect(album['title'], 'Album C');
    expect(album['artist'], 'Artist C');
    expect(album['year'], '2022');
    expect(album['track_count'], 10);
    expect(album['tracks'], hasLength(1));
    expect(album['tracks'][0]['artist'], 'Artist C');
    expect(album['tracks'][0]['album'], 'Album C');
    expect(album['tracks'][0]['duration_ms'], 245000);
  });

  test('parse up next melewati video seed', () {
    final response = {
      'contents': {
        'singleColumnMusicWatchNextResultsRenderer': {
          'tabbedRenderer': {
            'watchNextTabbedResultsRenderer': {
              'tabs': [
                {
                  'tabRenderer': {
                    'content': {
                      'musicQueueRenderer': {
                        'content': {
                          'playlistPanelRenderer': {
                            'contents': [
                              {
                                'playlistPanelVideoRenderer': {
                                  'videoId': 'seed',
                                  'title': {
                                    'runs': [
                                      {'text': 'Seed Song'},
                                    ],
                                  },
                                  'lengthText': {
                                    'runs': [
                                      {'text': '3:00'},
                                    ],
                                  },
                                },
                              },
                              {
                                'playlistPanelVideoRenderer': {
                                  'videoId': 'next1',
                                  'title': {
                                    'runs': [
                                      {'text': 'Next Song'},
                                    ],
                                  },
                                  'longBylineText': {
                                    'runs': [
                                      {'text': 'Next Artist'},
                                    ],
                                  },
                                  'lengthText': {
                                    'runs': [
                                      {'text': '2:30'},
                                    ],
                                  },
                                },
                              },
                            ],
                          },
                        },
                      },
                    },
                  },
                },
              ],
            },
          },
        },
      },
    };

    final next = service.parseUpNextResponse(response, 'seed');

    expect(next, hasLength(1));
    expect(next.first['source_id'], 'next1');
    expect(next.first['title'], 'Next Song');
    expect(next.first['artist'], 'Next Artist');
    expect(next.first['duration_ms'], 150000);
  });

  test('playlist follows inline continuation items and append actions',
      () async {
    final playlist = await service.parsePlaylistWithContinuation(
      playlistBrowse(items: [
        trackItem('p1', 'P1'),
        {
          'continuationItemRenderer': {
            'continuationEndpoint': {
              'continuationCommand': {'token': 'next'},
            },
          },
        },
      ]),
      'VL1',
      fetchContinuation: (token) async => {
        'onResponseReceivedActions': [
          {
            'appendContinuationItemsAction': {
              'continuationItems': [trackItem(token, 'P2')],
            },
          },
        ],
      },
    );
    expect(
      (playlist['tracks'] as List).map((track) => track['source_id']),
      ['p1', 'next'],
    );
  });

  test('continuation album menjaga urutan track', () async {
    final fetched = <String>[];
    final album = await service.parseAlbumWithContinuation(
      albumBrowse(items: [trackItem('v1', 'Track 1')], continuation: 'tok1'),
      'MPRE3',
      fetchContinuation: (token) async {
        fetched.add(token);
        if (token == 'tok1') {
          return albumContinuation(
            [trackItem('v2', 'Track 2')],
            continuation: 'tok2',
          );
        }
        return albumContinuation([trackItem('v3', 'Track 3')]);
      },
    );

    expect(fetched, ['tok1', 'tok2']);
    expect(
      (album['tracks'] as List).map((track) => track['source_id']),
      ['v1', 'v2', 'v3'],
    );
    expect(album['track_count'], 10);
  });

  test('continuation album tidak mengulang token yang sama', () async {
    final fetched = <String>[];
    final album = await service.parseAlbumWithContinuation(
      albumBrowse(items: [trackItem('v1', 'Track 1')], continuation: 'loop'),
      'MPRE3',
      fetchContinuation: (token) async {
        fetched.add(token);
        return albumContinuation(
          [trackItem('v2', 'Track 2')],
          continuation: 'loop',
        );
      },
    );

    expect(fetched, ['loop']);
    expect(album['tracks'], hasLength(2));
  });

  test('continuation album berhenti di batas halaman', () async {
    var calls = 0;
    final album = await service.parseAlbumWithContinuation(
      albumBrowse(items: [trackItem('v0', 'Track 0')], continuation: 'tok0'),
      'MPRE3',
      fetchContinuation: (token) async {
        calls++;
        return albumContinuation(
          [trackItem('v$calls', 'Track $calls')],
          continuation: 'tok$calls',
        );
      },
    );

    expect(calls, YoutubeMusicService.maxContinuationPages);
    expect(
      album['tracks'],
      hasLength(YoutubeMusicService.maxContinuationPages + 1),
    );
  });

  test('continuation album gagal memakai hasil yang tersedia', () async {
    final album = await service.parseAlbumWithContinuation(
      albumBrowse(items: [trackItem('v1', 'Track 1')], continuation: 'tok1'),
      'MPRE3',
      fetchContinuation: (token) async => throw Exception('offline'),
    );

    expect(album['tracks'], hasLength(1));
    expect((album['tracks'] as List).single['source_id'], 'v1');
  });

  test('a cancelled continuation does not report a partial success', () async {
    final cancellation = DioException(
        requestOptions: RequestOptions(path: '/browse'),
        type: DioExceptionType.cancel);
    await expectLater(
        service.parseAlbumWithContinuation(
          albumBrowse(items: [trackItem('a', 'A')], continuation: 'tok'),
          'MPRE3',
          fetchContinuation: (_) async => throw cancellation,
        ),
        throwsA(same(cancellation)));
  });

  test('album tanpa continuation tidak memanggil fetch', () async {
    var called = false;
    final album = await service.parseAlbumWithContinuation(
      albumBrowse(items: [trackItem('v1', 'Track 1')]),
      'MPRE3',
      fetchContinuation: (token) async {
        called = true;
        return albumContinuation([]);
      },
    );

    expect(called, isFalse);
    expect(album['tracks'], hasLength(1));
    expect(album['track_count'], 10);
  });

  test('continuation di luar shelf track album diabaikan', () async {
    var called = false;
    final album = await service.parseAlbumWithContinuation(
      albumBrowse(
        items: [trackItem('v1', 'Track 1')],
        extraSection: {
          'musicCarouselShelfRenderer': {
            'continuations': [
              {
                'nextContinuationData': {'continuation': 'related'},
              },
            ],
          },
        },
      ),
      'MPRE3',
      fetchContinuation: (token) async {
        called = true;
        return albumContinuation([]);
      },
    );

    expect(called, isFalse);
    expect(album['tracks'], hasLength(1));
  });

  test('continuation playlist dedup track dan memperbarui track_count',
      () async {
    final fetched = <String>[];
    final playlist = await service.parsePlaylistWithContinuation(
      playlistBrowse(items: [trackItem('p1', 'P1')], continuation: 'ptok1'),
      'VLPL1',
      fetchContinuation: (token) async {
        fetched.add(token);
        if (token == 'ptok1') {
          return playlistContinuation(
            [trackItem('p2', 'P2'), trackItem('p1', 'P1')],
            continuation: 'ptok2',
          );
        }
        return playlistContinuation([trackItem('p3', 'P3')]);
      },
    );

    expect(fetched, ['ptok1', 'ptok2']);
    expect(
      (playlist['tracks'] as List).map((track) => track['source_id']),
      ['p1', 'p2', 'p3'],
    );
    expect(playlist['track_count'], 3);
  });
}
