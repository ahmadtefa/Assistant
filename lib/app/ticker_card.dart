import 'dart:async';

import 'package:flutter/material.dart';

import '../presentation/playlist.dart';
import '../presentation/ticker_preview.dart';
import 'color_picker.dart';
import 'theme.dart';

/// The strip that moves along the reception screen, set in one card.
///
/// The words come first, then the picture of them moving, then the two things
/// a person changes most: where it sits and how fast it goes. The colours, the
/// font and the width are behind one folded line, because they are set once
/// and then left alone.
///
/// The text field keeps its own controller for as long as the card is on the
/// screen. That is what stops Arabic letters from jumping while they are being
/// typed: a controller built again on every rebuild loses the letters the
/// keyboard has not finished joining yet.
/// Below this share of the screen the words do not show on an opaque bar.
const double narrowTickerWidth = 0.2;

class TickerCard extends StatefulWidget {
  const TickerCard({
    super.key,
    required this.ticker,
    required this.onChanged,
    required this.onSend,
    this.onProblem,
    this.sending = false,
  });

  final Ticker ticker;

  /// Called when something is worth keeping on disk. Typing calls it after the
  /// person stops for a moment, not on every letter.
  final VoidCallback onChanged;

  /// Sends the strip to the screen. Returns true when the screen took it.
  final Future<bool> Function(Ticker ticker) onSend;

  /// The reason the last send failed, in the program's own words, so the
  /// message he reads says what to do instead of where to look.
  final String? Function()? onProblem;

  final bool sending;

  @override
  State<TickerCard> createState() => _TickerCardState();
}

