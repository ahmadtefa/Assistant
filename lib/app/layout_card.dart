import 'dart:io';

import 'package:flutter/material.dart';

import '../presentation/playlist.dart';
import 'color_picker.dart';
import 'theme.dart';

/// The show's parts: what each part of the screen shows, how it behaves, and
/// how the parts sit next to each other.
///
/// Every part has its own files and its own timer, which is what the screen
/// plays. When there are no parts, the screen lays the files out by itself and
/// this card offers to split them.
class LayoutCard extends StatelessWidget {
  const LayoutCard({
    super.key,
    required this.playlist,
    required this.onChanged,
    required this.onAddFiles,
    required this.onSplit,
    required this.onSingleImage,
    this.onAddMedia,
    this.onNote,
  });

  final Playlist playlist;

  /// Called after anything changes: the program redraws and writes the show.
  final VoidCallback onChanged;

  /// Opens the file picker for one part.
  final Future<void> Function(PlaylistSlot slot) onAddFiles;

  /// Splits the files the person already added into parts.
  final VoidCallback onSplit;

  /// One picture on the whole screen, and nothing else.
  final VoidCallback onSingleImage;

  /// Opens the file picker for the whole show. Pressing a part button on a
  /// show with no files lands here, so the person is never told to split
  /// files he has no way to add.
  final VoidCallback? onAddMedia;

  /// Says out loud what left a part when its kind changed.
  final void Function(String)? onNote;

