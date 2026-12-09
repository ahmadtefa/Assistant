import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../tv/tv_controller.dart';
import 'theme.dart';

/// The pieces the two programs are drawn from.
///
/// They take plain data and callbacks, with no network in them, so the same
/// widgets are used on the real screens and in the screenshot tests.

// ---------------------------------------------------------------- status

/// The four states of the secretary, as pills. The chosen one is the only
/// white pill, with a green ring.
class StatusPills extends StatelessWidget {
  const StatusPills({super.key, required this.value, this.onTap});

  final SecretaryStatus value;
  final ValueChanged<SecretaryStatus>? onTap;

  static const List<SecretaryStatus> order = <SecretaryStatus>[
    SecretaryStatus.available,
    SecretaryStatus.busy,
    SecretaryStatus.meeting,
    SecretaryStatus.away,
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: order.map((SecretaryStatus s) {
        final bool active = s == value;
        return GestureDetector(
          onTap: onTap == null ? null : () => onTap!(s),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: active ? Colors.white : const Color(0xFFEDF1F6),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: active ? Brand.green : const Color(0xFFE1E7EF),
                width: active ? 1.6 : 1,
              ),
            ),
            child: Text(
              secretaryStatusLabels[s] ?? '',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: active ? Brand.navy : Brand.textSecondary,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// The line over the secretary's window: whether the network is up, how many
/// devices are on it, and the status pills.
class TopStrip extends StatelessWidget {
  const TopStrip({
    super.key,
    required this.online,
    required this.deviceCount,
    required this.status,
    this.onStatus,
  });

  final bool online;
  final int deviceCount;
  final SecretaryStatus status;
  final ValueChanged<SecretaryStatus>? onStatus;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: <Widget>[
          StatusPills(value: status, onTap: onStatus),
          const Spacer(),
          Text(
            'على الشبكة الداخلية',
            style: const TextStyle(fontSize: 14, color: Brand.textSecondary),
          ),
          const SizedBox(width: 8),
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: online ? Brand.green : Brand.mute,
            ),
          ),
          const SizedBox(width: 12),
          Container(width: 1, height: 18, color: Brand.hair),
          const SizedBox(width: 12),
          Text(
            online
                ? '${fmtDeviceCount(deviceCount)} متصل'
                : '0 مدير متصل',
            style: TextStyle(
              fontSize: 14,
              color: online ? Brand.textSecondary : Brand.mute,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- sidebar

class SideEntry {
  const SideEntry(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The window sidebar. The chosen item is a filled navy block.
class SideBar extends StatelessWidget {
  const SideBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    this.width = 200,
  });

  final List<SideEntry> items;
  final int index;
  final ValueChanged<int> onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                onTap: () => onTap(i),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: i == index ? Brand.navy : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    items[i].label,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: i == index ? Colors.white : Brand.navy,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- lists

/// The label of a device on screen: its name alone, and when two devices carry
/// the same name, the end of its id so they can be told apart instead of
/// looking like one device.
String deviceLabel(Device device, List<Device> all) {
  final String name = device.name.trim();
  final int same =
      all.where((Device d) => d.name.trim() == name).length;
  if (same <= 1) return name;
  final String tail = device.id.length > 4
      ? device.id.substring(device.id.length - 4)
      : device.id;
  return '$name ($tail)';
}

/// Whether another device has the same name as this one.
bool deviceNameIsShared(Device device, List<Device> all) =>
    all.where((Device d) => d.name.trim() == device.name.trim()).length > 1;

/// One device in the list beside a conversation.
class DeviceTile extends StatelessWidget {
  const DeviceTile({
    super.key,
    required this.name,
    required this.subtitle,
    this.letter,
    this.online = false,
    this.unread = 0,
    this.selected = false,
    this.onTap,
  });

  final String name;
  final String subtitle;
  final String? letter;
  final bool online;
  final int unread;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String initial = (letter == null || letter!.isEmpty)
        ? (name.isEmpty ? '؟' : name.substring(0, 1))
        : letter!;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEAF1FB) : Colors.white,
          border: Border(
            bottom: BorderSide(color: Brand.hair),
            right: BorderSide(
              color: selected ? Brand.navy : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 19,
              backgroundColor: const Color(0xFFDCE6F3),
              child: Text(
                initial,
                style: const TextStyle(
                  color: Brand.navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Brand.navy,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: <Widget>[
                      if (online) ...<Widget>[
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Brand.green,
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          subtitle,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Brand.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (unread > 0)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Brand.navy,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$unread',
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A small coloured label, used for statuses and answers.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.text, required this.color, this.bg});

  final String text;
  final Color color;
  final Color? bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: bg ?? color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ conversation

/// The day line inside a thread.
class DateDivider extends StatelessWidget {
  const DateDivider(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFFE9EDF3),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          text,
          style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
        ),
      ),
    );
  }
}

/// One line that says a bell call happened in this conversation.
class BellLine extends StatelessWidget {
  const BellLine({
    super.key,
    required this.name,
    this.answer,
    this.missed = false,
    this.at,
  });

  final String name;
  final String? answer;

  /// Nobody answered this call and it is too old to still ring.
  final bool missed;
  final String? at;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Brand.hair),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              missed ? 'استدعاء فات من $name' : 'استدعاء من $name',
              style: TextStyle(
                fontSize: 13,
                color: missed ? Brand.amber : Brand.textSecondary,
              ),
            ),
            if (answer != null) ...<Widget>[
              const SizedBox(width: 10),
              StatusChip(text: answer!, color: Brand.green),
            ],
            if (missed && at != null) ...<Widget>[
              const SizedBox(width: 10),
              StatusChip(text: fmtTime(at!), color: Brand.amber),
            ],
          ],
        ),
      ),
    );
  }
}

