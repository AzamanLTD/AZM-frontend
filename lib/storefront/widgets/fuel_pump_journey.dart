import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'pump_display.dart';
import 'package:azaman/models/business_models.dart';
import '../models/store_presentation.dart';

/// The station publishes a layout, not pump availability or a price feed.
/// This ticket stays on the customer's device and cannot authorise a sale.
class FuelPumpJourney extends StatefulWidget {
  const FuelPumpJourney({
    super.key,
    required this.design,
    required this.brand,
    required this.branches,
    required this.retry,
    this.previewStation = false,
  });
  final StorePresentation? design;
  final Color brand;
  final List<BusinessLocation> branches;
  final VoidCallback retry;

  /// The studio absorbs taps, so it shows the first editable step for its
  /// one real branch. A customer still has to confirm their station.
  final bool previewStation;
  @override
  State<FuelPumpJourney> createState() => _FuelPumpJourneyState();
}

class _FuelPumpJourneyState extends State<FuelPumpJourney> {
  final pump = TextEditingController(), amount = TextEditingController();
  String? branchId, grade;
  bool filling = false, reviewing = false;
  bool get board => widget.design?.template != 'pump_ticket';
  bool get validPump => RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(pump.text);
  int? get pesewas {
    final value = amount.text;
    if (!RegExp(r'^\d{1,6}(\.\d{1,2})?$').hasMatch(value)) return null;
    final parts = value.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  }

  void reset(String? id) {
    branchId = id;
    grade = null;
    pump.clear();
    amount.clear();
    filling = false;
    reviewing = false;
  }

