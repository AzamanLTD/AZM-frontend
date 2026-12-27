// lib/business_goods/good_steps.dart
// =============================================================================
// ONE THING TO SELL, ONE QUESTION AT A TIME
//
//   name      what it is called
//   price     what it costs, in cedis
//   picture   one picture, made ready in the photo studio; may wait
//   section   where it stands: Rice, Shoes; asked when there are sections
//   stock     how many there are; asked of shops, may be left uncounted
//
// Adding asks these and saves once, at the end. Correcting opens on the one
// thing that was tapped. With sizes, the stock question counts each size.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_goods/goods_screen.dart' show readGoodsAgain;
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/picture_row.dart' show OnePicture;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/photo_studio/photo_studio.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum GoodQuestion {
  name,
  price,
  picture,
  section,
  stock,
  words,
  cost,
  codes,
  lowAt,
  arrives,
}

typedef PhotoMaker = Future<ProductPhoto?> Function(BuildContext context);

class GoodSteps extends ConsumerStatefulWidget {
  const GoodSteps.add({super.key, required this.businessId, this.makePhoto})
    : good = null,
      only = null,
      sizes = null;

  const GoodSteps.correct({
    super.key,
    required this.businessId,
    required WholeGood this.good,
    required GoodQuestion this.only,
    this.sizes,
  }) : makePhoto = null;

  final String businessId;
  final WholeGood? good;

  /// The one thing being corrected; null when adding.
  final GoodQuestion? only;

  /// Sizes changed just now and not saved: they go with their count.
  final List<ChoiceGroup>? sizes;
  final PhotoMaker? makePhoto;

  @override
  ConsumerState<GoodSteps> createState() => _GoodStepsState();
}

class _GoodStepsState extends ConsumerState<GoodSteps> {
  /// One save, however often it is sent.
  String _key = const Uuid().v4();

  WholeGood? get _whole => widget.good;
  Good? get _good => widget.good?.good;

  late GoodQuestion _step = widget.only ?? GoodQuestion.name;
  late final _name = TextEditingController(text: _good?.name);
  late final _price = TextEditingController(text: _good?.price);
  late final _words = TextEditingController(text: _whole?.words);
  late final _cost = TextEditingController(text: _whole?.cost);
  late final _sku = TextEditingController(text: _whole?.sku);
  late final _barcode = TextEditingController(text: _whole?.barcode);
  late final _arrives = TextEditingController(text: _whole?.arrives);
  late final _lowAt = TextEditingController(text: _whole?.lowAt?.toString());
  late final _left = TextEditingController(text: _good?.left?.toString());
  final _newSection = TextEditingController();
  late String? _sectionId = _good?.sectionId;
  ProductPhoto? _photo;

  /// The group that is counted one by one; null counts all together.
  late ChoiceGroup? _by = _countFirst();
  final _sizeLeft = <String, TextEditingController>{};

  bool _busy = false;
  String? _error;

  bool get _adding => _whole == null;

  List<ChoiceGroup> get _countable => widget.sizes != null
      ? [
          for (final g in widget.sizes!)
            if (g.must && g.choices.isNotEmpty) g,
        ]
      : _whole?.countable ?? const [];

  ChoiceGroup? _countFirst() {
    if (_countable.isEmpty) return null;
    for (final g in _countable) {
      if (g.name == _good?.countedGroup) return g;
    }
    // Counted as one figure so far: stay with that until the person changes it.
    return (_good?.counted ?? false) && widget.sizes == null
        ? null
        : _countable.first;
  }

  TextEditingController _leftOf(String size) =>
      _sizeLeft[size] ??= TextEditingController(
        text: [
          for (final s in _good?.leftBySize ?? const <SizeLeft>[])
            if (s.name == size) '${s.left}',
        ].firstOrNull,
      );

