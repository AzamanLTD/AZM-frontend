// lib/business_people/pay_steps.dart
// =============================================================================
// PAY: by the month or by the hour, then how much. In cedis, as typed.
//
// It is what was agreed. Azaman does not pay wages yet, and the page says so.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/security/step_slider.dart';

class PaySteps extends ConsumerStatefulWidget {
  const PaySteps({super.key, required this.businessId, required this.person});

  final String businessId;
  final Person person;

  @override
  ConsumerState<PaySteps> createState() => _PayStepsState();
}

class _PayStepsState extends ConsumerState<PaySteps> {
  late bool _hourly = widget.person.hourly;
  late final _amount = TextEditingController(text: _known);
  bool _asksAmount = false;
  bool _busy = false;
  String? _error;

  String get _known =>
      (widget.person.hourly
          ? widget.person.hourlyGhs
          : widget.person.monthlyGhs) ??
      '';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  String? get _exact {
    final exact = twoPlaces(_amount.text);
    return exact == null || exact.replaceAll(RegExp('[0.]'), '').isEmpty
        ? null
        : exact;
  }

  Future<void> _save() async {
    final amount = _exact;
    if (_busy || amount == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final p = widget.person;
    try {
      await ref
          .read(peopleApiProvider(widget.businessId))
          .setPay(p, hourly: _hourly, amount: amount);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    ref.invalidate(peopleProvider(widget.businessId));
    say(
      context,
      '${p.name} earns ${AzMoney.ghsExact(amount)} '
      '${_hourly ? 'an hour' : 'a month'}. They have been told.',
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: SettingsPage(
      title: 'Pay',
      lower: (context, tone, look) {
        Widget title(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 14),
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: TextStyle(
                color: look.ink,
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),
        );
        return StepSlider(
          step: _asksAmount ? 1 : 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _asksAmount
                ? [
                    title('How much ${_hourly ? 'an hour' : 'a month'}?'),
                    TextField(
                      key: const ValueKey('pay-amount'),
                      controller: _amount,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d{0,9}(\.\d{0,2})?'),
                        ),
                      ],
                      onChanged: (_) => setState(() => _error = null),
                      style: TextStyle(
                        color: look.ink,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                      cursorColor: look.ink,
                      decoration: InputDecoration(
                        prefixText: 'GH₵ ',
                        prefixStyle: TextStyle(
                          color: look.quietInk,
                          fontSize: 26,
                        ),
                        errorText: _error,
                        errorMaxLines: 3,
                        filled: true,
                        fillColor: tone.lowerCard,
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(24)),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    SettingsNote(
                      'This is what you agreed. You pay it yourself; Azaman '
                      'works out the sum from the hours.',
                      look: look,
                    ),
                    StepButtons(
                      nextKey: const ValueKey('pay-save'),
                      look: look,
                      label: 'Save',
                      busy: _busy,
                      onBack: () => setState(() => _asksAmount = false),
                      onNext: _exact == null ? null : _save,
                    ),
                  ]
                : [
                    title('How is ${widget.person.name} paid?'),
                    for (final hourly in const [false, true])
                      ChoiceCard(
                        key: ValueKey(hourly ? 'pay-hour' : 'pay-month'),
                        tone: tone,
                        title: hourly ? 'By the hour' : 'By the month',
                        words: hourly
                            ? 'The hours they clock in are counted.'
                            : 'The same amount every month.',
                        chosen: _hourly == hourly,
                        onTap: () => setState(() {
                          if (_hourly != hourly) _amount.clear();
                          _hourly = hourly;
                        }),
                      ),
                    StepButtons(
                      nextKey: const ValueKey('pay-next'),
                      look: look,
                      label: 'Next',
                      onNext: () => setState(() => _asksAmount = true),
                    ),
                  ],
          ),
        );
      },
    ),
  );
}
