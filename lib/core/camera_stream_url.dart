// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'value_format.dart' show capitalizeFirst;

/// What kind of picture a spec's camera stream is, as far as drawing it goes.
///
/// The spec's `transport` is not quite enough on its own: bambu-lab-lan says
/// `transport: "rtsp"` over an `rtsps://` template, and it is the scheme a
/// player has to cope with.
enum CameraStreamKind {
  /// One JPEG fetched over and over (the Snapmaker U1).
  snapshotPoll,

  /// `multipart/x-mixed-replace`: one HTTP response that never ends.
  mjpeg,
  hls,
  rtsp,

  /// RTSP inside TLS, usually behind a certificate nothing vouches for.
  rtsps,
  webrtc,
  unknown,
}

CameraStreamKind cameraStreamKind(String transport, String urlTemplate) {
  final scheme = urlTemplate.trimLeft().toLowerCase();
  switch (transport.trim().toLowerCase()) {
    case 'mjpeg_snapshot_poll':
      return CameraStreamKind.snapshotPoll;
    case 'mjpeg':
      return CameraStreamKind.mjpeg;
    case 'hls':
      return CameraStreamKind.hls;
    case 'rtsps':
      return CameraStreamKind.rtsps;
    case 'rtsp':
      return scheme.startsWith('rtsps:')
          ? CameraStreamKind.rtsps
          : CameraStreamKind.rtsp;
    case 'webrtc':
      return CameraStreamKind.webrtc;
  }
  return CameraStreamKind.unknown;
}

/// A stream kind as people write it: RTSP, WebRTC.
String cameraStreamKindName(CameraStreamKind kind, String transport) =>
    switch (kind) {
      CameraStreamKind.snapshotPoll => 'snapshots',
      CameraStreamKind.mjpeg => 'MJPEG',
      CameraStreamKind.hls => 'HLS',
      CameraStreamKind.rtsp => 'RTSP',
      CameraStreamKind.rtsps => 'RTSPS',
      CameraStreamKind.webrtc => 'WebRTC',
      CameraStreamKind.unknown => transport.trim().toUpperCase(),
    };

/// The placeholders the app fills by itself: where the device is.
///
/// `bridge_address` is wyze-bridge-camera's spelling of the same thing — the
/// matched device IS the bridge.
const _addressPlaceholders = {'address', 'bridge_address'};

final _placeholder = RegExp(r'\{([A-Za-z0-9_]+)\}');

/// One value a camera URL needs that only the person holding the camera
/// knows: a user name, a password, a stream token.
class CameraUrlField {
  /// The placeholder as the spec spells it (`password`, `access_code`).
  final String name;

  const CameraUrlField(this.name);

  /// Whether the value is one to keep off the screen and out of the log.
  ///
  /// Everything but a user name and a camera's name: a UniFi `stream_id` is
  /// the whole of that stream's access control, so it is a secret however
  /// little it looks like a password.
  bool get secret => !const {
    'user',
    'username',
    'camera_name',
    'channel',
  }.contains(name.toLowerCase());

  /// The label for the field that asks for it.
  String get label => switch (name.toLowerCase()) {
    'user' || 'username' => 'User name',
    'password' => 'Password',
    'access_code' => 'Access code',
    'stream_id' => 'Stream ID',
    'camera_name' => 'Camera name',
    final other => _sentence(other),
  };

  /// The name its value is stored under in the device's credentials. No dot,
  /// which the store refuses, and prefixed so a camera's `password` is not
  /// mistaken for one a command of the same spec declares.
  String get storeName => 'camera_${name.replaceAll('.', '_')}';

  static String _sentence(String snake) {
    final words = snake.replaceAll('_', ' ').trim();
    return words.isEmpty ? 'Value' : capitalizeFirst(words);
  }

  @override
  bool operator ==(Object other) =>
      other is CameraUrlField && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// The values [template] needs from the user, in the order it names them.
List<CameraUrlField> cameraUrlFields(String template) {
  final seen = <String>{};
  return [
    for (final match in _placeholder.allMatches(template))
      if (!_addressPlaceholders.contains(match.group(1)) &&
          match.group(1) != 'port' &&
          seen.add(match.group(1)!))
        CameraUrlField(match.group(1)!),
  ];
}

/// A camera address that could not be built or must not be used.
class CameraStreamUrlException implements Exception {
  /// True when the template points somewhere other than the device — a
  /// broken or hostile spec, not a missing value.
  final bool offDevice;
  final String message;
  const CameraStreamUrlException(this.message, {this.offDevice = false});

  @override
  String toString() => 'CameraStreamUrlException: $message';
}

/// A camera stream address, filled in and checked.
class CameraStreamUrl {
  /// The address a player is handed, credentials and all. A SECRET whenever
  /// [hasSecrets]: never logged, never drawn.
  final Uri url;

