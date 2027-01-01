// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../models/linked_light.dart';
import 'announce.dart';

/// What [askLinkedLight] was answered: a light to keep, or null to remove the
/// one being edited.
typedef LinkedLightAnswer = ({LinkedLight? light});

/// Ask for the name and address of a light behind a hub. [editing] is the one
/// to change. [taken] are the addresses the others have. Null when the person
/// thought better of it.
Future<LinkedLightAnswer?> askLinkedLight(
  BuildContext context, {
  LinkedLight? editing,
  Set<String> taken = const {},
}) => showDialog<LinkedLightAnswer>(
  context: context,
  builder: (_) => _LinkedLightDialog(editing: editing, taken: taken),
);

class _LinkedLightDialog extends StatefulWidget {
  final LinkedLight? editing;
  final Set<String> taken;

  const _LinkedLightDialog({required this.editing, required this.taken});

  @override
  State<_LinkedLightDialog> createState() => _LinkedLightDialogState();
}

class _LinkedLightDialogState extends State<_LinkedLightDialog> {
  late final _name = TextEditingController(text: widget.editing?.name);
  late final _address = TextEditingController(
    text: widget.editing?.printedAddress,
  );
  String? _addressError;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  void _submit() {
    final address = LinkedLight.parseAddress(_address.text);
    if (address == null || widget.taken.contains(address)) {
      final message = address == null
          ? 'Enter six digits and letters A to F'
          : 'You have added this one already';
      setState(() => _addressError = message);
      announce(context, message, assertive: true);
      return;
    }
    final typed = _name.text.trim();
    final light = LinkedLight(name: typed, address: address);
    Navigator.of(context).pop((
      light: typed.isNotEmpty
          ? light
          : LinkedLight(name: light.printedAddress, address: address),
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.editing == null ? 'Add a device' : 'Edit device'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _address,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'Address',
            hintText: '1A.2B.3C',
            helperText: 'Printed on the device label',
            helperMaxLines: 3,
            errorText: _addressError,
            errorMaxLines: 3,
          ),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    actions: [
      if (widget.editing != null)
        TextButton(
          onPressed: () => Navigator.of(context).pop((light: null)),
          child: const Text('Remove'),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(widget.editing == null ? 'Add' : 'Save'),
      ),
    ],
  );
}
