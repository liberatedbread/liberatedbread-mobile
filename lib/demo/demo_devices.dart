// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The devices on demo mode's network.
//
// Each speaks its own protocol and remembers what it was told, because what
// talks to it is the client that talks to the real one. The protocols are the
// ones their specs describe; only as much of each is here as those clients ask
// for, and anything else gets the answer a real one gives.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'demo_network.dart';

/// Every simulated Wi-Fi device, at the address the simulated scan finds it.
Map<String, DemoDevice> demoDevices() {
  final wemo = _WemoPlug();
  final roku = _RokuTv();
  final lifx = _LifxStrip();
  final kasa = _KasaPlug();
  return {
    '192.0.2.41': DemoDevice(tcp: {49153: demoHttpPort(wemo.answer)}),
    // A bridge the app recognises and does not control. It is there, with
    // nothing open that the app would ask.
    '192.0.2.42': const DemoDevice(),
    '192.0.2.43': DemoDevice(tcp: {8060: demoHttpPort(roku.answer)}),
    '192.0.2.44': DemoDevice(udp: {56700: lifx.answer}),
    '192.0.2.45': DemoDevice(tcp: {9999: kasa.serve}),
  };
}

/// A Belkin Wemo Mini plug: UPnP, over HTTP.
class _WemoPlug {
  static const _service = 'urn:Belkin:service:basicevent:1';
  static const _control = '/upnp/control/basicevent1';

