import 'package:flutter/material.dart';

/// End editing before another control opens a route that could restore focus.
class InputFocusPolicy extends StatelessWidget {
  final Widget child;

  const InputFocusPolicy({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Actions(
    actions: <Type, Action<Intent>>{
      EditableTextTapOutsideIntent:
          CallbackAction<EditableTextTapOutsideIntent>(
            onInvoke: (intent) {
              // Flutter keeps text focus on Android touch by default. Unfocus
              // the scope too, so closing a menu cannot restore this field.
              // TextFieldTapRegion still protects field controls and selection.
              intent.focusNode.unfocus();
              return null;
            },
          ),
    },
    child: child,
  );
}
