// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Which of the commands no card draws a person would look for, and which are
// how the app and the device talk to each other.
import '../services/spec_codec.dart';
import 'find_device.dart' show commandTokens, dangerTokens;
import 'phone_clock_params.dart';
import 'value_format.dart';

/// First words of a command that asks, answers or keeps a session going.
const _talkFirst = {
  'report', 'count', 'check', 'sync', 'auth', 'handshake', //
  'subscribe', 'send', 'connect',
};

/// Words of plumbing, or of something not to be undone, wherever they stand.
const _never = {
  'delete', 'reboot', 'pair', 'bond', 'test', 'debug', 'history', 'log', //
  'file', 'notify', 'notification', 'session', 'register', 'deregister',
  'realtime', 'get', 'read', 'request', 'query', 'poll', 'ping', 'keepalive',
  'alive', 'heartbeat', 'ack', 'reply', 'transfer', 'stream', 'upload',
  'download', 'update', 'init', 'login', 'authenticate',
  'security', 'provisioning',
};

/// Whether [command] belongs where anybody will see it. Not one that has a
/// warning to give first: that is asked under Advanced, where the command is.
bool isPlainCommand(CommandDto command, DateTime now) {
  if (!command.isEncodable || command.advanced || command.askFirst != null) {
    return false;
  }
  if (clockFill(command, now) != null) return true;
  final tokens = commandTokens(command.name);
  return tokens.isNotEmpty &&
      !_talkFirst.contains(tokens.first) &&
      !tokens.any(_never.contains) &&
      !tokens.any(dangerTokens.contains) &&
      command.parameters.every(_isSettable);
}

/// Whether whatever [p] leaves to the user is a choice or a stated range. A
/// number without either is a byte only the protocol explains.
bool _isSettable(ParameterDto p) =>
    !p.userSettable ||
    p.default_ != null ||
    p.valueType == 'bool' ||
    isNumericValueType(p.valueType) &&
        ((p.allowed?.isNotEmpty ?? false) || p.min != null && p.max != null);
