import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import 'theme.dart';
import 'views.dart';
import 'widgets.dart';

/// One conversation on its own screen: the talk between this device and one
/// other device on the network.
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
    this.onClose,
    this.peerId,
    this.peerBlocked = false,
    this.online = true,
    this.phrases = const <String>[],
    this.hint = 'اكتب رسالة...',
    this.composer,
    this.pending = 0,
    this.onRetry,
  });

  final String title;
  final String subtitle;
  final Listenable listenable;
  final List<ChatMessage> Function() messages;
  final String selfId;

  /// The device on the other side is stopped: nothing sent here reaches it.
  final bool peerBlocked;
  final Future<void> Function(String text) onSend;
  final Future<void> Function()? onAttach;
  final Future<void> Function(ChatMessage message)? onOpenFile;
  final VoidCallback? onOpen;
  final VoidCallback? onClose;

  /// The device on the other side, used for the delivery and read marks.
  final String? peerId;
  final bool online;
  final List<String> phrases;
  final String hint;
  final TextEditingController? composer;

  /// Messages this device is holding because the line is down.
  final int pending;
  final VoidCallback? onRetry;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  late final TextEditingController _composer =
      widget.composer ?? TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_markRead);
    widget.onOpen?.call();
  }

  @override
  void dispose() {
    widget.onClose?.call();
    widget.listenable.removeListener(_markRead);
    if (widget.composer == null) _composer.dispose();
    super.dispose();
  }

  void _markRead() => widget.onOpen?.call();

  Future<void> _send() async {
    final String text = _composer.text.trim();
    if (text.isEmpty) return;
    _composer.clear();
    await widget.onSend(text);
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
                const DisconnectedBanner(
                  title: 'الاتصال مقطوع',
                  subtitle:
                      'الرسائل بتتحفظ وهتتبعت لوحدها أول ما الاتصال يرجع.',
                ),
              Expanded(
                child: messages.isEmpty
                    ? const EmptyHint(
                        icon: Icons.forum_outlined,
                        title: 'مفيش رسائل',
                        hint: 'ابعت أول رسالة.',
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(12),
                        itemCount: messages.length,
                        itemBuilder: (BuildContext c, int i) {
                          final ChatMessage m =
                              messages[messages.length - 1 - i];
                          final bool showDay =
                              i == messages.length - 1 ||
                              fmtDate(messages[messages.length - i - 1].at) !=
                                  fmtDate(m.at);
                          return Column(
                            children: <Widget>[
                              if (showDay)
                                DateDivider('النهاردة ${fmtTime(m.at)}'),
                              Bubble(
                                message: m,
                                mine: m.fromId == widget.selfId,
                                delivered: widget.peerId == null
                                    ? false
                                    : m.deliveredToDevice(widget.peerId!),
                                read: widget.peerId == null
                                    ? false
                                    : m.readByDevice(widget.peerId!),
                                blocked: widget.peerBlocked,
                                onOpenFile: widget.onOpenFile == null
                                    ? null
                                    : () => widget.onOpenFile!(m),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              if (widget.pending > 0)
                PendingBar(count: widget.pending, onRetry: widget.onRetry),
              Composer(
                controller: _composer,
                hint: widget.hint,
                phrases: widget.phrases,
                onSend: _send,
                onAttach: widget.onAttach == null
                    ? null
                    : () {
                        widget.onAttach!();
                      },
              ),
            ],
          );
        },
      ),
      backgroundColor: Brand.background,
    );
  }
}
