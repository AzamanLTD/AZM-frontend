import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/saved_momo_provider.dart';
import 'package:azaman/services/contact_service.dart' show normalizeToE164;
import 'package:azaman/external_payments/external_payments_api.dart';

typedef MomoMatch = ({String network, String number, String name});

// Address-book normalization can discard a second number or extension.
// Payment review must check the entire value that the customer sees.
String? _localWallet(String value) {
  final raw = value.trim();
  if (!RegExp(r'^\+?[\d ()-]+$').hasMatch(raw)) return null;
  final phone = normalizeToE164(raw);
  if (phone == null || !RegExp(r'^\+233[25]\d{8}$').hasMatch(phone)) {
    return null;
  }
  return phone.replaceFirst('+233', '0');
}

class MomoCheck extends StatefulWidget {
  const MomoCheck({
    super.key,
    required this.controller,
    required this.api,
    this.onMatch,
    this.enabled = true,
    this.offerSavedNumbers = false,
  });
  final TextEditingController controller;
  final ExternalPaymentsApi api;
  final ValueChanged<MomoMatch?>? onMatch;
  final bool enabled;
  final bool offerSavedNumbers;
  @override
  State<MomoCheck> createState() => _MomoCheckState();
}

class _MomoCheckState extends State<MomoCheck> {
  int revision = 0;
  String? selected, message;
  bool checking = false;
  bool showSaved = false;
  String get raw => widget.controller.text.trim();
  late String previous;
  String? get local => _localWallet(raw);

  @override
  void didUpdateWidget(MomoCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(reset);
      widget.controller.addListener(reset);
      reset();
    }
  }

  @override
  void initState() {
    super.initState();
    previous = raw;
    widget.controller.addListener(reset);
  }

  void reset() {
    if (previous == raw) return;
    previous = raw;
    revision++;
    widget.onMatch?.call(null);
    setState(() {
      selected = null;
      message = null;
      checking = false;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(reset);
    super.dispose();
  }

  Future<void> check(String network) async {
    final number = local;
    if (number == null) return;
    final ticket = ++revision;
    widget.onMatch?.call(null);
    setState(() {
      selected = network;
      checking = true;
      message = null;
    });
    try {
      final name = await widget.api.registeredName(network, number);
      if (!mounted || ticket != revision) return;
      widget.onMatch?.call((network: network, number: number, name: name));
      setState(() {
        message = 'MoMo account · $name';
        checking = false;
      });
    } catch (_) {
      if (!mounted || ticket != revision) return;
      setState(() {
        message =
            'Could not confirm the name. Check the number and tap the network to retry.';
        checking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.offerSavedNumbers) return _networks();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton(
          onPressed: !widget.enabled || checking
              ? null
              : () => setState(() => showSaved = !showSaved),
          child: Text(
            showSaved ? 'Hide saved numbers' : 'Use a saved MoMo number',
          ),
        ),
        if (showSaved)
          _SavedNumbers(
            onPick: !widget.enabled || checking
                ? null
                : (network, number) {
                    FocusScope.of(context).unfocus();
                    setState(() => showSaved = false);
                    widget.controller.text = number;
                    // A saved nickname or cached account name is never proof.
                    check(network);
                  },
          ),
        _networks(),
      ],
    );
  }

  Widget _networks() {
    if (local == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        const Text('Choose the network to check the MoMo name'),
        Wrap(
          spacing: 8,
          children: [
            for (final network in ['MTN', 'TELECEL', 'AIRTELTIGO'])
              ChoiceChip(
                label: Text(
                  network == 'AIRTELTIGO'
                      ? 'AT'
                      : network == 'TELECEL'
                      ? 'Telecel'
                      : network,
                ),
                selected: selected == network,
                onSelected: widget.enabled && !checking
                    ? (_) => check(network)
                    : null,
              ),
          ],
        ),
        if (checking || message != null)
          Semantics(
            liveRegion: true,
            child: Text(checking ? 'Checking registered name…' : message!),
          ),
      ],
    );
  }
}

/// Only open this member's saved numbers on request. Picking one starts
/// the same fresh network check as typing. Sharing still needs owner proof.
class _SavedNumbers extends ConsumerWidget {
  const _SavedNumbers({required this.onPick});

  final void Function(String, String)? onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedMomoProvider);
    if (saved.isLoading) return const Text('Loading saved numbers…');
    if (saved.hasError) {
      return TextButton(
        onPressed: () => ref.invalidate(savedMomoProvider),
        child: const Text('Could not load saved numbers. Retry'),
      );
    }
    final choices = <(String, String)>{};
    for (final account in saved.value ?? const <SavedMomoAccount>[]) {
      final number = _localWallet(account.phoneNumber);
      final network = switch (account.provider.trim().toUpperCase()) {
        'MTN' || 'MTN_MOMO' => 'MTN',
        'TELECEL' ||
        'VODAFONE' ||
        'TELECEL_CASH' ||
        'VODAFONE_CASH' => 'TELECEL',
        'AIRTELTIGO' || 'AIRTELTIGO_CASH' || 'AT' => 'AIRTELTIGO',
        _ => null,
      };
      if (network != null && number != null) choices.add((network, number));
    }
    if (choices.isEmpty) {
      return const Text('No saved mobile numbers. Enter one above.');
    }
    return Wrap(
      spacing: 8,
      children: [
        for (final (network, number) in choices)
          OutlinedButton(
            onPressed: onPick == null ? null : () => onPick!(network, number),
            child: Text(
              "${network == 'AIRTELTIGO' ? 'AT' : network} · $number",
            ),
          ),
      ],
    );
  }
}

/// Preserve the record's original name even when the network reports a change.
class CurrentMomoName extends StatefulWidget {
  CurrentMomoName({required this.method, required this.api})
    : super(
        key: ValueKey((
          method.provider,
          method.accountNumber,
          method.accountName,
        )),
      );
  final ReceivingMethod method;
  final ExternalPaymentsApi api;
  @override
  State<CurrentMomoName> createState() => _CurrentMomoNameState();
}

class _CurrentMomoNameState extends State<CurrentMomoName> {
  late Future<String> result = check();
  Future<String> check() async {
    final method = widget.method;
    final network = switch (method.provider.toUpperCase().trim()) {
      'MTN' || 'MTN MOMO' => 'MTN',
      'TELECEL' || 'VODAFONE' => 'TELECEL',
      'AT' || 'AIRTELTIGO' => 'AIRTELTIGO',
      _ => null,
    };
    final phone = _localWallet(method.accountNumber);
    if (network == null || phone == null) {
      throw const FormatException();
    }
    return widget.api.registeredName(network, phone);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: result,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Text('Checking the MoMo name…');
      }
      final name = snapshot.data;
      if (name == null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Name not confirmed. Check with the recipient before paying.',
            ),
            TextButton(
              onPressed: () => setState(() {
                result = check();
              }),
              child: const Text('Check name again'),
            ),
          ],
        );
      }
      if (name.toUpperCase() !=
          widget.method.accountName.trim().toUpperCase()) {
        return Semantics(
          liveRegion: true,
          child: Text(
            'Do not pay yet. The network returned $name, which differs from the saved name. Confirm with the recipient.',
          ),
        );
      }
      return const Text('Registered name matches');
    },
  );
}
