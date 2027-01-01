import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Assigns the whole portions already selected in the dish sheet. No money
/// is divided and guest labels refer only to this local table.
class EatPortions extends StatefulWidget {
  const EatPortions({
    super.key,
    required this.guests,
    required this.quantity,
    required this.onChanged,
    this.colors,
  }) : assert(quantity > 0);

  final int guests;
  final int quantity;
  final ValueChanged<List<int>> onChanged;
  final AzamanColors? colors;

  @override
  State<EatPortions> createState() => _EatPortionsState();
}

class _EatPortionsState extends State<EatPortions>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  int get _count => widget.guests.clamp(1, 8);
  bool _sharing = false;
  bool _touched = false;
  late List<int> _portions = _allFor(0);

  List<int> _allFor(int guest) =>
      List.generate(_count, (i) => i == guest ? widget.quantity : 0);

  void _share() {
    final each = widget.quantity ~/ _count;
    final extra = widget.quantity % _count;
    _change(List.generate(_count, (i) => each + (i < extra ? 1 : 0)), true);
  }

  void _transfer(int guest, int change) {
    final next = [..._portions];
    next[guest] += change;
    next.first -= change;
    _change(next, true);
  }

  void _change(List<int> next, bool sharing) {
    assert(next.every((n) => n >= 0));
    assert(next.reduce((a, b) => a + b) == widget.quantity);
    setState(() {
      _touched = true;
      _sharing = sharing;
      _portions = next;
    });
    widget.onChanged(List.unmodifiable(next));
  }

  @override
  void didUpdateWidget(EatPortions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.quantity == oldWidget.quantity &&
        widget.guests == oldWidget.guests) {
      return;
    }
    if (_sharing) {
      // Honour the guest allocations while possible. Removed seats and
      // additional portions go to the host, who can redistribute them.
      var remaining = widget.quantity;
      final next = _allFor(0);
      for (var i = 1; i < _count && i < _portions.length; i++) {
        next[i] = _portions[i].clamp(0, remaining);
        remaining -= next[i];
      }
      next.first = remaining;
      _portions = next;
      _sharing = widget.quantity >= 2 && _count > 1;
    } else {
      final assigned = _portions.indexWhere((n) => n > 0);
      _portions = _allFor(assigned < _count ? assigned : 0);
    }
    if (!_touched) return;
    final resized = _portions;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(resized, _portions)) {
        widget.onChanged(List.unmodifiable(resized));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_count <= 1) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final ink = widget.colors?.textPrimary ?? scheme.onSurface;
    final paper = widget.colors?.background ?? scheme.surface;

    Widget choice(String text, bool selected, VoidCallback tap) => Semantics(
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: selected ? paper : ink,
          backgroundColor: selected ? ink : ink.withValues(alpha: .07),
          textStyle: AzText.button,
        ),
        onPressed: tap,
        child: Text(text),
      ),
    );

    Widget step(int i, bool more) => IconButton(
      tooltip: '${more ? 'Give one to' : 'Take one back from'} Guest ${i + 1}',
      style: IconButton.styleFrom(minimumSize: const Size.square(48)),
      color: ink,
      onPressed: _portions[more ? 0 : i] > 0
          ? () => _transfer(i, more ? 1 : -1)
          : null,
      icon: Icon(more ? HugeIconsStroke.plusSign : HugeIconsStroke.minusSign),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Who is this for?', style: AzText.title.copyWith(color: ink)),
        const SizedBox(height: AzSpace.sm),
        Wrap(
          spacing: AzSpace.sm,
          runSpacing: AzSpace.sm,
          children: [
            for (var i = 0; i < _count; i++)
              choice(
                i == 0 ? 'You' : 'Guest ${i + 1}',
                !_sharing && _portions[i] > 0,
                () => _change(_allFor(i), false),
              ),
            if (widget.quantity >= 2) choice('Share', _sharing, _share),
          ],
        ),
        const SizedBox(height: AzSpace.sm),
        if (_sharing) ...[
          Text(
            'You keep ${_portions.first} of ${widget.quantity}. Give a portion '
            'with + or take one back with −.',
            style: AzText.body.copyWith(color: ink),
          ),
          for (var i = 1; i < _count; i++)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Guest ${i + 1}',
                    style: AzText.body.copyWith(color: ink),
                  ),
                ),
                step(i, false),
                Text(
                  '${_portions[i]}',
                  semanticsLabel: 'Guest ${i + 1}, ${_portions[i]} portions',
                  style: AzText.button.copyWith(color: ink),
                ),
                step(i, true),
              ],
            ),
        ] else if (widget.quantity == 1)
          Text(
            'Choose two or more portions to share.',
            style: AzText.body.copyWith(color: ink),
          ),
      ],
    );
  }
}
