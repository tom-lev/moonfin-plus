import 'package:flutter/widgets.dart';

/// Moonfin+: Left and Right always move from the card that has focus now.
///
/// Flutter remembers the cards arrow keys passed through, and the opposite
/// arrow walks back over them. Many screens move Up and Down themselves with
/// `requestFocus`, which that memory never hears about: Right, Down, Left went
/// back to the card left with Right, a row up. So the memory is dropped
/// whenever focus isn't where the last arrow key put it.
class PlusDpadFocusMemory extends StatefulWidget {
  const PlusDpadFocusMemory({super.key, this.onStart, required this.child});

  /// Runs once with the app, for what else follows the remote (the navigation sounds).
  final VoidCallback? onStart;

  final Widget child;

  @override
  State<PlusDpadFocusMemory> createState() => _PlusDpadFocusMemoryState();
}

class _PlusDpadFocusMemoryState extends State<PlusDpadFocusMemory> {
  final _action = _FreshDirectionalFocusAction();
  late final _actions = <Type, Action<Intent>>{DirectionalFocusIntent: _action};

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_action.forgetIfMoved);
    widget.onStart?.call();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_action.forgetIfMoved);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Actions(actions: _actions, child: widget.child);
}

class _FreshDirectionalFocusAction extends DirectionalFocusAction {
  /// Where the last arrow key put the focus. Weak, so a closed screen's node
  /// isn't kept alive.
  WeakReference<FocusNode>? _landed;

  /// Also runs on every focus change, for the screens that call
  /// `focusInDirection` themselves instead of leaving the key to this action.
  void forgetIfMoved() {
    final node = FocusManager.instance.primaryFocus;
    final scope = node?.nearestScope;
    final context = node?.context;
    if (scope != null &&
        context != null &&
        context.mounted &&
        !identical(node, _landed?.target)) {
      FocusTraversalGroup.maybeOf(context)?.invalidateScopeData(scope);
    }
  }

  @override
  void invoke(DirectionalFocusIntent intent) {
    forgetIfMoved();
    final scope = FocusManager.instance.primaryFocus?.nearestScope;
    super.invoke(intent);
    // The primary focus itself only changes once this key is done with, the
    // scope already knows.
    var landed = scope?.focusedChild;
    while (landed is FocusScopeNode) {
      landed = landed.focusedChild;
    }
    _landed = landed == null ? null : WeakReference(landed);
  }
}
