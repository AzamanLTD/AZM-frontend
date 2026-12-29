import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:flutter/material.dart';

/// Retain only cursors, never a stack of previous pages of contact details.
/// A refreshed first page (including a different account or trip) gets a
/// fresh state. Late responses then belong to a disposed widget.
class RequestPages<T extends ParcelPage<Object>> extends StatefulWidget {
  RequestPages({
    required this.first,
    required this.look,
    required this.read,
    required this.items,
    this.label = 'requests',
  }) : super(key: ObjectKey(first));

  final String label;
  final T first;
  final SettingsLook look;
  final Future<T> Function(String?) read;
  final List<Widget> Function(T) items;

  @override
  State<RequestPages<T>> createState() => _RequestPagesState<T>();
}

class _RequestPagesState<T extends ParcelPage<Object>>
    extends State<RequestPages<T>> {
  late T page = widget.first;
  final history = <String?>[null];
  bool loading = false;
  bool? retry;

  Future<void> move(bool forward) async {
    if (loading) return;
    final cursor = forward ? page.nextCursor : history[history.length - 2];
    setState(() {
      loading = true;
      retry = null;
    });
    try {
      final next = await widget.read(cursor);
      if (!mounted) return;
      if (next.nextCursor != null &&
          (next.nextCursor == cursor ||
              (forward && history.contains(next.nextCursor)))) {
        throw const FormatException();
      }
      setState(() {
        loading = false;
        page = next;
        if (forward) {
          history.add(cursor);
        } else {
          history.removeLast();
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          retry = forward;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (history.length > 1)
        SettingsButton(
          look: widget.look,
          label: 'Previous ${widget.label}',
          onTap: loading ? null : () => move(false),
        ),
      if (loading)
        const LinearProgressIndicator()
      else if (retry case final forward?) ...[
        SettingsNote('Could not load ${widget.label}.', look: widget.look),
        SettingsButton(
          look: widget.look,
          label: 'Retry ${widget.label}',
          onTap: () => move(forward),
        ),
      ] else ...[
        if (page.nextCursor != null)
          SettingsButton(
            look: widget.look,
            label: 'Next ${widget.label}',
            onTap: () => move(true),
          ),
        if (page.rows.isEmpty && history.length > 1)
          SettingsNote('No more ${widget.label} here.', look: widget.look),
        ...widget.items(page),
      ],
    ],
  );
}