  @override
  Widget build(BuildContext context) {
    final Playlist list = playlist;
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
                  'التقسيمة',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                  ),
                ),
              ),
              Text(
                list.usesSlots ? '${list.slots.length} أجزاء' : 'تلقائي',
                style: const TextStyle(fontSize: 12, color: Brand.mute),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: <Widget>[
              const Text(
                'لون الخلفية',
                style: TextStyle(fontSize: 12, color: Brand.textSecondary),
              ),
              const SizedBox(width: 8),
              Container(
                width: 24,
                height: 18,
                decoration: BoxDecoration(
                  color: Color(list.background),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Brand.hair),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _pickBackground(context),
                icon: const Icon(Icons.palette_outlined, size: 16),
                label: const Text('لون تاني'),
              ),
            ],
          ),
          Row(
            children: <Widget>[
              const Text(
                'ظل حوالين الأجزاء',
                style: TextStyle(fontSize: 12, color: Brand.textSecondary),
              ),
              const Spacer(),
              Switch(
                value: list.slotShadow,
                onChanged: (bool v) {
                  list.slotShadow = v;
                  onChanged();
                },
              ),
            ],
          ),
          Row(
            children: <Widget>[
              const Text(
                'رن الجرس',
                style: TextStyle(fontSize: 12, color: Brand.textSecondary),
              ),
              const Spacer(),
              Switch(
                value: list.ringEnabled,
                onChanged: (bool v) {
                  list.ringEnabled = v;
                  onChanged();
                },
              ),
            ],
          ),
          if (list.ringEnabled)
            Row(
              children: <Widget>[
                const Text(
                  'مستوى الصوت',
                  style: TextStyle(fontSize: 12, color: Brand.textSecondary),
                ),
                Expanded(
                  child: Slider(
                    value: list.ringVolume.clamp(0, 100).toDouble(),
                    max: 100,
                    divisions: 10,
                    label: '${list.ringVolume}%',
                    onChanged: (double v) {
                      list.ringVolume = v.round();
                      onChanged();
                    },
                  ),
                ),
                SizedBox(
                  width: 42,
                  child: Text(
                    '${list.ringVolume}%',
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Brand.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          _preview(list),
          if (list.singleImage) ...<Widget>[
            const Text(
              'وضع صورة واحدة: صورة واحدة ملء الشاشة، ومفيش أجزاء تانية.',
              style: TextStyle(fontSize: 12, color: Brand.textSecondary),
            ),
            const SizedBox(height: 8),
            if (list.slots.isNotEmpty)
              _slotCard(context, list, list.slots.first, 0),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  list.singleImage = false;
                  onChanged();
                },
                child: const Text('رجّع للتقسيمة'),
              ),
            ),
          ] else if (!list.usesSlots) ...<Widget>[
            const Text(
              'الشاشة بتقسّم الملفات لوحدها حسب عددها. لو عايز كل جزء بنوعه '
              'وسرعته، اضغط «قسّم على أجزاء».',
              style: TextStyle(fontSize: 12, color: Brand.textSecondary),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                // Both stay live from the first moment. On a show with no
                // files they open the picker instead, because a button that
                // does nothing leaves him with no way in.
                OutlinedButton.icon(
                  onPressed: list.items.isEmpty
                      ? (onAddMedia ?? onSplit)
                      : onSplit,
                  icon: const Icon(Icons.grid_view, size: 18),
                  label: const Text('قسّم على أجزاء'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: list.items.isEmpty
                      ? (onAddMedia ?? onSingleImage)
                      : onSingleImage,
                  icon: const Icon(Icons.crop_original, size: 18),
                  label: const Text('صورة واحدة'),
                ),
              ],
            ),
          ] else ...<Widget>[
            _label('شكل التقسيمة'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final ({PlaylistLayout layout, String label}) one
                    in <({PlaylistLayout layout, String label})>[
                      (layout: PlaylistLayout.single, label: 'واحد كبير'),
                      (layout: PlaylistLayout.pair, label: 'أعمدة'),
                      (layout: PlaylistLayout.grid, label: 'شبكة'),
                      (layout: PlaylistLayout.wall, label: 'صفوف'),
                    ])
                  _chip(
                    label: one.label,
                    on: list.layout == one.layout,
                    onTap: () {
                      // A show with no parts gets them from the files it has,
                      // so the arrangement reaches the screen instead of the
                      // old fixed template with its empty panes.
                      list.chooseArrangement(one.layout);
                      onChanged();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            for (int i = 0; i < list.slots.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _slotCard(context, list, list.slots[i], i),
              ),
            Row(
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: list.slots.length >= 6
                      ? null
                      : () {
                          list.slots.add(PlaylistSlot(id: list.nextSlotId()));
                          onChanged();
                        },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('جزء جديد'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onSingleImage,
                  child: const Text('صورة واحدة'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _slotCard(
    BuildContext context,
    Playlist list,
    PlaylistSlot slot,
    int index,
  ) {
    final bool images = slot.kind == SlotKind.images;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Brand.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                'جزء ${index + 1}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Brand.navy,
                ),
              ),
              const Spacer(),
              Text(
                '${slot.files.length} ملف',
                style: const TextStyle(fontSize: 11, color: Brand.mute),
              ),
              IconButton(
                tooltip: 'شيل الجزء',
                onPressed: () {
                  list.slots.remove(slot);
                  onChanged();
                },
                icon: const Icon(Icons.close, size: 16),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              _chip(
                label: 'صور',
                on: images,
                onTap: () => _turn(slot, SlotKind.images, 'صور'),
              ),
              _chip(
                label: 'فيديو',
                on: !images,
                onTap: () => _turn(slot, SlotKind.video, 'فيديو'),
              ),
              _chip(
                label: 'يعرض اللي بعده',
                on: slot.play == SlotPlay.next,
                onTap: () {
                  slot.play = SlotPlay.next;
                  onChanged();
                },
              ),
              _chip(
                label: 'يتكرر',
                on: slot.play == SlotPlay.repeat,
                onTap: () {
                  slot.play = SlotPlay.repeat;
                  onChanged();
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (images)
            Row(
              children: <Widget>[
                const Text(
                  'كل',
                  style: TextStyle(fontSize: 12, color: Brand.textSecondary),
                ),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  value: _nearestInterval(slot.intervalMs),
                  underline: const SizedBox.shrink(),
                  items: <DropdownMenuItem<int>>[
                    for (final int seconds in <int>[3, 5, 10, 15, 30, 60])
                      DropdownMenuItem<int>(
                        value: seconds * 1000,
                        child: Text(
                          '$seconds ثانية',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                  onChanged: (int? v) {
                    if (v == null) return;
                    slot.intervalMs = v;
                    onChanged();
                  },
                ),
                const Spacer(),
                Text(
                  list.fitFor(index) == SlotFit.cover
                      ? 'يملا الجزء'
                      : 'يبان كامل',
                  style: const TextStyle(fontSize: 11, color: Brand.mute),
                ),
              ],
            ),
          if (images)
            Row(
              children: <Widget>[
                _label('الحجم'),
                const SizedBox(width: 8),
                _chip(
                  label: 'تلقائي',
                  on: slot.fitAuto,
                  onTap: () {
                    slot.fitAuto = true;
                    onChanged();
                  },
                ),
                const SizedBox(width: 6),
                _chip(
                  label: 'يبان كامل',
                  on: !slot.fitAuto && slot.fit == SlotFit.contain,
                  onTap: () {
                    slot.fitAuto = false;
                    slot.fit = SlotFit.contain;
                    onChanged();
                  },
                ),
                const SizedBox(width: 6),
                _chip(
                  label: 'يملا الجزء',
                  on: !slot.fitAuto && slot.fit == SlotFit.cover,
                  onTap: () {
                    slot.fitAuto = false;
                    slot.fit = SlotFit.cover;
                    onChanged();
                  },
                ),
              ],
            ),
          if (images && slot.fitAuto)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'تلقائي: الصورة اللي مقاسها زي الجزء بتملاه، وغيرها بتبان كاملة '
                'والحواف الفاضية سودة.',
                style: const TextStyle(fontSize: 11, color: Brand.mute),
              ),
            ),
          if (slot.files.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'مفيش ملفات في الجزء ده.',
                style: TextStyle(fontSize: 12, color: Brand.mute),
              ),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: <Widget>[
                for (final String path in List<String>.of(slot.files))
                  InputChip(
                    label: Text(
                      baseName(path),
                      style: const TextStyle(fontSize: 11),
                    ),
                    onDeleted: () {
                      slot.files.remove(path);
                      onChanged();
                    },
                  ),
              ],
            ),
          if (images && slot.files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'اللفة ${slot.loopSeconds} ثانية، وبعد آخر صورة بيرجع للأولى '
                '(بيبدأ من «${baseName(slot.files[slot.imageIndexAt(0)])}»).',
                style: const TextStyle(fontSize: 11, color: Brand.mute),
              ),
            ),
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => onAddFiles(slot),
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
              label: Text(images ? 'ضيف صور للجزء' : 'ضيف فيديو للجزء'),
            ),
          ),
        ],
      ),
    );
  }

  /// Turns one part into pictures or video and says what left it, so the
  /// person is never left with a send that stops for a reason he cannot see.
  void _turn(PlaylistSlot slot, SlotKind kind, String name) {
    final int left = playlist.setSlotKind(slot, kind);
    onChanged();
    if (left == 0) return;
    final String what = kind == SlotKind.video ? 'الصور' : 'الفيديوهات';
    final String from = kind == SlotKind.video ? 'صور' : 'فيديو';
    onNote?.call(
      '$what اللي كانت في الجزء ده اتشالت لما حوّلته ل$name، '
      'لأن الجزء بيعرض $name بس مش $from.',
    );
  }

  /// The menu shows the nearest choice it offers, so a saved value the menu
  /// does not have still reads as something a person picked.
  int _nearestInterval(int intervalMs) {
    const List<int> choices = <int>[3000, 5000, 10000, 15000, 30000, 60000];
    int best = choices.first;
    int gap = (choices.first - intervalMs).abs();
    for (final int one in choices) {
      final int d = (one - intervalMs).abs();
      if (d < gap) {
        gap = d;
        best = one;
      }
    }
    return best;
  }

  /// A small picture of the arrangement, so the colour behind the parts and
  /// the shadow are seen before the show goes to the screen.
  /// One part of the picture of the show: the first file of that part, fitted
  /// the way the screen fits it, so what is seen here is what is sent.
  Widget _cell(Playlist list, int index) {
    final bool hasSlot = list.slots.isNotEmpty && index < list.slots.length;
    final PlaylistSlot? slot = hasSlot ? list.slots[index] : null;
    final SlotFit fit = hasSlot ? list.fitFor(index) : SlotFit.contain;
    String? path;
    if (slot != null && slot.files.isNotEmpty) {
      path = slot.files.first;
    } else if (!list.usesSlots && list.items.isNotEmpty) {
      final MediaItem first = list.items.first;
      if (first.kind == MediaKind.image) path = first.path;
    }
    final bool picture = path != null && File(path).existsSync();
    return Container(
      clipBehavior: picture ? Clip.antiAlias : Clip.none,
      decoration: BoxDecoration(
        color: picture ? Colors.black : Brand.soft,
        borderRadius: BorderRadius.circular(4),
        boxShadow: list.slotShadow
            ? const <BoxShadow>[
                BoxShadow(
                  color: Color(0x55000000),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: picture
          ? Image.file(
              File(path),
              fit: fit == SlotFit.cover ? BoxFit.cover : BoxFit.contain,
            )
          : null,
    );
  }

  Widget _preview(Playlist list) {
    // The boxes come from the same rule the screen is told, so the picture of
    // the show is the show.
    final int columns = list.slotColumns;
    final int rows = list.slotRows;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: Color(list.background),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Brand.hair),
        ),
        padding: EdgeInsets.all((list.gap / 4).clamp(1, 8)),
        child: Column(
          children: <Widget>[
            for (int r = 0; r < rows; r++) ...<Widget>[
              if (r > 0) SizedBox(height: (list.gap / 4).clamp(1, 8)),
              Expanded(
                child: Row(
                  children: <Widget>[
                    for (int c = 0; c < columns; c++) ...<Widget>[
                      if (c > 0) SizedBox(width: (list.gap / 4).clamp(1, 8)),
                      // A row that is not full leaves its empty half as
                      // background, exactly as the screen does.
                      if (r * columns + c <
                          (list.slots.isEmpty ? 1 : list.slots.length))
                        Expanded(child: _cell(list, r * columns + c))
                      else
                        const Spacer(),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The colour behind the parts and between them, chosen with the same
  /// full picker the strip uses.
  Future<void> _pickBackground(BuildContext context) async {
    final int? picked = await showDialog<int>(
      context: context,
      builder: (BuildContext c) => ColorPickerDialog(
        current: playlist.background,
        title: 'لون خلفية الشاشة',
      ),
    );
    if (picked == null) return;
    playlist.background = picked;
    onChanged();
  }

  Widget _label(String text) => Text(
    text,
    style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
  );

  Widget _chip({
    required String label,
    required bool on,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
        decoration: BoxDecoration(
          color: on ? Brand.soft : Colors.white,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: on ? Brand.navy : Brand.hair),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            color: on ? Brand.navy : Brand.textSecondary,
          ),
        ),
      ),
    );
  }
}
