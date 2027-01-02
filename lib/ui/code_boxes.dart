import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A box for each character of a code. The field itself is there but cannot be
/// seen.
class CodeBoxes extends StatelessWidget {
  const CodeBoxes(
    this.code, {
    super.key,
    required this.focus,
    required this.length,
    required this.label,
    this.autofocus = true,
  });

  final TextEditingController code;
  final FocusNode focus;
  final int length;
  final String label;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 64,
    child: Stack(
      children: [
        ExcludeSemantics(
          child: Row(
            children: [
              for (var i = 0; i < length; i++)
                Expanded(
                  child: Container(
                    margin: EdgeInsets.only(right: i == length - 1 ? 0 : 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: i == code.text.length ? Kt.slow : Kt.cardLine,
                      ),
                    ),
                    child: Text(
                      i < code.text.length ? code.text[i] : '',
                      textScaler: TextScaler.noScaling,
                      style: Kt.time(36),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            alwaysIncludeSemantics: true,
            child: TextField(
              controller: code,
              focusNode: focus,
              autofocus: autofocus,
              autocorrect: false,
              enableSuggestions: false,
              showCursor: false,
              expands: true,
              maxLines: null,
              textCapitalization: TextCapitalization.characters,
              keyboardType: TextInputType.visiblePassword,
              inputFormatters: [CodeFormatter(length)],
              decoration: InputDecoration(labelText: label),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Keeps a code of [length] characters, also out of a complete message that was
/// pasted.
class CodeFormatter extends TextInputFormatter {
  const CodeFormatter(this.length);

  final int length;

  static String clean(String text, int length) {
    if (text.trim().length > length + 2) {
      // Codes have no 0, 1, I, L or O.
      final codes = RegExp('\\b[A-HJKMNP-Z2-9]{$length}\\b').allMatches(text);
      if (codes.isNotEmpty) return codes.last[0]!;
    }
    final letters = text.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    return letters.length > length ? letters.substring(0, length) : letters;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = clean(newValue.text, length);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
