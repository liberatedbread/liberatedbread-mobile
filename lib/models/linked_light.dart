// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../core/hex.dart';

/// A light behind a hub that cannot list its own, as its owner entered it.
class LinkedLight {
  final String name;

  /// Six upper-case hex digits, as the hub's commands take it.
  final String address;

  const LinkedLight({required this.name, required this.address});

  /// [address] as it is printed on the device: `1A.2B.3C`.
  String get printedAddress => [
    for (var i = 0; i < address.length; i += 2) address.substring(i, i + 2),
  ].join('.');

  /// What someone typed off a label as an address, or null when it is not one.
  static String? parseAddress(String typed) {
    final hex = normalizeMacHex(typed.replaceAll(RegExp(r'[.\s]'), ''));
    return hex?.length == 6 ? hex : null;
  }

  Map<String, dynamic> toJson() => {'name': name, 'address': address};

  static LinkedLight? fromJson(Object? json) =>
      json is Map && json['name'] is String && json['address'] is String
      ? switch (parseAddress(json['address'] as String)) {
          final address? => LinkedLight(
            name: json['name'] as String,
            address: address,
          ),
          null => null,
        }
      : null;
}