/// The file row inside a message: a type badge, the name and the size.
class FileRow extends StatelessWidget {
  const FileRow({super.key, required this.name, required this.size, this.mime, this.onTap});

  final String name;
  final int? size;
  final String? mime;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String ext = (name.contains('.')
            ? name.split('.').last
            : (mime ?? '').split('/').last)
        .toUpperCase();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Brand.hair),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: Brand.navy,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                ext.length > 4 ? ext.substring(0, 4) : ext,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: Brand.navy),
              ),
            ),
            if (fmtSize(size).isNotEmpty) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                fmtSize(size),
                style: const TextStyle(fontSize: 11, color: Brand.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One message bubble. The device's own messages are navy with white text.
class Bubble extends StatelessWidget {
  const Bubble({
    super.key,
    required this.message,
    required this.mine,
    this.showSender = false,
    this.onOpenFile,
    this.amber = false,
    this.delivered = false,
    this.read = false,
    this.blocked = false,
  });

  final ChatMessage message;
  final bool mine;
  final bool showSender;
  final VoidCallback? onOpenFile;
  final bool amber;

  /// The other side confirmed it stored this message.
  final bool delivered;

  /// The other side opened the conversation and saw this message.
  final bool read;

  /// The other device is stopped, so this message cannot reach it at all.
  final bool blocked;

  @override
  Widget build(BuildContext context) {
    final Color bg = amber
        ? Colors.white
        : (mine ? Brand.navy : Colors.white);
    final Color fg = amber
        ? Brand.navy
        : (mine ? Colors.white : Brand.navy);
    return Align(
      alignment: mine ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
        constraints: const BoxConstraints(maxWidth: 460),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: amber ? Brand.amberLine : (mine ? Brand.navy : Brand.hair),
          ),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (showSender && !mine && message.fromName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  message.fromName,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: amber ? Brand.amber : Brand.navy,
                  ),
                ),
              ),
            if (message.text.isNotEmpty)
              Text(
                message.text,
                style: TextStyle(fontSize: 15, color: fg),
              ),
            if (message.hasFile) ...<Widget>[
              const SizedBox(height: 6),
              FileRow(
                name: message.fileName ?? 'ملف',
                size: message.fileSize,
                mime: message.fileMime,
                onTap: onOpenFile,
              ),
            ],
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  fmtTime(message.at),
                  style: TextStyle(
                    fontSize: 11,
                    color: mine && !amber ? Colors.white70 : Brand.mute,
                  ),
                ),
                if (mine && blocked)
                  Padding(
                    padding: const EdgeInsets.only(left: 5),
                    child: Text(
                      'الجهاز موقوف',
                      style: TextStyle(
                        fontSize: 11,
                        color: mine && !amber ? Colors.white70 : Brand.amber,
                      ),
                    ),
                  )
                else if (mine && !amber) ...<Widget>[
                  const SizedBox(width: 5),
                  MessageTicks(delivered: delivered, read: read),
                ],
              ],
            ),
            if (wasSentLate(message))
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'اتبعتت متأخرة',
                  style: TextStyle(
                    fontSize: 11,
                    color: mine && !amber ? Colors.white70 : Brand.amber,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One tick when the message left this device, two when the other device has
/// it, and two in blue when the other device opened the conversation.
class MessageTicks extends StatelessWidget {
  const MessageTicks({
    super.key,
    required this.delivered,
    required this.read,
  });

  final bool delivered;
  final bool read;

  @override
  Widget build(BuildContext context) {
    if (read) {
      return const Icon(Icons.done_all, size: 15, color: Color(0xFF8FD3FF));
    }
    if (delivered) {
      return const Icon(Icons.done_all, size: 15, color: Colors.white70);
    }
    return const Icon(Icons.done, size: 15, color: Colors.white54);
  }
}

/// The same marks on an announcement card, in the card's own colours.
class AnnouncementTicks extends StatelessWidget {
  const AnnouncementTicks({
    super.key,
    required this.delivered,
    required this.read,
  });

  final bool delivered;
  final bool read;

  @override
  Widget build(BuildContext context) {
    if (read) {
      return const Icon(Icons.done_all, size: 15, color: Brand.green);
    }
    if (delivered) {
      return const Icon(Icons.done_all, size: 15, color: Brand.mute);
    }
    return const Icon(Icons.done, size: 15, color: Brand.mute);
  }
}

/// The row of ready-made phrases.
class PhraseChips extends StatelessWidget {
  const PhraseChips({super.key, required this.phrases, required this.onTap});

  final List<String> phrases;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: phrases
          .map(
            (String p) => GestureDetector(
              onTap: () => onTap(p),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF1F6),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  p,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: Brand.navy,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
  }
}

/// The writing box at the bottom of a conversation, the way a phone chat
/// works: full width, sitting on the bottom edge, growing as the text grows.
class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSend,
    this.onAttach,
    this.phrases = const <String>[],
    this.onPhrase,
    this.amber = false,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onSend;
  final VoidCallback? onAttach;
  final List<String> phrases;
  final ValueChanged<String>? onPhrase;
  final bool amber;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(Composer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  /// The send button is only alive when there is something to send.
  void _onTextChanged() {
    final bool hasText = widget.controller.text.trim().isNotEmpty;
    if (hasText != _hasText) setState(() => _hasText = hasText);
  }

  bool _hasText = false;

  @override
  Widget build(BuildContext context) {
    final Color sendColor = widget.amber ? Brand.amber : Brand.navy;
    return Container(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (widget.phrases.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                child: PhraseChips(
                  phrases: widget.phrases,
                  onTap: (String p) {
                    widget.controller.text = p;
                    widget.onPhrase?.call(p);
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F5F8),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: Brand.hair),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          if (widget.onAttach != null)
                            IconButton(
                              onPressed: widget.onAttach,
                              tooltip: 'ملف أو صورة',
                              icon: const Icon(Icons.attach_file, size: 20),
                              color: Brand.textSecondary,
                            ),
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 11),
                              child: TextField(
                                controller: widget.controller,
                                minLines: 1,
                                maxLines: 6,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                style: const TextStyle(
                                  fontFamily: Brand.family,
                                  fontSize: 15,
                                  height: 1.35,
                                  color: Brand.navy,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  border: InputBorder.none,
                                  hintText: widget.hint,
                                  hintStyle: const TextStyle(
                                    fontFamily: Brand.family,
                                    fontSize: 14,
                                    color: Brand.mute,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: Material(
                      color: _hasText ? sendColor : const Color(0xFFDCE3EC),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: widget.onSend,
                        child: Icon(
                          Icons.send,
                          size: 21,
                          color: _hasText ? Colors.white : Brand.mute,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- bell, status

/// The bell as the manager sees it: a navy circle inside a card.
/// Messages held while the line is down: they are not lost, they are waiting,
/// and the owner can push them again himself.
class PendingBar extends StatelessWidget {
  const PendingBar({super.key, required this.count, this.onRetry});

  final int count;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Brand.amberSoft,
      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      child: Row(
        children: <Widget>[
          const Icon(Icons.schedule, size: 16, color: Brand.amber),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              count == 1
                  ? 'رسالة مستنية الاتصال، هتتبعت لوحدها'
                  : '$count رسايل مستنية الاتصال، هتتبعت لوحدها',
              style: const TextStyle(fontSize: 12, color: Brand.navy),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: const Text('جرب تاني'),
            ),
        ],
      ),
    );
  }
}

class BellCard extends StatelessWidget {
  const BellCard({
    super.key,
    required this.enabled,
    required this.onTap,
    this.caption = 'ضغطة واحدة',
    this.waitingText,
  });

  final bool enabled;
  final VoidCallback? onTap;
  final String caption;
  final String? waitingText;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        children: <Widget>[
          GestureDetector(
            onTap: enabled ? onTap : null,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: enabled ? Brand.navy : const Color(0xFFB9C2CE),
              ),
              child: const Icon(
                Icons.notifications_active,
                size: 62,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            waitingText ?? 'الجرس',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: waitingText == null ? 22 : 19,
              fontWeight: FontWeight.w700,
              color: enabled ? Brand.navy : Brand.mute,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            caption,
            style: const TextStyle(fontSize: 13, color: Brand.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// «حالة السكرتاريا» card on the manager's screen.
class SecretaryStatusCard extends StatelessWidget {
  const SecretaryStatusCard({super.key, required this.status});

  final SecretaryStatus status;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'حالة السكرتاريا',
            style: TextStyle(fontSize: 13, color: Brand.textSecondary),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor(status.name),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                secretaryStatusLabels[status] ?? '',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Brand.navy,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The secretary's own card on the manager's screen, with the way in to her
/// conversation.
class SecretaryCard extends StatelessWidget {
  const SecretaryCard({
    super.key,
    required this.name,
    required this.online,
    this.onTap,
  });

  final String name;
  final bool online;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Brand.hair),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'السكرتاريا',
              style: TextStyle(fontSize: 12.5, color: Brand.textSecondary),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 20,
                  backgroundColor: const Color(0xFFDCE6F3),
                  child: Text(
                    name.isEmpty ? '؟' : name.substring(0, 1),
                    style: const TextStyle(
                      color: Brand.navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Brand.navy,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: online ? Brand.green : Brand.mute,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            online ? 'متصل' : 'مش متصل دلوقتي',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: online ? Brand.green : Brand.mute,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left, color: Brand.mute),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- messages

/// The red line that says the connection is cut.
class DisconnectedBanner extends StatelessWidget {
  const DisconnectedBanner({
    super.key,
    required this.title,
    required this.subtitle,
    this.busy = true,
  });

  final String title;
  final String subtitle;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Brand.dangerSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF5C2C2)),
      ),
      child: Row(
        children: <Widget>[
          if (busy)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: Brand.danger,
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Brand.danger,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Brand.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A small pill in the title bar that says how the line is.
class HeaderPill extends StatelessWidget {
  const HeaderPill({super.key, required this.text, required this.color, this.bg});

  final String text;
  final Color color;
  final Color? bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: bg ?? color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ tables

/// One column of a small table.
class TableColumn {
  const TableColumn(this.label, this.flex);
  final String label;
  final int flex;
}

/// A table with a light header row, as on the visitors and appointments
/// screens.
class SimpleTable extends StatelessWidget {
  const SimpleTable({
    super.key,
    required this.columns,
    required this.rows,
  });

  final List<TableColumn> columns;
  final List<List<Widget>> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        children: <Widget>[
          Container(
            color: const Color(0xFFF3F6FA),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: <Widget>[
                for (final TableColumn c in columns)
                  Expanded(
                    flex: c.flex,
                    child: Text(
                      c.label,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Brand.navy,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          for (int i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: i == 0 ? Colors.transparent : Brand.hair,
                  ),
                ),
              ),
              child: Row(
                children: <Widget>[
                  for (int c = 0; c < columns.length; c++)
                    Expanded(
                      flex: columns[c].flex,
                      child: rows[i].length > c
                          ? rows[i][c]
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A section title with a rule under it.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: Brand.navy,
        ),
      ),
    );
  }
}

/// The reception screen card: one screen on the office network, the bell on
/// it, and the state of the call.
///
/// The screen is a server on the local network. This card is what the manager
/// program and the secretary program both show for it.
class TvScreenCard extends StatelessWidget {
  const TvScreenCard({
    super.key,
    required this.screenName,
    required this.paired,
    required this.state,
    this.answeredAt,
    this.problem,
    this.onPair,
    this.onRing,
    this.onAnswer,
    this.onUnpair,
    this.showCall = true,
  });

  final String screenName;
  final bool paired;
  final TvCallState state;
  final String? answeredAt;
  final String? problem;
  final VoidCallback? onPair;
  final VoidCallback? onRing;
  final VoidCallback? onAnswer;

  /// Lets the screen go so a new code can be typed: the token this program
  /// kept is dropped from the device.
  final VoidCallback? onUnpair;

  /// False when the bell belongs to the office call: the call and the reply are
  /// then shown in the messages page like every other call, and this card is
  /// only about the screen itself. True when the screen is rung on its own
  /// because the secretary is not on the network.
  final bool showCall;

  @override
  Widget build(BuildContext context) {
    final bool ringing = showCall && state == TvCallState.ringing;
    final TvCallState shown = showCall ? state : TvCallState.idle;
    final String line = switch (shown) {
      TvCallState.ringing => 'الاستدعاء ظاهر على الشاشة',
      TvCallState.answered => 'اترد على الاستدعاء',
      TvCallState.missed => 'استدعاء فات',
      TvCallState.idle => paired ? 'جاهزة للاستدعاء' : 'مش مقترنة',
    };
    final Color lineColor = switch (shown) {
      TvCallState.ringing => Brand.amber,
      TvCallState.answered => Brand.green,
      TvCallState.missed => Brand.amber,
      TvCallState.idle => Brand.textSecondary,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ringing ? Brand.amber : Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.tv, size: 22, color: Brand.navy),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'شاشة الريسبشن',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Brand.navy,
                      ),
                    ),
                    Text(
                      screenName,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Brand.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              StatusChip(text: line, color: lineColor),
            ],
          ),
          if (showCall && answeredAt != null && state == TvCallState.answered)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'وقت الرد $answeredAt',
                style: const TextStyle(fontSize: 11, color: Brand.mute),
              ),
            ),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                problem!,
                style: const TextStyle(fontSize: 12, color: Brand.danger),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              if (!paired)
                Expanded(
                  child: OutlinedButton(
                    onPressed: onPair,
                    child: const Text('اقتران بالكود'),
                  ),
                )
              else if (ringing)
                Expanded(
                  child: FilledButton(
                    onPressed: onAnswer,
                    child: const Text('الرد على الاستدعاء'),
                  ),
                )
              else if (onRing != null)
                Expanded(
                  child: FilledButton(
                    onPressed: onRing,
                    child: const Text('الجرس'),
                  ),
                ),
              if (paired && onUnpair != null) ...<Widget>[
                const SizedBox(width: 6),
                TextButton(
                  onPressed: onUnpair,
                  child: const Text(
                    'إلغاء الربط',
                    style: TextStyle(fontSize: 12, color: Brand.danger),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
