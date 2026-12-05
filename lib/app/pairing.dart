import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// Shown on a manager's phone the first time it meets a secretary: the
/// secretary reads out six digits and the manager types them. Without the
/// code a device on the same network cannot join the office.
class PairingScreen extends StatefulWidget {
  const PairingScreen({
    super.key,
    required this.onSubmit,
    this.secretaryName,
  });

  final Future<void> Function(String code) onSubmit;
  final String? secretaryName;

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  final TextEditingController _code = TextEditingController();
  bool _busy = false;
  String? _note;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String code = _code.text.trim();
    if (code.length < 4) {
      setState(() => _note = 'الكود 6 أرقام');
      return;
    }
    setState(() {
      _busy = true;
      _note = null;
    });
    await widget.onSubmit(code);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
          children: <Widget>[
            const Icon(Icons.link, size: 44, color: Brand.navy),
            const SizedBox(height: 14),
            const Text(
              'كود الاقتران',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Brand.navy,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'الكود موجود على شاشة '
              '${widget.secretaryName ?? 'السكرتاريا'} في تاب «المديرون». '
              'اكتبه مرة واحدة، وبعدها الجهاز ده بيدخل لوحده.',
              style: const TextStyle(fontSize: 14, color: Brand.textSecondary),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _code,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              style: const TextStyle(fontSize: 24, letterSpacing: 8),
              textAlign: TextAlign.center,
              decoration: const InputDecoration(hintText: '000000'),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? 'بيتصل...' : 'اتصل'),
            ),
            if (_note != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(_note!, style: const TextStyle(color: Brand.danger)),
            ],
          ],
        ),
      ),
    );
  }
}
