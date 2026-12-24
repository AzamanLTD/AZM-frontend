import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/services/api_client.dart';
import 'azaman_id_config.dart';
import 'azaman_id_repository.dart';
import 'azaman_id_scan_result.dart';
import 'package:azaman/widgets/az_message.dart';

// A mention is plain message text. Resolve only after a deliberate tap.
final _tag = RegExp(
  r'(?:^|[\s(,])@AZM-?(\d{3}-?\d{3}-?\d{3})(?![a-zA-Z0-9_-])',
  caseSensitive: false,
);
Iterable<String> chatIdentities(String text) => _tag
    .allMatches(text)
    .map((m) => normalizeAzamanNumber('AZM-${m[1]}')!)
    .toSet();

class ChatIdentity extends ConsumerWidget {
  const ChatIdentity(this.number, this.ink, {super.key});
  final String number;
  final Color ink;
  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: ink,
    ),
    onPressed: () async {
      try {
        final person = await ref
            .read(azamanIdRepositoryProvider)
            .lookup(number);
        if (!context.mounted) return;
        if (person.number != number) {
          throw const AzamanIdScanError(AzamanIdScanFailure.notFound);
        }
        await AzamanSheet.showWhisper<void>(
          context,
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AzamanIdScanResult(person: person),
              PersonalInvite(number, person.name ?? number),
            ],
          ),
        );
      } on AzamanIdScanError catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(azMessage(azamanIdScanFailureText(e.reason)));
        }
      }
    },
    child: Text('View @$number'),
  );
}

class PersonalInvite extends ConsumerStatefulWidget {
  const PersonalInvite(
    this.number,
    this.name, {
    super.key,
    this.fromWork = false,
  });
  final String number, name;
  final bool fromWork;
  @override
  ConsumerState<PersonalInvite> createState() => PersonalInviteState();
}

class PersonalInviteState extends ConsumerState<PersonalInvite> {
  bool pending = false;
  String? status;
  Future<void> invite() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Add ${widget.name} as a friend?'),
        content: !widget.fromWork
            ? const Text('They can accept or decline your friend request.')
            : const Text(
                'If they accept, you can chat in Personal. Your work messages stay here.',
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Send friend request'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => pending = true);
    try {
      final response = await ref.read(apiClientProvider).post(
        '/friends/request',
        {'addresseeAzamanId': widget.number},
      );
      final data = jsonDecode(response.body);
      if (data['success'] != true || data['friendship'] == null) {
        throw const FormatException();
      }
      if (mounted) setState(() => status = 'Friend request sent');
    } catch (e) {
      if (mounted) {
        setState(
          () => status =
              cannotContactText(e) ??
              (e is ApiException && e.statusCode == 409
                  ? 'Check your existing friend requests'
                  : 'Request unconfirmed. Check Personal.'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: pending ? null : invite,
    child: Text(
      status ?? (pending ? 'Sending…' : 'Add friend · ${widget.number}'),
    ),
  );
}
