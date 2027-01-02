import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Имя объекта: правая кнопка мыши по надписи (или [editing] извне)
/// превращает её в поле. Enter или потеря фокуса — сохранить, Esc — отмена.
class EditableName extends StatefulWidget {
  const EditableName({
    super.key,
    required this.text,
    required this.editing,
    required this.onStartEdit,
    required this.onSubmit,
    required this.onCancel,
    this.style,
  });
  final String text;
  final bool editing;
  final VoidCallback onStartEdit;
  final ValueChanged<String> onSubmit;
  final VoidCallback onCancel;
  final TextStyle? style;

  @override
  State<EditableName> createState() => _EditableNameState();
}

class _EditableNameState extends State<EditableName> {
  TextEditingController? _t;
  final _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && widget.editing) _submit();
    });
    if (widget.editing) _begin();
  }

  @override
  void didUpdateWidget(EditableName old) {
    super.didUpdateWidget(old);
    if (widget.editing && !old.editing) _begin();
  }

  void _begin() {
    _done = false;
    _t?.dispose();
    _t = TextEditingController(text: widget.text)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.text.length,
      );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _submit() {
    if (_done) return;
    _done = true;
    final v = _t?.text.trim() ?? '';
    if (v.isEmpty || v == widget.text) {
      widget.onCancel();
    } else {
      widget.onSubmit(v);
    }
  }

  @override
  void dispose() {
    _t?.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.editing) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTap: widget.onStartEdit,
        child: Text(
          widget.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: widget.style,
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          _done = true;
          widget.onCancel();
        },
      },
      child: TextField(
        controller: _t,
        focusNode: _focus,
        style: widget.style,
        decoration: const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        ),
        onSubmitted: (_) => _submit(),
      ),
    );
  }
}