  static const _description =
      '''
<?xml version="1.0"?>
<root xmlns="urn:Belkin:device-1-0">
  <device>
    <deviceType>urn:Belkin:device:controllee:1</deviceType>
    <friendlyName>Porch Lights</friendlyName>
    <manufacturer>Belkin International Inc.</manufacturer>
    <modelName>Socket</modelName>
    <serialNumber>DEMO0000000041</serialNumber>
    <UDN>uuid:Socket-1_0-DEMO0000000041</UDN>
    <serviceList>
      <service>
        <serviceType>$_service</serviceType>
        <controlURL>$_control</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

  String _state = '0';

  Future<String?> answer(HttpRequest request) async {
    final action = request.headers.value('SOAPACTION');
    switch ((request.method, request.uri.path, action)) {
      case ('GET', '/setup.xml', _):
        return _description;
      case ('POST', _control, '"$_service#GetBinaryState"'):
        return _reply('GetBinaryState', _state);
      case ('POST', _control, '"$_service#SetBinaryState"'):
        final before = _state;
        _state = XmlDocument.parse(
          await utf8.decodeStream(request),
        ).findAllElements('BinaryState').single.innerText;
        // Which is what it says of having been so already.
        return _reply('SetBinaryState', _state == before ? 'Error' : _state);
      default:
        return null;
    }
  }

  static String _reply(String action, String state) =>
      '''
<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
<s:Body>
<u:${action}Response xmlns:u="$_service">
<BinaryState>$state</BinaryState>
</u:${action}Response>
</s:Body>
</s:Envelope>''';
}

/// A Roku TV with "Control by mobile apps" set to let it.
class _RokuTv {
  /// By the id that launches each.
  static const _channels = {
    '101': 'Movies',
    '102': 'News',
    '103': 'Music',
    '104': 'Weather',
    '105': 'Photos',
  };

  /// What is on. Null is the home screen, which has no id.
  String? _channel;

  String? answer(HttpRequest request) {
    switch ((request.method, request.uri.pathSegments)) {
      case ('GET', ['query', 'device-info']):
        return '''
<device-info>
  <serial-number>DEMO00000043</serial-number>
  <vendor-name>Roku</vendor-name>
  <model-name>Demo TV</model-name>
  <is-tv>true</is-tv>
  <user-device-name>Living Room TV</user-device-name>
  <software-version>15.2.4</software-version>
  <power-mode>PowerOn</power-mode>
</device-info>''';
      case ('GET', ['query', 'apps']):
        return '<apps>${_channels.keys.map(_app).join()}</apps>';
      case ('GET', ['query', 'active-app']):
        return '<active-app>${_app(_channel)}</active-app>';
      case ('GET', ['query', 'media-player']):
        return '<player error="false" state="close"/>';
      case ('POST', ['launch', final id]) when _channels.containsKey(id):
        _channel = id;
        return '';
      case ('POST', ['keypress', final key]):
        // Every key gets the same answer, also one with nothing to do.
        if (key == 'Home') _channel = null;
        return '';
      default:
        return null;
    }
  }

  static String _app(String? id) => id == null
      ? '<app>Roku</app>'
      : '<app id="$id" type="appl" version="1.0">${_channels[id]}</app>';
}

/// A LIFX Z light strip: binary messages, over UDP.
class _LifxStrip {
  static const _headerLength = 36;
  static const _mac = [0xd0, 0x73, 0xd5, 0xaa, 0xbb, 0xcc];

  bool _on = true;

  /// Each zone's hue, saturation, brightness and white point, two bytes each,
  /// as the strip sends them: a sunset, from red to yellow.
  final _zones = [
    for (var i = 0; i < 8; i++)
      [..._u16(i * 1400), ..._u16(0xe000), ..._u16(0xc000), ..._u16(3500)],
  ];

  Iterable<List<int>> answer(Uint8List message) sync* {
    if (message.length < _headerLength) return;
    final type = message[32] | message[33] << 8;
    final payload = message.sublist(_headerLength);

    List<int> reply(int type, List<int> payload) => [
      ..._u16(_headerLength + payload.length),
      ..._u16(0x1400), // the protocol's number, and that it has a target
      ...message.sublist(4, 8), // who asked
      ..._mac, 0, 0,
      ...List.filled(6, 0),
      0, // nothing wanted in return
      message[23], // which question this answers
      ...List.filled(8, 0),
      ..._u16(type), 0, 0,
      ...payload,
    ];

    // Asked to say it heard, which it does before anything else.
    if (message[22] & 2 != 0) yield reply(45, const []);

    switch (type) {
      case 2: // GetService
        yield reply(3, [1, ..._u16(56700), 0, 0]);
      case 101: // LightGet
        yield reply(107, [
          ..._zones.first,
          0, 0, //
          ..._u16(_on ? 0xffff : 0),
          ...utf8.encode('LIFX Z').followedBy(List.filled(26, 0)),
          ...List.filled(8, 0),
        ]);
      case 102: // SetColor
        _paint(0, 255, payload.sublist(1, 9), const [1, 1, 1, 1]);
      case 117: // SetPower
        _on = payload[0] | payload[1] != 0;
      case 119: // SetWaveformOptional
        _paint(0, 255, payload.sublist(2, 10), payload.sublist(21, 25));
      case 501: // SetColorZones
        _paint(payload[0], payload[1], payload.sublist(2, 10), const [
          1, 1, 1, 1, //
        ]);
      case 502: // GetColorZones
        yield reply(506, [
          _zones.length, 0, //
          for (final zone in _zones) ...zone,
        ]);
    }
  }

  /// Give zones [start] to [end] each part of [color] that [parts] asks for.
  void _paint(int start, int end, List<int> color, List<int> parts) {
    for (var z = start; z <= end && z < _zones.length; z++) {
      for (var i = 0; i < color.length; i++) {
        if (parts[i ~/ 2] != 0) _zones[z][i] = color[i];
      }
    }
  }

  /// Low byte first, as all of its numbers are.
  static List<int> _u16(int value) => [value & 0xff, value >> 8 & 0xff];
}

/// A TP-Link Kasa HS100 plug: JSON over TCP, thinly disguised.
class _KasaPlug {
  bool _on = false;

  /// A message is its length, then its enciphered text.
  Future<void> serve(Socket connection) async {
    final received = BytesBuilder();
    try {
      await for (final bytes in connection) {
        received.add(bytes);
        final message = received.toBytes();
        if (message.length < 4) continue;
        final end = 4 + ByteData.sublistView(message).getUint32(0);
        if (message.length < end) continue;
        received.clear();
        final text = _encipher(
          utf8.encode(
            jsonEncode(
              _answer(
                jsonDecode(utf8.decode(_decipher(message.sublist(4, end))))
                    as Map<String, Object?>,
              ),
            ),
          ),
        );
        connection
          ..add(Uint8List(4)..buffer.asByteData().setUint32(0, text.length))
          ..add(text);
      }
    } on SocketException {
      // Hung up on, which is how the app ends every exchange.
    } finally {
      connection.destroy();
    }
  }

  /// Every command in every module gets its answer where it was asked.
  Map<String, Object?> _answer(Map<String, Object?> request) => {
    for (final MapEntry(key: module, value: commands) in request.entries)
      module: module == 'system' && commands is Map<String, Object?>
          ? commands.map(
              (name, values) => MapEntry(name, _system(name, values)),
            )
          : const {'err_code': -1, 'err_msg': 'module not support'},
  };

  Map<String, Object?> _system(String command, Object? values) {
    switch ((command, values)) {
      case ('get_sysinfo', _):
        return {
          'err_code': 0,
          'sw_ver': '1.2.6 Build 200727 Rel.121701',
          'hw_ver': '1.0',
          'type': 'IOT.SMARTPLUGSWITCH',
          'model': 'HS100(US)',
          'mac': '50:C7:BF:00:12:34',
          'deviceId': 'DEMO000000000000000000000000000000000045',
          'alias': 'Desk Lamp',
          'dev_name': 'Wi-Fi Smart Plug',
          'relay_state': _on ? 1 : 0,
          'feature': 'TIM',
          'rssi': -52,
          'led_off': 0,
        };
      case ('set_relay_state', {'state': final int state}):
        _on = state != 0;
        return const {'err_code': 0};
      default:
        return const {'err_code': -2, 'err_msg': 'member not support'};
    }
  }

  /// Each byte is combined with the one sent before it; the first, with 171.
  static Uint8List _encipher(List<int> text) {
    var before = 171;
    return Uint8List.fromList([for (final byte in text) before ^= byte]);
  }

  static List<int> _decipher(List<int> sent) => [
    for (final (i, byte) in sent.indexed) byte ^ (i == 0 ? 171 : sent[i - 1]),
  ];
}