  @override
  void dispose() {
    for (final c in [
      _name,
      _price,
      _words,
      _cost,
      _sku,
      _barcode,
      _arrives,
      _lowAt,
      _left,
      _newSection,
      ..._sizeLeft.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _isShop =>
      switch (ref.read(handsProvider(widget.businessId)).valueOrNull?.kind) {
        'RETAIL' => true,
        _ => false,
      };

  List<GoodQuestion> get _order => [
    GoodQuestion.name,
    GoodQuestion.price,
    GoodQuestion.picture,
    if (ref.read(sectionsProvider(widget.businessId)).valueOrNull?.isNotEmpty ??
        false)
      GoodQuestion.section,
    if (_isShop) GoodQuestion.stock,
  ];

  static bool _amount(TextEditingController c) =>
      ownerCediPriceText(c.text) != null;

  static bool _whole0(TextEditingController c) =>
      (int.tryParse(c.text.trim()) ?? -1) >= 0;

  bool get _answered => switch (_step) {
    GoodQuestion.name => _name.text.trim().length >= 2,
    GoodQuestion.price => _amount(_price),
    GoodQuestion.stock when _by != null => _by!.choices.every(
      (c) => _whole0(_leftOf(c.name)),
    ),
    GoodQuestion.stock => _left.text.trim().isEmpty || _whole0(_left),
    GoodQuestion.cost => _cost.text.trim().isEmpty || _amount(_cost),
    _ => true,
  };

  Json _fields(GoodQuestion q) => switch (q) {
    GoodQuestion.name => {'name': _name.text.trim()},
    GoodQuestion.price => ownerCediPriceField(_price.text, _good?.price),
    GoodQuestion.picture =>
      _photo == null
          ? const {}
          : {
              'imageUrls': [_photo!.imageUrl],
              'media': _photo!.media,
            },
    GoodQuestion.section => {'catalogSectionId': _sectionId},
    GoodQuestion.words => {'description': _words.text.trim()},
    GoodQuestion.cost => {
      'costPriceGhs': _cost.text.trim().isEmpty
          ? null
          : ownerCediPriceText(_cost.text),
    },
    GoodQuestion.codes => {
      'sku': _sku.text.trim(),
      'barcode': _barcode.text.trim(),
    },
    GoodQuestion.lowAt => {'lowStockThreshold': int.tryParse(_lowAt.text)},
    GoodQuestion.arrives => {'estimatedDelivery': _arrives.text.trim()},
    GoodQuestion.stock => _stock(),
  };

  Json _stock() {
    final by = _by;
    if (by == null) {
      return {
        'stockQty': int.tryParse(_left.text.trim()),
        if (!_adding) 'expectedStockQty': _good!.left,
        if (_good?.countedGroup != null) 'stockBySize': null,
      };
    }
    return {
      if (widget.sizes != null)
        'variants': [for (final g in widget.sizes!) g.sentAsSize],
      'countedGroup': by.name,
      'stockBySize': [
        for (final c in by.choices)
          {'name': c.name, 'left': int.parse(_leftOf(c.name).text.trim())},
      ],
      if (_good!.countedGroup == null)
        'expectedStockQty': _good!.left
      else
        'expectedStockBySize': [
          for (final s in _good!.leftBySize) {'name': s.name, 'left': s.left},
        ],
    };
  }

  void _back() => setState(() {
    _error = null;
    _step = _order[_order.indexOf(_step) - 1];
  });

  void _next() {
    if (!_answered || _busy) return;
    if (_adding && _step != _order.last) {
      setState(() {
        _error = null;
        _step = _order[_order.indexOf(_step) + 1];
      });
      return;
    }
    _save();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(goodsApiProvider(widget.businessId));
    try {
      if (_step == GoodQuestion.section && _newSection.text.trim().isNotEmpty) {
        _sectionId = (await api.addSection(_newSection.text.trim())).id;
        _newSection.clear();
      }
      if (_adding) {
        await api.add({for (final q in _order) ..._fields(q)}, key: _key);
      } else {
        final fields = _fields(_step);
        // The same price again is no new price.
        if (fields.isEmpty) {
          if (mounted) Navigator.of(context).pop();
          return;
        }
        await api.correct(_good!, fields, key: _key);
      }
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      // A clear refusal ends this save. When the answer never came, or the
      // server broke off, it may have been done: the same key goes again.
      if (e is ApiException && e.statusCode < 500) {
        _key = const Uuid().v4();
      }
      readGoodsAgain(ref, widget.businessId);
      final code = e is ApiException ? e.code : null;
      setState(() {
        _busy = false;
        _error = code == 'PRODUCT_CHANGED'
            ? 'Somebody changed it a moment ago. Go back to see it as it is '
                  'now, then change it again.'
            : plainError(e);
        if (_adding && code == 'NAME_REQUIRED') _step = GoodQuestion.name;
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    readGoodsAgain(ref, widget.businessId);
    say(context, _adding ? '${_name.text.trim()} is on sale.' : 'Saved.');
    Navigator.of(context).pop(true);
  }

  Future<void> _takePhoto() async {
    final accent = ref.read(themeProvider).colors.accent;
    final api = ref.read(goodsApiProvider(widget.businessId));
    final photo =
        await (widget.makePhoto?.call(context) ??
            openProductPhotoStudio(
              context,
              accent: accent,
              upload: (file) => api.picture(file, folder: 'products'),
            ));
    if (photo != null && mounted) setState(() => _photo = photo);
  }

  @override
  Widget build(BuildContext context) {
    // Sections decide whether that question is asked.
    if (_adding || _step == GoodQuestion.section) {
      ref.watch(sectionsProvider(widget.businessId));
    }
    final words = GoodsWords.of(
      ref.watch(handsProvider(widget.businessId)).valueOrNull?.kind ?? '',
    );
    final order = _order;
    final last = _step == order.last;
    return PopScope(
      canPop: !_busy && (!_adding || _step == order.first),
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy) _back();
      },
      child: SettingsPage(
        title: _good?.name ?? 'Add a ${words.one}',
        lower: (context, tone, look) => StepSlider(
          step: _step.index,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StepQuestion(
                _asks(words),
                look: look,
                under: _under(words),
                error: _error,
                errorKey: const ValueKey('good-error'),
              ),
              ..._answers(tone, look, words),
              StepButtons(
                nextKey: const ValueKey('good-next'),
                look: look,
                label: !_adding
                    ? 'Save'
                    : last
                    ? 'Put it on sale'
                    : _step == GoodQuestion.picture && _photo == null
                    ? 'Later'
                    : 'Next',
                busy: _busy,
                onBack: _adding && _step != order.first ? _back : null,
                onNext: _answered ? _next : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _asks(GoodsWords words) => switch (_step) {
    GoodQuestion.name => 'What is it called?',
    GoodQuestion.price => 'What does it cost?',
    GoodQuestion.picture => 'What does it look like?',
    GoodQuestion.section => 'Where does it belong?',
    GoodQuestion.stock =>
      _by == null ? 'How many do you have?' : 'How many of each?',
    GoodQuestion.words => 'What should a customer know?',
    GoodQuestion.cost => 'What did you pay for it?',
    GoodQuestion.codes => 'What are its codes?',
    GoodQuestion.lowAt => 'When should we warn you?',
    GoodQuestion.arrives => 'How long until the customer has it?',
  };

  String? _under(GoodsWords words) => switch (_step) {
    GoodQuestion.price =>
      (_whole?.sizes.isNotEmpty ?? false)
          ? 'Sizes and extras add to this price.'
          : null,
    GoodQuestion.picture =>
      '${words.one[0].toUpperCase()}${words.one.substring(1)}s with a picture '
          'are found and bought more easily.',
    GoodQuestion.stock when _by == null =>
      'Leave it empty if you do not count.',
    GoodQuestion.cost => 'Only you and those who look after the stock see it.',
    GoodQuestion.lowAt => 'When this many are left.',
    _ => null,
  };

  List<Widget> _answers(
    AzTwoTone tone,
    SettingsLook look,
    GoodsWords words,
  ) => switch (_step) {
    GoodQuestion.name => [
      _field(tone, look, 'good-name', _name, words.example, last: true),
    ],
    GoodQuestion.price => [_money(tone, look, 'good-price', _price, 'Price')],
    GoodQuestion.cost => [_money(tone, look, 'good-cost', _cost, 'Cost')],
    GoodQuestion.picture => [
      Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: OnePicture(url: _photo?.imageUrl, look: look, side: 168),
        ),
      ),
      SettingsButton(
        key: const ValueKey('good-photo'),
        look: look,
        icon: HugeIconsStroke.camera01,
        label: _photo == null ? 'Take or choose a picture' : 'Another picture',
        onTap: _busy ? null : _takePhoto,
      ),
    ],
    GoodQuestion.section => [
      for (final s
          in ref.watch(sectionsProvider(widget.businessId)).valueOrNull ??
              const <Section>[])
        ChoiceCard(
          key: ValueKey('good-section-${s.id}'),
          tone: tone,
          title: s.name,
          chosen: _sectionId == s.id && _newSection.text.trim().isEmpty,
          onTap: () => setState(() {
            _sectionId = _sectionId == s.id ? null : s.id;
            _newSection.clear();
          }),
        ),
      if (!_adding)
        _field(
          tone,
          look,
          'good-section-new',
          _newSection,
          'Or a new section',
          last: true,
        ),
    ],
    GoodQuestion.words => [
      StepField(
        key: const ValueKey('good-words'),
        tone: tone,
        look: look,
        controller: _words,
        label: 'In a sentence or two',
        lines: 6,
        onChanged: () => setState(() => _error = null),
      ),
    ],
    GoodQuestion.codes => [
      _field(tone, look, 'good-sku', _sku, 'Your own code (SKU)'),
      const SizedBox(height: 10),
      _field(tone, look, 'good-barcode', _barcode, 'Barcode', last: true),
    ],
    GoodQuestion.lowAt => [
      _field(
        tone,
        look,
        'good-low',
        _lowAt,
        'For example 5',
        number: true,
        last: true,
      ),
    ],
    GoodQuestion.arrives => [
      _field(tone, look, 'good-arrives', _arrives, words.waits, last: true),
    ],
    GoodQuestion.stock => _stockAnswers(tone, look),
  };

  List<Widget> _stockAnswers(AzTwoTone tone, SettingsLook look) {
    final by = _by;
    return [
      if (by == null)
        _field(
          tone,
          look,
          'good-left',
          _left,
          'How many',
          number: true,
          last: true,
        )
      else
        for (final (i, c) in by.choices.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          _field(
            tone,
            look,
            'good-left-${c.name}',
            _leftOf(c.name),
            c.name,
            number: true,
            last: i == by.choices.length - 1,
          ),
        ],
      if (_countable.isNotEmpty && widget.sizes == null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final g in _countable)
                if (g.name != by?.name)
                  SettingsButton(
                    key: ValueKey('good-count-${g.name}'),
                    look: look,
                    label: 'Count each ${g.name.toLowerCase()}',
                    onTap: () => setState(() => _by = g),
                  ),
              if (by != null)
                SettingsButton(
                  key: const ValueKey('good-count-all'),
                  look: look,
                  label: 'Count all together',
                  onTap: () => setState(() => _by = null),
                ),
            ],
          ),
        ),
    ];
  }

  Widget _money(
    AzTwoTone tone,
    SettingsLook look,
    String key,
    TextEditingController c,
    String label,
  ) => StepField(
    key: ValueKey(key),
    tone: tone,
    look: look,
    controller: c,
    label: label,
    prefix: 'GH₵ ',
    size: 24,
    autofocus: true,
    keyboard: const TextInputType.numberWithOptions(decimal: true),
    only: [cedisTyped],
    onChanged: () => setState(() => _error = null),
    onDone: _next,
  );

  Widget _field(
    AzTwoTone tone,
    SettingsLook look,
    String key,
    TextEditingController c,
    String label, {
    bool number = false,
    bool last = false,
  }) => StepField(
    key: ValueKey(key),
    tone: tone,
    look: look,
    controller: c,
    label: label,
    keyboard: number ? TextInputType.number : null,
    only: number
        ? [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ]
        : null,
    onChanged: () => setState(() => _error = null),
    onDone: last ? _next : null,
  );
}
