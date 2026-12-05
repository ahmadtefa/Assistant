import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import 'theme.dart';
import 'widgets.dart';

/// One conversation on its own screen.
///
/// The same screen is used for a private talk between two devices and for the
/// general announcements that reach every device. The announcements are the
/// only place where the sender's name is shown, because there everybody is
/// talking to everybody.
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.listenable,
    required this.messages,
    required this.selfId,
    required this.onSend,
    this.onAttach,
    this.onOpenFile,
    this.onOpen,
    this.online = true,
    this.readOnly = false,
    this.showSenderNames = false,
    this.phrases = const <String>[],
    this.hint = 'اكتب رسالة...',
  });

  final String title;
  final String subtitle;
  final Listenable listenable;
  final List<ChatMessage> Function() messages;
  final String selfId;
  final Future<void> Function(String text) onSend;
  final Future<void> Function()? onAttach;
  final Future<void> Function(ChatMessage message)? onOpenFile;
  final VoidCallback? onOpen;
  final bool online;

  /// The announcements take no replies: everybody may post, nobody answers
  /// inside them.
  final bool readOnly;
  final bool showSenderNames;
  final List<String> phrases;
  final String hint;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final TextEditingController _composer = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_markRead);
    widget.onOpen?.call();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_markRead);
    _composer.dispose();
    super.dispose();
  }

  /// A message that arrives while the conversation is open is seen at once.
  /// Marking again what is already marked does nothing.
  void _markRead() => widget.onOpen?.call();

  Future<void> _send(String text) async {
    final String clean = text.trim();
    if (clean.isEmpty) return;
    _composer.clear();
    await widget.onSend(clean);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(widget.title),
            Text(
              widget.subtitle,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: Color(0xFFCBD8EA),
              ),
            ),
          ],
        ),
      ),
      body: AnimatedBuilder(
        animation: widget.listenable,
        builder: (BuildContext context, Widget? _) {
          final List<ChatMessage> messages = widget.messages();
          return Column(
            children: <Widget>[
              if (!widget.online)
                Container(
                  width: double.infinity,
                  color: Brand.danger.withValues(alpha: 0.12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: const Text(
                    'الاتصال مقطوع. الرسائل بتتحفظ وهتتبعت لوحدها أول ما '
                    'الاتصال يرجع.',
                    style: TextStyle(fontSize: 13, color: Brand.danger),
                  ),
                ),
              Expanded(
                child: messages.isEmpty
                    ? EmptyHint(
                        icon: Icons.forum_outlined,
                        title: 'مفيش رسائل',
                        hint: widget.readOnly
                            ? 'لسه محدش كتب إعلان. أول إعلان هيوصل لكل الأجهزة.'
                            : 'ابعت أول رسالة.',
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(12),
                        itemCount: messages.length,
                        itemBuilder: (BuildContext c, int i) {
                          final ChatMessage m =
                              messages[messages.length - 1 - i];
                          return _bubble(m);
                        },
                      ),
              ),
              if (!widget.readOnly)
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (widget.phrases.isNotEmpty)
                        QuickChips(
                          phrases: widget.phrases,
                          onTap: (String p) => _composer.text = p,
                        ),
                      if (widget.phrases.isNotEmpty) const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          if (widget.onAttach != null)
                            IconButton(
                              tooltip: 'إرفاق ملف أو صورة',
                              onPressed: () => widget.onAttach!(),
                              icon: const Icon(Icons.attach_file),
                            ),
                          Expanded(
                            child: TextField(
                              controller: _composer,
                              textInputAction: TextInputAction.send,
                              onSubmitted: _send,
                              decoration: InputDecoration(hintText: widget.hint),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => _send(_composer.text),
                            child: const Text('إرسال'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _bubble(ChatMessage m) {
    final bool mine = m.fromId == widget.selfId;
    return Align(
      alignment: mine ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: mine ? Brand.soft : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Brand.hair),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (widget.showSenderNames && !mine && m.fromName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  m.fromName,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                  ),
                ),
              ),
            if (m.text.isNotEmpty)
              Text(m.text, style: const TextStyle(fontSize: 15)),
            if (m.hasFile) ...<Widget>[
              const SizedBox(height: 6),
              AttachmentRow(
                message: m,
                onOpen: widget.onOpenFile == null
                    ? null
                    : () => widget.onOpenFile!(m),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              fmtTime(m.at),
              style: const TextStyle(fontSize: 11, color: Brand.mute),
            ),
          ],
        ),
      ),
    );
  }
}
