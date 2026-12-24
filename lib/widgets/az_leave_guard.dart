// =============================================================================
// AZAMAN — ASK BEFORE LEAVING
//
// Wraps a page with a form or a payment on it.
//
//   Something typed and not sent   Back asks: keep editing, or discard.
//   Something being sent           Back waits: the answer is on its way, and
//                                  leaving now would hide whether it worked.
//   Neither                        Back leaves at once, gesture included.
//
// A page that closes itself after the server has answered calls
// Navigator.pop, which is never asked about. A close button on the page
// should call Navigator.maybePop so it is.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/router/back_layers.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

class AzLeaveGuard extends StatefulWidget {
  const AzLeaveGuard({
    super.key,
    required this.child,
    this.fields = const [],
    this.changed = false,
    this.sending = false,
    this.finished = false,
    this.sendingMessage = 'Still sending. Wait a moment for the answer.',
  });

  /// The form's text fields. What each held when the page opened is not a
  /// change, so a pre-filled form can be left at once.
  final List<TextEditingController> fields;

  /// Any other change the person made (a photo, a choice).
  final bool changed;

  /// A request is on its way to the server.
  final bool sending;

  /// The form was sent and answered: nothing is left to lose.
  final bool finished;

  final String sendingMessage;
  final Widget child;

  @override
  State<AzLeaveGuard> createState() => _AzLeaveGuardState();
}

class _AzLeaveGuardState extends State<AzLeaveGuard> {
  late final List<String> _opened = [for (final f in widget.fields) f.text];
  late final Listenable _typing = Listenable.merge(widget.fields);
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    // Read now: the text the fields hold before anyone types.
    _opened;
  }

  bool get _unsaved {
    if (widget.finished) return false;
    if (widget.changed) return true;
    for (var i = 0; i < _opened.length; i++) {
      if (widget.fields[i].text.trim() != _opened[i].trim()) return true;
    }
    return false;
  }

  Future<void> _onBack() async {
    if (_asking) return;
    if (widget.sending) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(widget.sendingMessage),
          ),
        );
      return;
    }
    _asking = true;
    final leave = await AzamanConfirmSheet.show(
      context,
      title: 'Leave without saving?',
      message: 'What you entered here will be lost.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      destructive: true,
    );
    _asking = false;
    if (leave != true || !mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      GoRouter.maybeOf(context)?.go(AzRoutes.shell);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _typing,
    builder: (context, child) => AzBackLayer(
      active: widget.sending || _unsaved,
      priority: AzBackPriority.form,
      onBack: _onBack,
      child: child!,
    ),
    child: widget.child,
  );
}