class _TickerCardState extends State<TickerCard> {
  late final TextEditingController _text = TextEditingController(
    text: widget.ticker.text,
  );
  final FocusNode _focus = FocusNode();
  Timer? _saveSoon;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _saveNow();
    });
  }

  @override
  void didUpdateWidget(TickerCard old) {
    super.didUpdateWidget(old);
    // A show opened from somewhere else changes the words; the person typing
    // into the field is never interrupted.
    if (!_focus.hasFocus &&
        _text.text != widget.ticker.text &&
        _text.text.isEmpty != widget.ticker.text.isEmpty) {
      _text.text = widget.ticker.text;
    }
  }

  @override
  void dispose() {
    _saveSoon?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The time the words take to pass, from the length of the text and the
  /// speed, so the number on the slider means something on the screen.
  ///
  /// A letter is counted as 12 logical pixels, which is what the band's own
  /// font averages; the screen's real width is not known here, so this is the
  /// time of the words themselves and not of a whole pass.
  String _runLine(Ticker t) {
    final int chars = t.text.trim().runes.length;
    if (chars == 0) return 'اكتب النص الأول، وبعدها نحسب لك المدة.';
    final double seconds = (chars * 12) / t.speed;
    final String shown = seconds >= 10
        ? seconds.round().toString()
        : seconds.toStringAsFixed(1);
    return 'النص $chars حرف، وبالسرعة دي بياخد ~$shown ثانية.';
  }

  void _saveNow() {
    _saveSoon?.cancel();
    widget.onChanged();
  }

  void _saveAfterTyping() {
    _saveSoon?.cancel();
    _saveSoon = Timer(const Duration(milliseconds: 600), widget.onChanged);
  }

  Ticker get _ticker => widget.ticker;

  void _change(VoidCallback change) {
    setState(change);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final Ticker t = _ticker;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'شريط النص المتحرك',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                  ),
                ),
              ),
              Text(
                t.enabled ? 'شغال' : 'واقف',
                style: TextStyle(
                  fontSize: 12,
                  color: t.enabled ? Brand.green : Brand.mute,
                ),
              ),
              Switch(
                value: t.enabled,
                onChanged: (bool v) => _change(() => t.enabled = v),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _text,
            focusNode: _focus,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.newline,
            decoration: const InputDecoration(
              labelText: 'الكلام اللي يمشي على الشاشة',
              hintText: 'مثال: اجتماع الساعة عشر في قاعة الاجتماعات',
              isDense: true,
            ),
            onChanged: (String v) {
              // The picture under the field reads the same object on its next
              // frame, so it moves with the words as they are typed.
              t.text = v;
              _saveAfterTyping();
            },
          ),
          const SizedBox(height: 10),
          TickerPreview(
            ticker: t,
            onMoved: (double x, double y) => setState(() {
              t.x = x;
              t.y = y;
            }),
            onMovedEnd: _saveNow,
          ),
          const SizedBox(height: 6),
          const Text(
            'اسحب الشريط على الصورة تحطه في أي مكان.',
            style: TextStyle(fontSize: 11, color: Brand.textSecondary),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              _label('مكانه'),
              const SizedBox(width: 8),
              for (final ({String label, double y}) spot
                  in <({String label, double y})>[
                    (label: 'فوق', y: 0.10),
                    (label: 'وسط', y: 0.50),
                    (label: 'تحت', y: 0.90),
                  ]) ...<Widget>[
                const SizedBox(width: 6),
                _choice(
                  label: spot.label,
                  on: (t.y - spot.y).abs() < 0.05,
                  onTap: () => _change(() => t.y = spot.y),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              _label('السرعة'),
              const Spacer(),
              Text(
                '${t.speed} بكسل/ثانية',
                style: const TextStyle(
                  fontSize: 11,
                  color: Brand.textSecondary,
                ),
              ),
            ],
          ),
          Slider(
            value: t.speed.toDouble().clamp(10, 400),
            min: 10,
            max: 400,
            divisions: 39,
            label: '${t.speed}',
            onChanged: (double v) => _change(() => t.speed = v.round()),
          ),
          Text(
            _runLine(t),
            style: const TextStyle(fontSize: 11, color: Brand.textSecondary),
          ),
          const SizedBox(height: 2),
          _folded(
            title: 'الشكل والخط',
            children: <Widget>[
              _label('اتجاه الحركة'),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _choice(
                      label: 'يمين ← شمال',
                      on: t.isRightToLeft,
                      onTap: () => _change(
                        () => t.direction = TickerDirection.rightToLeft,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _choice(
                      label: 'شمال ← يمين',
                      on: !t.isRightToLeft,
                      onTap: () => _change(
                        () => t.direction = TickerDirection.leftToRight,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  _label('لون الخلفية'),
                  const Spacer(),
                  const Text(
                    'بدون خلفية',
                    style: TextStyle(fontSize: 11, color: Brand.textSecondary),
                  ),
                  Switch(
                    value: t.noBackground,
                    onChanged: (bool v) => _change(() => t.noBackground = v),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Opacity(
                opacity: t.noBackground ? 0.4 : 1,
                child: IgnorePointer(
                  ignoring: t.noBackground,
                  child: _swatches(
                    colors: tickerBackgrounds,
                    selected: t.background,
                    onPick: (int c) => _change(() {
                      t.background = c;
                      t.noBackground = false;
                    }),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: t.noBackground
                      ? null
                      : () => _pickColor(t, background: true),
                  icon: const Icon(Icons.palette_outlined, size: 18),
                  label: const Text('لون تاني للخلفية'),
                ),
              ),
              const SizedBox(height: 10),
              _label('لون الكلام'),
              const SizedBox(height: 4),
              _swatches(
                colors: tickerTextColors,
                selected: t.textColor,
                onPick: (int c) => _change(() => t.textColor = c),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => _pickColor(t, background: false),
                  icon: const Icon(Icons.palette_outlined, size: 18),
                  label: const Text('لون تاني للكلام'),
                ),
              ),
              if (!t.noBackground && weakContrast(t.background, t.textColor))
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    'التباين ضعيف بين الخلفية ولون الكلام، والنص ممكن يتعب في '
                    'القراية. غامّق الخلفية أو افتح لون الكلام.',
                    style: TextStyle(fontSize: 11, color: Brand.amber),
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  _label('الخط عريض'),
                  const SizedBox(width: 8),
                  Switch(
                    value: t.bold,
                    onChanged: (bool v) => _change(() => t.bold = v),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'حروف أتخن، بتتقرا من آخر الأوضة.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Brand.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: tickerFonts.containsKey(t.fontFamily)
                          ? t.fontFamily
                          : Ticker.defaultFont,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'نوع الخط',
                        isDense: true,
                      ),
                      items: <DropdownMenuItem<String>>[
                        for (final MapEntry<String, String> f
                            in tickerFonts.entries)
                          DropdownMenuItem<String>(
                            value: f.key,
                            child: Text(
                              f.value,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                      ],
                      onChanged: (String? v) {
                        if (v == null) return;
                        _change(() => t.fontFamily = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 92,
                    child: Text(
                      'حجم ${t.fontSize}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Brand.textSecondary,
                      ),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
              Slider(
                value: t.fontSize
                    .toDouble()
                    .clamp(Ticker.minFontSize, Ticker.maxFontSize)
                    .toDouble(),
                min: Ticker.minFontSize.toDouble(),
                max: Ticker.maxFontSize.toDouble(),
                divisions: Ticker.maxFontSize - Ticker.minFontSize,
                label: '${t.fontSize}',
                onChanged: (double v) => _change(() => t.fontSize = v.round()),
              ),
              _label('عرض الشريط'),
              Slider(
                value: t.width.clamp(0.05, 1.0),
                min: 0.05,
                max: 1,
                divisions: 19,
                label: '${(t.width * 100).round()}%',
                onChanged: (double v) => _change(() => t.width = v),
              ),
              // A bar this narrow shows no words at all on the screen, which
              // reads as a broken screen. A hint, not a block.
              if (t.width < narrowTickerWidth)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    'العرض ده صغير أوي، النص مش هيبان',
                    style: TextStyle(fontSize: 11, color: Brand.amber),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _sending
                ? null
                : () async {
                    _saveNow();
                    setState(() => _sending = true);
                    final bool ok = await widget.onSend(t);
                    if (!mounted) return;
                    setState(() => _sending = false);
                    // A send that worked while the strip is switched off is
                    // not a failure, and saying «الشريط وقف» alone reads as
                    // one. The line says what happened and what to do.
                    final String reason = widget.onProblem?.call() ?? '';
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? (t.enabled
                                    ? 'الشريط ظهر على الشاشة'
                                    : 'الشريط مقفول: افتح تاب «العرض» وشغّل '
                                          '«شريط النص المتحرك» وبعدها ابعت.')
                              : (reason.isEmpty
                                    ? 'الشريط مش اتبعت. جرّب تاني، ولو فضل '
                                          'كده اتأكد إن الشاشة شغالة على نفس الشبكة.'
                                    : 'الشريط مش اتبعت: $reason'),
                        ),
                      ),
                    );
                  },
            style: FilledButton.styleFrom(backgroundColor: Brand.navy),
            icon: const Icon(Icons.campaign_outlined, size: 18),
            label: Text(_sending ? 'بيتبعت…' : 'ابعت الشريط للشاشة'),
          ),
        ],
      ),
    );
  }

  /// Opens the full colour picker, remembers what was picked, and saves.
  Future<void> _pickColor(Ticker t, {required bool background}) async {
    final int? picked = await showDialog<int>(
      context: context,
      builder: (BuildContext c) => ColorPickerDialog(
        current: background ? t.background : t.textColor,
        recent: t.recentColors,
        title: background ? 'لون خلفية الشريط' : 'لون كلام الشريط',
      ),
    );
    if (picked == null) return;
    _change(() {
      if (background) {
        t.background = picked;
        t.noBackground = false;
      } else {
        t.textColor = picked;
      }
      t.remember(picked);
    });
    _saveNow();
  }

  Widget _label(String text) => Text(
    text,
    style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
  );

  /// One line that opens into the settings that are set once and left alone.
  Widget _folded({required String title, required List<Widget> children}) {
    return Material(
      type: MaterialType.transparency,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 4),
          title: Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Brand.navy,
            ),
          ),
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice({
    required String label,
    required bool on,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? Brand.soft : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: on ? Brand.navy : Brand.hair),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            color: on ? Brand.navy : Brand.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _swatches({
    required List<int> colors,
    required int selected,
    required void Function(int color) onPick,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final int c in colors)
          GestureDetector(
            onTap: () => onPick(c),
            child: Container(
              width: 34,
              height: 30,
              decoration: BoxDecoration(
                color: Color(c),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: c == selected ? Brand.accent : Brand.hair,
                  width: c == selected ? 2.5 : 1,
                ),
              ),
              child: c == selected
                  ? Icon(
                      Icons.check,
                      size: 16,
                      color: Color(c).computeLuminance() > 0.6
                          ? Brand.navy
                          : Colors.white,
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

/// The colours the strip can be behind, and the colours its words can be.
const List<int> tickerBackgrounds = <int>[
  0xFF16293F,
  0xFF000000,
  0xFF1E3A5F,
  0xFFC62828,
  0xFF1B7F3B,
  0xFFE08A00,
  0xFFF5F7FA,
];
const List<int> tickerTextColors = <int>[
  0xFFFFFFFF,
  0xFF000000,
  0xFF16293F,
  0xFFE08A00,
  0xFFC62828,
];

/// The fonts a person can pick. The first is the one the program ships with,
/// so it looks the same on every machine; the rest are the ones every Windows
/// machine has.
const Map<String, String> tickerFonts = <String, String>{
  'Tajawal': 'Tajawal',
  'Almarai': 'Almarai',
  'NotoSansArabic': 'Noto Sans Arabic',
  'system': 'خط الجهاز',
  'Cairo': 'Cairo',
  'Changa': 'Changa',
  'ElMessiri': 'El Messiri',
  'ReemKufi': 'Reem Kufi',
  'Amiri': 'Amiri',
  'NotoKufiArabic': 'Noto Kufi Arabic',
  'NotoNaskhArabic': 'Noto Naskh Arabic',
  'Rubik': 'Rubik',
};