  @override
  void didUpdateWidget(FuelPumpJourney oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.design?.template != widget.design?.template ||
        (branchId != null &&
            !widget.branches.any((b) => b.id == branchId && b.isActive))) {
      reset(null);
    }
  }

  @override
  void dispose() {
    pump.dispose();
    amount.dispose();
    super.dispose();
  }

  String name(BusinessLocation b) => [
    b.label,
    b.city ?? '',
    b.address,
  ].map((v) => v.trim()).where((v) => v.isNotEmpty).toSet().join(' · ');
  @override
  Widget build(BuildContext context) {
    final branches = widget.branches
        .where((b) => b.isActive && b.id.isNotEmpty && name(b).isNotEmpty)
        .toList();
    final current = widget.previewStation && branches.length == 1
        ? branches.single
        : branches.where((b) => b.id == branchId).firstOrNull;
    final design = widget.design;
    final tone = switch (design?.palette) {
      'clay' => const Color(0xff883619),
      'plum' => const Color(0xff64234d),
      'ocean' => const Color(0xff174c72),
      'ink' => const Color(0xff232633),
      'brand' => Color.alphaBlend(
        const Color(0x990b2421),
        widget.brand.withAlpha(255),
      ),
      _ => const Color(0xff103d33),
    };
    const lime = Color(0xffc0f584);
    const ink = Color(0xff122e29);
    final gap =
        design?.density == 'compact' || MediaQuery.sizeOf(context).height < 740
        ? 10.0
        : 16.0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = dark ? const Color(0xff17221f) : const Color(0xfff7f6ee);
    final text = dark ? Colors.white : ink;
    final font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    final title = TextStyle(
      fontFamily: font,
      fontSize: 22,
      fontWeight: FontWeight.w700,
      color: text,
      height: 1.2,
    );
    final shortKeys =
        MediaQuery.textScalerOf(context).scale(15) > 20 ||
        MediaQuery.sizeOf(context).width < 350;
    Widget button(
      String label,
      VoidCallback? action, {
      bool primary = false,
      bool selected = false,
      double size = 15,
    }) {
      return Semantics(
        selected: selected ? true : null,
        child: FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: Size(
              48,
              size == 24
                  ? (MediaQuery.textScalerOf(context).scale(24) * 1.2 + 20)
                        .clamp(48.0, double.infinity)
                        .toDouble()
                  : 52,
            ),
            disabledBackgroundColor: dark
                ? const Color(0xff38463e)
                : const Color(0xffdce2db),
            disabledForegroundColor: dark
                ? Colors.white70
                : const Color(0xff45564c),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            backgroundColor: selected
                ? lime
                : primary
                ? tone
                : dark
                ? const Color(0xff2a3c36)
                : Colors.white,
            foregroundColor: selected
                ? ink
                : primary
                ? Colors.white
                : text,
            textStyle: TextStyle(
              fontFamily: font,
              fontSize: label == 'Del' || label == 'C' ? 15 : size,
              fontWeight: FontWeight.w700,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          onPressed: action,
          child: Text(
            shortKeys
                ? label
                : label == 'Del'
                ? 'Delete'
                : label == 'C'
                ? 'Clear'
                : label,
            semanticsLabel: label == 'C'
                ? 'Clear number'
                : label == 'Del'
                ? 'Delete digit'
                : null,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    Widget field(
      TextEditingController ctrl,
      String label, {
      bool decimal = false,
    }) => TextField(
      controller: ctrl,
      style: TextStyle(color: text, fontSize: 24, fontWeight: FontWeight.w700),
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [
        if (!decimal) FilteringTextInputFormatter.digitsOnly,
        if (!decimal) FilteringTextInputFormatter.deny(RegExp(r'^0+')),
        if (!decimal) LengthLimitingTextInputFormatter(3),
      ],
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        errorText: ctrl.text.isEmpty
            ? null
            : decimal
            ? (pesewas == null || pesewas == 0
                  ? 'Enter a positive amount with up to two decimals'
                  : null)
            : validPump
            ? null
            : 'Use a pump number from 1 to 999',
      ),
    );
    Widget keys(
      List<String> labels,
      void Function(String) onTap, {
      String? selected,
      int columns = 3,
      double size = 16,
    }) => LayoutBuilder(
      builder: (context, c) {
        final count =
            MediaQuery.textScalerOf(context).scale(16) > 22 && size < 20
            ? 1
            : columns;
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final label in labels)
              SizedBox(
                width: (c.maxWidth - 6 * (count - 1)) / count,
                child: button(
                  label,
                  () => onTap(label),
                  selected: label == selected,
                  size: size,
                ),
              ),
          ],
        );
      },
    );
    final selectedHeading = design?.heading.trim() ?? '';
    final customHeading =
        selectedHeading.isNotEmpty &&
        const {'pump_board', 'pump_ticket'}.contains(design?.template);
    final short = MediaQuery.sizeOf(context).height < 740;
    final plateHeight = reviewing
        ? 0.0
        : filling || !board
        ? (short ? 92.0 : 145.0)
        : (MediaQuery.sizeOf(context).height - 510)
              .clamp(112.0, 274.0)
              .toDouble();
    final stackStation =
        MediaQuery.textScalerOf(context).scale(14) > 18 ||
        MediaQuery.sizeOf(context).width < 350;
    final headerInk = dark ? Colors.white : ink;
    final stationText = current == null
        ? 'Confirm your station'
        : current.label.trim().isEmpty
        ? name(current)
        : current.label.trim();
    final address =
        current == null ||
            design?.showDescription == false ||
            current.label.trim().isEmpty
        ? ''
        : [current.city ?? '', current.address]
              .map((v) => v.trim())
              .where((v) => v.isNotEmpty && v != stationText)
              .toSet()
              .join(' · ');
    return ColoredBox(
      color: paper,
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: font,
          color: text,
          fontSize: 15,
          height: 1.35,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                color: dark ? const Color(0xff35413c) : const Color(0xfffae2ae),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(26),
                ),
              ),
              padding: EdgeInsets.fromLTRB(gap, 8, gap, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flex(
                    direction: stackStation ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: stackStation
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        flex: stackStation ? 0 : 1,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stationText,
                              style: title.copyWith(
                                fontSize: 19,
                                color: headerInk,
                              ),
                            ),
                            if (address.isNotEmpty)
                              Text(
                                address,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: headerInk,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (current != null && branches.length > 1)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: headerInk,
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () => setState(() => reset(null)),
                          child: const Text('Change station'),
                        ),
                    ],
                  ),
                  if (!reviewing && branches.isNotEmpty)
                    PumpDisplay(
                      number: pump.text,
                      tone: tone,
                      height: current == null ? 160 : plateHeight,
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.all(gap),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (current == null) ...[
                    if (branches.isEmpty) ...[
                      const Text('No station details available.'),
                      button('Try again', widget.retry),
                    ] else ...[
                      const Text(
                        'Choose the station where you are filling up.',
                      ),
                      for (final b in branches) ...[
                        SizedBox(height: gap),
                        button(
                          name(b),
                          () => setState(() => reset(b.id)),
                          primary: branches.length == 1,
                        ),
                      ],
                    ],
                  ] else if (reviewing) ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        'NOT PAID',
                        textAlign: TextAlign.center,
                        style: title,
                      ),
                    ),
                    const Text(
                      'Show the attendant',
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: gap),
                    Container(
                      padding: EdgeInsets.all(gap),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'Pump ${pump.text}',
                            style: title.copyWith(color: ink, fontSize: 38),
                            textAlign: TextAlign.center,
                          ),
                          const Divider(height: 32),
                          Text(grade!, style: title.copyWith(color: ink)),
                          Text(
                            'GH₵ ${(pesewas! / 100).toStringAsFixed(2)}',
                            textAlign: TextAlign.center,
                            style: title.copyWith(color: ink, fontSize: 32),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: gap),
                    const Text(
                      'This request stays on your phone. It cannot activate the pump.',
                    ),
                    SizedBox(height: gap),
                    button(
                      'Edit request',
                      () => setState(() => reviewing = false),
                      primary: true,
                    ),
                    button('Start over', () => setState(() => reset(null))),
                  ] else ...[
                    if (customHeading && !filling)
                      Text(
                        selectedHeading,
                        style: title,
                        textAlign: TextAlign.center,
                      ),
                    if (board && !filling) ...[
                      const Text(
                        'Enter the number on your pump',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      keys(
                        [
                          '1',
                          '2',
                          '3',
                          '4',
                          '5',
                          '6',
                          '7',
                          '8',
                          '9',
                          'C',
                          '0',
                          'Del',
                        ],
                        (key) => setState(() {
                          if (key == 'C') {
                            pump.clear();
                          } else if (key == 'Del') {
                            if (pump.text.isNotEmpty) {
                              pump.text = pump.text.substring(
                                0,
                                pump.text.length - 1,
                              );
                            }
                          } else if (pump.text.length < 3 &&
                              !(pump.text.isEmpty && key == '0')) {
                            pump.text += key;
                          }
                        }),
                        size: 24,
                      ),
                      SizedBox(height: gap),
                      button(
                        validPump
                            ? 'Continue with pump ${pump.text}'
                            : 'Enter pump number',
                        validPump ? () => setState(() => filling = true) : null,
                        primary: true,
                      ),
                    ] else ...[
                      if (board)
                        button(
                          'Change pump',
                          () => setState(() => filling = false),
                        )
                      else ...[
                        SizedBox(height: gap),
                        field(pump, 'Pump number'),
                      ],
                      SizedBox(height: gap),
                      const Text('Which fuel do you need?'),
                      const SizedBox(height: 8),
                      keys(
                        ['Petrol', 'Diesel', 'LPG'],
                        (v) => setState(() => grade = v),
                        selected: grade,
                      ),
                      SizedBox(height: gap),
                      field(amount, 'Amount in GH₵', decimal: true),
                      const SizedBox(height: 10),
                      keys(
                        ['50', '100', '200', '500'],
                        (v) => setState(() => amount.text = v),
                        selected: amount.text,
                        columns: 4,
                      ),
                      SizedBox(height: gap),
                      button(
                        'Review request',
                        validPump && grade != null && (pesewas ?? 0) > 0
                            ? () {
                                FocusScope.of(context).unfocus();
                                setState(() => reviewing = true);
                              }
                            : null,
                        primary: true,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
