import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/utils/durable_operation_registry.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Payments that were cut off before the server answered. Nothing at all when
/// there are none, which is almost always.
class UnfinishedPayments extends ConsumerStatefulWidget {
  const UnfinishedPayments({super.key, required this.tone});

  final AzTwoTone tone;

  @override
  ConsumerState<UnfinishedPayments> createState() => _UnfinishedPaymentsState();
}

class _UnfinishedPaymentsState extends ConsumerState<UnfinishedPayments> {
  List<DurableOperation> _pendingOps = [];
  bool _pendingOpsRetrying = false;

  @override
  void initState() {
    super.initState();
    _loadPendingOperations();
  }

  /// r42 process-death recovery: every unfinished durable financial
  /// operation in the signed-in account's namespace, newest first. This is
  /// the product surface through which ANY flow's interrupted operation is
  /// reachable after process death — the durable record is useless if the
  /// flow cannot recover and USE it.
  Future<void> _loadPendingOperations() async {
    try {
      // Fail closed when the account namespace cannot be established: the
      // recovery list must never silently show ANOTHER namespace's (or an
      // anonymous namespace's) operations.
      final account = await ref
          .read(securityApiClientProvider)
          .operationAccount(failClosed: true);
      final ops = await DurableOperationRegistry.pending(account: account);
      if (mounted) {
        setState(() => _pendingOps = ops);
      }
    } on FinancialAccountUnavailableException {
      if (mounted) {
        setState(() => _pendingOps = []);
      }
    } catch (_) {
      // Registry read failure: the registry itself is the safety authority
      // and unaffected; show nothing rather than partial state.
      if (mounted) setState(() => _pendingOps = []);
    }
  }

  /// Resume ONE user-selected unfinished operation by replaying its
  /// stored request snapshot — exact by construction: same instance, same
  /// key. The USER chose the instance from the list; nothing is guessed.
  Future<void> _retryPendingOp(DurableOperation op) async {
    setState(() => _pendingOpsRetrying = true);
    try {
      // Step-up operations (escrow funding with password/TOTP, ...) had
      // their secrets SCRUBBED before persistence — the record cannot and
      // must not replay them. Fresh credentials are gathered from the
      // user here and carried in-memory only, straight into the retry.
      final freshSecrets = <String, dynamic>{};
      if (op.secretFields.isNotEmpty) {
        final gathered = await _promptFreshSecrets(op);
        if (gathered == null) return; // cancelled: nothing is sent
        // Never replay with blank credentials: a doomed replay would get a
        // definitive 400 and RETIRE the genuinely pending instance, taking
        // away the user's ability to resume it. Nothing is sent instead.
        if (gathered.values.any((v) => v.toString().trim().isEmpty)) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            azMessage(
              'Enter your credentials to resume ${_what(op)}.',
              kind: AzMessageKind.problem,
            ),
          );
          return;
        }
        freshSecrets.addAll(gathered);
      }
      await ref
          .read(securityApiClientProvider)
          .retryRecovered(op, freshSecrets: freshSecrets);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          '${_what(op)}: resumed and finished.',
          kind: AzMessageKind.done,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      // Retained statuses (401/409/429/5xx) keep the instance armed — it
      // stays listed here until it reaches a terminal outcome.
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage('${_what(op)}: ${e.message}', kind: AzMessageKind.problem),
      );
    } on SecondFactorStop catch (e) {
      // The confirmation was closed or not accepted. This retry ran
      // nothing and the operation stays listed (it may have run before).
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage('${_what(op)}: ${e.message}', kind: AzMessageKind.problem),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          'Network unavailable — you can still finish it here.',
          kind: AzMessageKind.problem,
        ),
      );
    } finally {
      if (mounted) setState(() => _pendingOpsRetrying = false);
      await _loadPendingOperations();
    }
  }

  /// Gather FRESH step-up credentials for a recovered operation whose
  /// secrets were scrubbed at persistence time. In-memory only — never
  /// persisted, never stored on the widget.
  Future<Map<String, dynamic>?> _promptFreshSecrets(DurableOperation op) async {
    final controllers = {
      for (final f in op.secretFields) f: TextEditingController(),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm to resume'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Resuming "${_what(op)}" requires fresh confirmation. '
              'Your credentials are never stored and go only to this retry.',
            ),
            ...op.secretFields.map(
              (f) => Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextField(
                  controller: controllers[f],
                  obscureText: true,
                  autofocus: f == op.secretFields.first,
                  decoration: InputDecoration(
                    labelText:
                        f.toLowerCase().contains('totp') ||
                            f.toLowerCase().contains('otp')
                        ? 'Authenticator code'
                        : (f.toLowerCase().contains('pin')
                              ? 'PIN'
                              : 'Password'),
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Resume'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      for (final c in controllers.values) {
        c.dispose();
      }
      return null;
    }
    final gathered = {for (final e in controllers.entries) e.key: e.value.text};
    for (final c in controllers.values) {
      c.dispose();
    }
    return gathered;
  }

  @override
  Widget build(BuildContext context) {
    if (_pendingOps.isEmpty) return const SizedBox.shrink();
    final look = SettingsLook.of(widget.tone);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupTitle('Unfinished payments', look: look),
        SettingsCard(
          tone: widget.tone,
          children: [
            for (final op in _pendingOps)
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.alert02,
                title: _what(op),
                subtitle: [
                  op.safeSummary(),
                  'Cut off before Azaman answered',
                ].where((part) => part.isNotEmpty).join('. '),
                trailing: SettingsButton(
                  look: look,
                  label: 'Finish',
                  busy: _pendingOpsRetrying,
                  onTap: () => _retryPendingOp(op),
                ),
              ),
          ],
        ),
        SettingsNote(
          'Finishing sends the same payment again with the same number, so it is '
          'not paid twice.',
          look: look,
        ),
      ],
    );
  }
}

/// The payment in a word or two; the stored type is for the server.
String _what(DurableOperation op) {
  final type = op.type;
  if (type.startsWith('escrow.')) return 'Protected payment';
  if (type.startsWith('payment.request.')) return 'Payment request';
  if (type.startsWith('shared_bill.')) return 'Shared bill';
  return 'Payment';
}
