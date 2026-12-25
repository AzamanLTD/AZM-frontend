import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:azaman/services/receipt_request.dart';
import 'ride_live_data.dart';
import 'package:azaman/widgets/az_message.dart';

Future<void> showRepairJournal(
  BuildContext context,
  RideLiveService service,
  FleetVehicle vehicle,
) => AzamanSheet.showPanel<void>(
  context,
  builder: (_, scroll) => RepairJournal(service, vehicle, scroll),
);

class RepairJournal extends StatefulWidget {
  const RepairJournal(
    this.service,
    this.vehicle,
    this.scroll, {
    super.key,
    this.picker,
  });
  final ImagePicker? picker;
  final RideLiveService service;
  final FleetVehicle vehicle;
  final ScrollController scroll;
  @override
  State<RepairJournal> createState() => _Journal();
}

class _Journal extends State<RepairJournal> {
  List<Map>? records;
  Map? selected, journal;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load([Map? record, Map<String, dynamic>? command]) async {
    if (busy) return;
    setState(() {
      busy = true;
      selected = record;
      journal = null;
      error = null;
    });
    try {
      if (record == null) {
        records = await widget.service.repairs(widget.vehicle.id);
      } else {
        journal = await widget.service.journal(record['id'] as String, command);
      }
    } catch (_) {
      error = command == null
          ? 'Could not load this repair history.'
          : 'Update unconfirmed. Refresh before trying again.';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (widget.scroll.hasClients) widget.scroll.jumpTo(0);
      }
    }
  }

  Future<void> receipt(Map event, {int? priorVersion, int? replacing}) async {
    if (busy) return;
    final record = selected!;
    final revision = event['revision'] as int;
    final id = record['id'] as String;
    final viewing = event['hasReceipt'] == true && replacing == null;
    int? displayedVersion;
    int? replaceAfterClose;
    String reason = '';
    final title = event['action'] == 'QUOTE'
        ? 'Workshop quote'
        : 'Repair receipt';
    var sending = false;
    setState(() => busy = true);
    MemoryImage? photo;
    try {
      if (viewing) {
        final saved = await widget.service.receipt(
          id,
          revision,
          version: priorVersion,
        );
        displayedVersion = saved.version;
        photo = MemoryImage(saved.bytes);
      } else {
        final source = await showDialog<ImageSource>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(title),
            children: [
              for (final source in [ImageSource.camera, ImageSource.gallery])
                ListTile(
                  title: Text(
                    source == ImageSource.camera
                        ? 'Take a photo'
                        : 'Choose a photo',
                  ),
                  onTap: () => Navigator.pop(ctx, source),
                ),
            ],
          ),
        );
        if (!mounted || source == null) return;
        final file = await (widget.picker ?? ImagePicker()).pickImage(
          source: source,
          maxWidth: 2000,
          maxHeight: 2400,
          imageQuality: 88,
          requestFullMetadata: false,
        );
        if (!mounted || file == null) return;
        if (await file.length() > receiptByteLimit) {
          throw const FormatException();
        }
        final bytes = await file.readAsBytes();
        if (receiptSubtype(bytes) == null) throw const FormatException();
        photo = MemoryImage(bytes);
      }
      if (!mounted) return;
      final image = photo;
      final canCorrect =
          viewing &&
          priorVersion == null &&
          journal?['owner'] == true &&
          (displayedVersion ?? 0) > 0;
      final attach = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: Text(
              priorVersion != null
                  ? 'Previous image $priorVersion'
                  : replacing != null
                  ? 'Correct receipt'
                  : title,
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${record['description']}  /  GHS ${event['amountGhs']}',
                  ),
                  if (!viewing)
                    const Text(
                      'Fleet staff with maintenance access can view this image. The owner can correct it. Earlier images stay in the service history.',
                    ),
                  if (replacing != null)
                    TextField(
                      maxLength: 300,
                      decoration: const InputDecoration(
                        labelText: 'Reason for correction',
                      ),
                      onChanged: (v) => update(() => reason = v.trim()),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.maxFinite,
                    height: MediaQuery.sizeOf(ctx).height * .34,
                    child: InteractiveViewer(
                      maxScale: 5,
                      child: Image(
                        image: image,
                        fit: BoxFit.contain,
                        semanticLabel: 'Photo of the repair',
                        errorBuilder: (_, error, stack) => const Center(
                          child: Text('Could not display this image.'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(viewing ? 'Close' : 'Cancel'),
              ),
              if (canCorrect)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Correct receipt'),
                ),
              if (!viewing)
                FilledButton(
                  onPressed: replacing != null && reason.isEmpty
                      ? null
                      : () => Navigator.pop(ctx, true),
                  child: Text(
                    replacing == null ? 'Attach receipt' : 'Save correction',
                  ),
                ),
            ],
          ),
        ),
      );
      if (!mounted || attach != true) return;
      if (canCorrect) {
        replaceAfterClose = displayedVersion;
      } else if (!viewing) {
        sending = true;
        if (replacing != null) {
          await widget.service.correctReceipt(
            id,
            revision,
            image.bytes,
            expectedVersion: replacing,
            reason: reason,
          );
        } else {
          await widget.service.attachReceipt(id, revision, image.bytes);
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage(
            sending
                ? 'Upload unconfirmed. Check the service log before trying again.'
                : viewing
                ? 'Could not open the receipt.'
                : 'Choose a JPEG or PNG up to 3 MB.',
          ),
        );
      }
    } finally {
      if (photo != null) await photo.evict();
      if (mounted) {
        setState(() => busy = false);
        if (sending) await load(record);
      }
    }
    if (mounted && replaceAfterClose != null) {
      await receipt(event, replacing: replaceAfterClose);
    }
  }

  Future<void> decide(String action, String label) async {
    final current = journal!;
    final quote = action == 'QUOTE', complete = action == 'COMPLETE';
    String workshop = '', price = '', note = '';
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, update) {
          final amount = double.tryParse(price);
          final valid =
              (!quote || workshop.isNotEmpty) &&
              (!(quote || complete) ||
                  (RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(price) &&
                      amount != null &&
                      amount <= 10000000 &&
                      (!quote || amount > 0)));
          return AlertDialog(
            title: Text(label),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(selected!['description'] as String),
                  if (quote)
                    TextField(
                      maxLength: 120,
                      decoration: const InputDecoration(labelText: 'Workshop'),
                      onChanged: (v) => update(() => workshop = v.trim()),
                    ),
                  if (quote || complete) ...[
                    TextField(
                      decoration: InputDecoration(
                        labelText: quote ? 'Quote (GHS)' : 'Actual cost (GHS)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (v) => update(() => price = v.trim()),
                    ),
                    Text(
                      quote
                          ? 'The owner must approve this quote.'
                          : 'This closes the repair. No payment is sent.',
                    ),
                  ] else
                    Text(
                      "${current['events'].last['workshop']} · GH₵ ${current['events'].last['amountGhs']}",
                    ),
                  TextField(
                    maxLength: 300,
                    decoration: const InputDecoration(
                      labelText: 'Optional note',
                    ),
                    onChanged: (v) => note = v.trim(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(ctx, true) : null,
                child: Text(label),
              ),
            ],
          );
        },
      ),
    );
    if (approved == true && mounted) {
      await load(selected, {
        'version': current['version'],
        'action': action,
        if (quote) 'workshop': workshop,
        if (quote || complete) 'amountGhs': price,
        if (note.isNotEmpty) 'note': note,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final j = journal;
    final status = j?['status'];
    final labels = <String, String>{
      if (const ['OPEN', 'QUOTED', 'DECLINED'].contains(status))
        'QUOTE': status == 'OPEN' ? 'Submit quote' : 'Revise quote',
      if (status == 'QUOTED' && j?['owner'] == true) ...{
        'APPROVE': 'Approve quote',
        'DECLINE': 'Decline quote',
      },
      if (status == 'OPEN' || status == 'APPROVED') 'COMPLETE': 'Finish repair',
    };
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final latestQuote = (j?['events'] as List?)
        ?.where((e) => e['action'] == 'QUOTE')
        .lastOrNull;
    return AbsorbPointer(
      absorbing: busy,
      child: ListView(
        controller: widget.scroll,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
        children: [
          Text(
            'Service history · ${widget.vehicle.plate ?? widget.vehicle.name}',
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (busy && journal == null)
            const LinearProgressIndicator()
          else if (error != null) ...[
            Text(error!),
            TextButton(
              onPressed: () => load(selected),
              child: const Text('Refresh'),
            ),
          ] else if (j == null) ...[
            if (records?.isEmpty == true) const Text('No service records yet.'),
            for (final r in records ?? const <Map>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(r['description'] as String),
                subtitle: Text(
                  '${r['scheduledDate']?.toString().split('T').first ?? '—'} · ${r['status'].toString().replaceAll('_', ' ').toLowerCase()}',
                ),
                trailing: const Text('Review'),
                onTap: () => load(r),
              ),
          ] else ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(HugeIconsStroke.arrowLeft01, size: 18),
                onPressed: () => load(),
                label: const Text('All service records'),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(24),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(HugeIconsStroke.bus01, color: scheme.primary, size: 30),
                  const SizedBox(height: 14),
                  Text(
                    selected!['description'] as String,
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(switch (status) {
                    'QUOTED' => 'Awaiting owner approval',
                    'APPROVED' => 'Quote approved',
                    'DECLINED' => 'Quote declined',
                    'COMPLETED' =>
                      'Completed · Actual cost ${j['actualGhs'] == null ? '—' : 'GH₵ ${j['actualGhs']}'}',
                    _ => 'Open repair',
                  }),
                  if (latestQuote != null && status != 'COMPLETED') ...[
                    const Divider(height: 28),
                    Text(latestQuote['workshop'] as String? ?? 'Workshop'),
                    Text(
                      'GH\u20b5 ${latestQuote['amountGhs']}',
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            for (final key in ['APPROVE', 'COMPLETE', 'QUOTE', 'DECLINE'])
              if (labels.containsKey(key))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child:
                      key == 'DECLINE' ||
                          (key == 'QUOTE' && labels.containsKey('APPROVE'))
                      ? TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            foregroundColor: key == 'DECLINE'
                                ? scheme.error
                                : scheme.primary,
                          ),
                          onPressed: () => decide(key, labels[key]!),
                          child: Text(labels[key]!),
                        )
                      : FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 52),
                          ),
                          onPressed: () => decide(key, labels[key]!),
                          child: Text(labels[key]!),
                        ),
                ),
            if ((j['events'] as List).isNotEmpty)
              Text(
                'Service log',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            for (final e in (j['events'] as List).reversed) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  [
                    switch (e['action']) {
                      'QUOTE' => 'Quote',
                      'APPROVE' => 'Approved',
                      'DECLINE' => 'Declined',
                      'COMPLETE' => 'Actual cost',
                      _ => '—',
                    },
                    if (e['amountGhs'] != null) 'GH₵ ${e['amountGhs']}',
                  ].join(' · '),
                ),
                subtitle: Text(
                  [
                    e['actor'],
                    e['at'].toString().split('T').first,
                    e['workshop'],
                    e['note'],
                    for (final correction
                        in e['receiptCorrections'] as List? ?? const [])
                      'Corrected by ${correction['actor']} on ${correction['at'].toString().split('T').first}: ${correction['reason']}',
                  ].whereType<String>().join(' · '),
                ),
              ),
              if (e['revision'] is int &&
                  e['hasReceipt'] is bool &&
                  (e['action'] == 'QUOTE' || e['action'] == 'COMPLETE'))
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: busy ? null : () => receipt(e as Map),
                  child: Text(
                    e['hasReceipt'] == true ? 'View receipt' : 'Add receipt',
                  ),
                ),
              if (j['owner'] == true && e['revision'] is int)
                for (final correction
                    in e['receiptCorrections'] as List? ?? const [])
                  if (correction['version'] is int && correction['version'] > 1)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => receipt(
                              e as Map,
                              priorVersion: (correction['version'] as int) - 1,
                            ),
                      child: Text(
                        'View previous image ${correction['version'] - 1}',
                      ),
                    ),
            ],
          ],
        ],
      ),
    );
  }
}
