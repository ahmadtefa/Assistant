import 'package:flutter/material.dart';

import '../presentation/playlist.dart';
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
                OutlinedButton.icon(
                  onPressed: list.items.isEmpty ? null : onSplit,
                  icon: const Icon(Icons.grid_view, size: 18),
                  label: const Text('قسّم على أجزاء'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: list.items.isEmpty ? null : onSingleImage,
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
                      list.layout = one.layout;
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
                          list.slots.add(PlaylistSlot(
                            id: 'slot-${list.slots.length + 1}',
                          ));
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
          Row(
            children: <Widget>[
              _chip(
                label: 'صور',
                on: images,
                onTap: () {
                  slot.kind = SlotKind.images;
                  onChanged();
                },
              ),
              const SizedBox(width: 6),
              _chip(
                label: 'فيديو',
                on: !images,
                onTap: () {
                  slot.kind = SlotKind.video;
                  onChanged();
                },
              ),
              const SizedBox(width: 10),
              _chip(
                label: 'يعرض اللي بعده',
                on: slot.play == SlotPlay.next,
                onTap: () {
                  slot.play = SlotPlay.next;
                  onChanged();
                },
              ),
              const SizedBox(width: 6),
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
                  slot.fit == SlotFit.cover ? 'يملا الجزء' : 'يبان كامل',
                  style: const TextStyle(fontSize: 11, color: Brand.mute),
                ),
              ],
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
