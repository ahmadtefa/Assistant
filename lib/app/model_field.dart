import 'dart:async';

import 'package:flutter/material.dart';

/// A text field that keeps one controller for as long as it is on the screen.
///
/// A controller built again on every rebuild loses the letters the keyboard has
/// not finished joining yet, which is what made Arabic come out in the wrong
/// shape and the caret jump. The field also waits for the person to stop before
/// it says the value is worth writing to disk, so typing stays light.
///
/// The value the field shows is the model's; a value that changed somewhere
/// else is taken only while the person is not typing in it.
class ModelField extends StatefulWidget {
  const ModelField({
    super.key,
    required this.value,
    required this.onChanged,
    this.onSave,
    this.onTyping,
    this.labelText,
    this.hintText,
    this.maxLines = 1,
    this.isDense = true,
    this.textAlign = TextAlign.start,
  });

  /// The value as it is kept in the model.
  final String value;

  /// Called on every letter, with the model only: no rebuild of the page.
  final ValueChanged<String> onChanged;

  /// Called once the person stops typing or leaves the field.
  final VoidCallback? onSave;

  /// Called on every letter for a picture that has to follow the typing.
  final ValueChanged<String>? onTyping;

  final String? labelText;
  final String? hintText;
  final int maxLines;
  final bool isDense;
  final TextAlign textAlign;

  @override
  State<ModelField> createState() => _ModelFieldState();
}

class _ModelFieldState extends State<ModelField> {
  late final TextEditingController _text = TextEditingController(
    text: widget.value,
  );
  final FocusNode _focus = FocusNode();
  Timer? _saveSoon;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _saveNow();
    });
  }

  @override
  void didUpdateWidget(ModelField old) {
    super.didUpdateWidget(old);
    // A value that came from somewhere else is taken, but never while the
    // person is in the middle of a word.
    if (!_focus.hasFocus && widget.value != _text.text) {
      _text.text = widget.value;
    }
  }

  @override
  void dispose() {
    _saveSoon?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _saveNow() {
    _saveSoon?.cancel();
    widget.onSave?.call();
  }

  void _saveAfterTyping() {
    if (widget.onSave == null) return;
    _saveSoon?.cancel();
    _saveSoon = Timer(const Duration(milliseconds: 600), () {
      if (mounted) widget.onSave?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _text,
      focusNode: _focus,
      minLines: 1,
      maxLines: widget.maxLines,
      textAlign: widget.textAlign,
      decoration: InputDecoration(
        labelText: widget.labelText,
        hintText: widget.hintText,
        isDense: widget.isDense,
      ),
      onChanged: (String v) {
        widget.onChanged(v);
        widget.onTyping?.call(v);
        _saveAfterTyping();
      },
    );
  }
}
