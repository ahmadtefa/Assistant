import 'dart:io';

import 'package:flutter/material.dart';

import '../presentation/playlist.dart';
import 'model_field.dart';
import 'theme.dart';

/// The company's name and logo the way they sit on the top of the reception
/// screen, with the field that changes the name right under the picture.
///
/// The picture follows the letters as they are typed, and the field keeps its
/// own controller (see [ModelField]), so Arabic is not broken while typing and
/// the page rebuilding for a message or a screen event does not interrupt it.
class BrandNameBlock extends StatefulWidget {
  const BrandNameBlock({
    super.key,
    required this.brand,
    required this.hideHeader,
    required this.onChanged,
    required this.onSave,
  });

  final CompanyBrand brand;

  /// True when the top strip is hidden on the screen, so the picture here says
  /// the same thing the screen does.
  final bool hideHeader;

  /// Called on every letter, with the name written into the show.
  final ValueChanged<String> onChanged;

  /// Called once the person stops typing, so the show is written once.
  final VoidCallback onSave;

  @override
  State<BrandNameBlock> createState() => _BrandNameBlockState();
}

class _BrandNameBlockState extends State<BrandNameBlock> {
  late String _live = widget.brand.name;

  @override
  void didUpdateWidget(BrandNameBlock old) {
    super.didUpdateWidget(old);
    // The name can be put back by a rename the program does once, or by
    // another show being opened. The field itself decides what to do while
    // somebody is typing in it.
    if (widget.brand.name != old.brand.name && widget.brand.name != _live) {
      _live = widget.brand.name;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool shipped = widget.brand.usesShippedLogo;
    final String shown = _live.trim().isEmpty ? 'اسم الشركة' : _live;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          height: 92,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: <Color>[Color(0xFF16293F), Color(0xFF274B6D)],
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: widget.hideHeader
              ? const Row(
                  children: <Widget>[
                    Icon(Icons.fullscreen, color: Colors.white70, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'الشريط العلوي مخفي — العرض ملء الشاشة',
                        style: TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                    ),
                  ],
                )
              : Row(
                  children: <Widget>[
                    Container(
                      width: 62,
                      height: 62,
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: shipped
                          ? Image.asset(
                              CompanyBrand.shippedLogo,
                              fit: BoxFit.contain,
                            )
                          : Image.file(
                              File(widget.brand.logoPath),
                              fit: BoxFit.contain,
                              errorBuilder:
                                  (BuildContext c, Object e, StackTrace? s) =>
                                      const Icon(
                                        Icons.broken_image_outlined,
                                        color: Brand.mute,
                                      ),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        shown,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        ModelField(
          value: widget.brand.name,
          labelText: 'اسم الشركة',
          hintText: 'كيان',
          onChanged: widget.onChanged,
          onTyping: (String v) => setState(() => _live = v),
          onSave: widget.onSave,
        ),
      ],
    );
  }
}
