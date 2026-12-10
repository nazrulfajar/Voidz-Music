/// Production endpoints for the public services the app talks to.
///
/// Features must not embed these URLs: import this module instead so a
/// contract change is a single edit. Values are part of the app's behaviour
/// and must not change silently.
const String lrclibBaseUrl = 'https://lrclib.net';

const String youtubeMusicOrigin = 'https://music.youtube.com';
const String youtubeMusicApiBaseUrl = '$youtubeMusicOrigin/youtubei/v1';

const String youtubeOrigin = 'https://www.youtube.com';
const String youtubePlayerApiUrl =
    '$youtubeOrigin/youtubei/v1/player?prettyPrint=false';
const String youtubeVisitorDataUrl = '$youtubeOrigin/sw.js_data';