  /// The same address with every secret replaced by dots, for the screen.
  final String masked;
  final bool hasSecrets;

  const CameraStreamUrl({
    required this.url,
    required this.masked,
    required this.hasSecrets,
  });
}

const _mask = '••••';

const _streamSchemes = {'http', 'https', 'rtsp', 'rtsps'};
final _wholeUrl = RegExp(r'^\{([A-Za-z0-9_]+)\}$');

/// Fill [template] for the device at [host] with what the user supplied.
///
/// [values] is keyed by placeholder name. Every value is percent-encoded on
/// the way in: a password holding `@` or `/` would otherwise move the URL's
/// host, which is both a broken stream and the one way a VALUE could aim the
/// request somewhere else.
///
/// The result must name [host] — the rule [cameraUrlOnDevice] keeps for the
/// polled feed, for the same reason: `{address}` is the only thing tying the
/// URL to the device, and a template that leaves it out (or a pack that
/// writes another host in) would hand this camera's password to whoever is
/// at the other address.
///
/// Throws [CameraStreamUrlException] for a missing value, an unparseable
/// result or an address that is not the device's.
CameraStreamUrl buildCameraStreamUrl({
  required String template,
  required String host,
  int? port,
  Map<String, String> values = const {},
}) {
  final fields = cameraUrlFields(template);
  for (final field in fields) {
    if ((values[field.name] ?? '').isEmpty) {
      throw CameraStreamUrlException('${field.label} is missing');
    }
  }
  final device = Uri.tryParse('//$host')?.host ?? host.toLowerCase();
  // A template that is nothing but one placeholder is a whole URL supplied
  // by the user (Wyze's app-generated RTSP link), not a component inside
  // one: percent-encoding it would turn its scheme and slashes into text.
  if (_wholeUrl.firstMatch(template.trim()) case final whole?) {
    final name = whole.group(1)!;
    if (!_addressPlaceholders.contains(name) && name != 'port') {
      final field = CameraUrlField(name);
      final raw = values[name]!.trim();
      final url = Uri.tryParse(raw);
      if (url == null ||
          url.host.isEmpty ||
          !_streamSchemes.contains(url.scheme.toLowerCase())) {
        throw const CameraStreamUrlException('the address could not be read');
      }
      if (url.host != device) {
        throw const CameraStreamUrlException(
          'the address is not the device’s own',
          offDevice: true,
        );
      }
      final userInfo = url.userInfo;
      final colon = userInfo.indexOf(':');
      return CameraStreamUrl(
        url: url,
        masked: field.secret
            ? _mask
            : (colon >= 0
                  ? raw.replaceFirst(
                      userInfo,
                      '${userInfo.substring(0, colon)}:$_mask',
                    )
                  : raw),
        hasSecrets: field.secret || colon >= 0,
      );
    }
  }
  var hasSecrets = false;
  String fill(bool masked) => template.replaceAllMapped(_placeholder, (m) {
    final name = m.group(1)!;
    if (_addressPlaceholders.contains(name)) return host;
    if (name == 'port') return port == null ? m.group(0)! : '$port';
    final field = CameraUrlField(name);
    if (field.secret) {
      hasSecrets = true;
      if (masked) return _mask;
    }
    return Uri.encodeComponent(values[name]!);
  });

  final filled = fill(false);
  final url = Uri.tryParse(filled);
  if (url == null ||
      url.host.isEmpty ||
      !_streamSchemes.contains(url.scheme.toLowerCase())) {
    throw const CameraStreamUrlException('the address could not be read');
  }
  if (url.host != device) {
    throw const CameraStreamUrlException(
      'the address is not the device’s own',
      offDevice: true,
    );
  }
  var masked = fill(true);
  // A password the SPEC wrote into the template (none does today) is as
  // secret as one the user typed.
  final userInfo = url.userInfo;
  final colon = userInfo.indexOf(':');
  if (colon >= 0 && !masked.contains(_mask)) {
    hasSecrets = true;
    masked = masked.replaceFirst(
      userInfo,
      '${userInfo.substring(0, colon)}:$_mask',
    );
  }
  return CameraStreamUrl(url: url, masked: masked, hasSecrets: hasSecrets);
}

/// The address that asks VLC to play [stream], on the platforms where VLC
/// takes one (iOS: `vlc-x-callback`). VLC is named because it is the free
/// player that speaks RTSP there; nothing here bundles or requires it.
Uri vlcStreamUri(Uri stream) => Uri(
  scheme: 'vlc-x-callback',
  host: 'x-callback-url',
  path: '/stream',
  queryParameters: {'url': stream.toString()},
);
