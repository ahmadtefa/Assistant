import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Any colour the person wants, not five colours chosen for them.
///
/// The dialog shows a grid of colours, a box for the colour's own code, and the
/// colours used last, so the colour someone found once is one press away the
/// next time.
class ColorPickerDialog extends StatefulWidget {
  const ColorPickerDialog({
    super.key,
    required this.current,
    this.recent = const <int>[],
    this.title = 'اختار لون',
  });

  final int current;
  final List<int> recent;
  final String title;

  @override
  State<ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<ColorPickerDialog> {
  late int _value = widget.current;
  late final TextEditingController _hex =
      TextEditingController(text: hexOf(widget.current));
  String? _badHex;

  static const List<int> _grid = <int>[
    0xFF000000, 0xFF1E3A5F, 0xFF16293F, 0xFF0F172A, 0xFF374151, 0xFF6B7280,
    0xFFFFFFFF, 0xFFF5F7FA, 0xFFE6EAF0, 0xFFCBD5E1, 0xFF94A3B8, 0xFF334155,
    0xFFC62828, 0xFFE53935, 0xFFFF7043, 0xFFFF9800, 0xFFE08A00, 0xFFFFC107,
    0xFFFFEB3B, 0xFFCDDC39, 0xFF8BC34A, 0xFF1B7F3B, 0xFF2E7D32, 0xFF00695C,
    0xFF00BCD4, 0xFF039BE5, 0xFF1E88E5, 0xFF3B82E0, 0xFF3949AB, 0xFF5E35B1,
    0xFF8E24AA, 0xFFD81B60, 0xFFF06292, 0xFFFFCDD2, 0xFFFDE8E8, 0xFFE7F4EC,
  ];

  void _set(int value) {
    setState(() {
      _value = value;
      _hex.text = hexOf(value);
      _badHex = null;
    });
  }

  void _typed(String text) {
    final int? parsed = parseHexColor(text);
    setState(() {
      _badHex = parsed == null ? 'الكود لازم يكون ٦ أرقام زي 1E3A5F' : null;
      if (parsed != null) _value = parsed;
    });
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title, style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                height: 56,
                decoration: BoxDecoration(
                  color: Color(_value),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Brand.hair),
                ),
                alignment: Alignment.center,
                child: Text(
                  hexOf(_value),
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(readableOn(_value)),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _hex,
                decoration: InputDecoration(
                  labelText: 'كود اللون',
                  hintText: '1E3A5F',
                  isDense: true,
                  errorText: _badHex,
                ),
                onChanged: _typed,
              ),
              if (widget.recent.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                const Text('استعملتها قبل كده',
                    style: TextStyle(fontSize: 12, color: Brand.mute)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final int c in widget.recent)
                      _dot(c, size: 30),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              const Text('كل الألوان',
                  style: TextStyle(fontSize: 12, color: Brand.mute)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final int c in _grid) _dot(c, size: 30),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_value),
          child: const Text('تمام'),
        ),
      ],
    );
  }

  Widget _dot(int value, {required double size}) {
    final bool on = value == _value;
    return InkWell(
      onTap: () => _set(value),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Color(value),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: on ? Brand.navy : Brand.hair,
            width: on ? 2.5 : 1,
          ),
        ),
      ),
    );
  }
}

/// `#RRGGBB` for a colour, in the form the person reads and types.
String hexOf(int value) =>
    '#${(value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// A colour typed as `1E3A5F`, `#1E3A5F` or `#FF1E3A5F`, or null when the
/// text is not a colour.
int? parseHexColor(String text) {
  String t = text.trim().replaceAll('#', '').replaceAll(' ', '');
  if (t.length == 8) t = t.substring(2);
  if (t.length != 6) return null;
  final int? rgb = int.tryParse(t, radix: 16);
  if (rgb == null) return null;
  return 0xFF000000 | rgb;
}

/// How easy it is to read one colour on another, from 1 to 21.
///
/// Three is the line below which words stop being comfortable to read; it is
/// the only warning the strip gives, and it warns without stopping anyone.
double contrastRatio(int background, int foreground) {
  final double a = _luminance(background);
  final double b = _luminance(foreground);
  final double high = a > b ? a : b;
  final double low = a > b ? b : a;
  return (high + 0.05) / (low + 0.05);
}

/// True when the words on this background are hard to read.
bool weakContrast(int background, int foreground) =>
    contrastRatio(background, foreground) < 3;

/// Black or white, whichever reads on this colour.
int readableOn(int background) =>
    contrastRatio(background, 0xFFFFFFFF) >= contrastRatio(background, 0xFF000000)
        ? 0xFFFFFFFF
        : 0xFF000000;

double _luminance(int value) {
  double channel(int c) {
    final double v = c / 255;
    return v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  final int r = (value >> 16) & 0xFF;
  final int g = (value >> 8) & 0xFF;
  final int b = value & 0xFF;
  return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b);
}
