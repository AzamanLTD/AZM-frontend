// lib/business_stock/suppliers_screen.dart
// =============================================================================
// WHO WE BUY FROM: call them, see what was ordered, put a detail right.
//
// Somebody we ordered from stays with those orders, so they are hidden rather
// than removed; anybody else can go.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_stock/order_screen.dart';
import 'package:azaman/business_stock/stock_data.dart';
import 'package:azaman/business_stock/supplier_statement.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class SuppliersScreen extends ConsumerWidget {
  const SuppliersScreen({super.key, required this.businessId});

  final String businessId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(suppliersProvider(businessId));
    final access = ref.watch(handsProvider(businessId));
    final may =
        !read.hasError &&
        !read.isLoading &&
        !access.isLoading &&
        !access.hasError &&
        access.asData?.value.can('retail.manage') == true;
    Future<void> refresh() async {
      ref.invalidate(suppliersProvider(businessId));
      try {
        await ref.read(suppliersProvider(businessId).future);
      } catch (_) {
        // The page says it.
      }
    }

    Widget rows(AzTwoTone tone, SettingsLook look, List<Supplier> all) =>
        SettingsCard(
          tone: tone,
          children: [
            for (final s in all)
              SettingsRow(
                key: ValueKey('supplier-${s.id}'),
                look: look,
                icon: HugeIconsStroke.store01,
                title: s.name,
                subtitle: s.phone,
                onTap: () => pushWithHorizontalTransition<Object?>(
                  context,
                  SupplierScreen(businessId: businessId, supplierId: s.id),
                ),
              ),
          ],
        );

    return SettingsPage(
      title: 'Who we buy from',
      onRefresh: refresh,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (may) ...[
            SettingsButton(
              key: const ValueKey('supplier-add'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.add01,
              label: 'Add somebody',
              onTap: () => pushWithHorizontalTransition<Object?>(
                context,
                NewSupplier(businessId: businessId),
              ),
            ),
            const SizedBox(height: 14),
          ],
          ...read.when(
            skipLoadingOnRefresh: true,
            skipError: !SupplierAccess.refused(read.error),
            loading: () => const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: AzTurning(size: 26)),
              ),
            ],
            error: (e, _) => [
              SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: refresh,
              ),
            ],
            data: (all) {
              final shown = [
                for (final s in all)
                  if (!s.hidden) s,
              ];
              final hidden = [
                for (final s in all)
                  if (s.hidden) s,
              ];
              return [
                if (shown.isEmpty)
                  SettingsNote(
                    'Nobody yet. Add the market woman, the wholesaler or the '
                    'company you buy from.',
                    look: look,
                  )
                else
                  rows(tone, look, shown),
                if (hidden.isNotEmpty) ...[
                  SettingsGroupTitle('Hidden', look: look),
                  rows(tone, look, hidden),
                ],
              ];
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// The details of one, each a tap from being put right.
enum _Detail {
  name('Name', 'name', 200, HugeIconsStroke.store01),
  person('Who to ask for', 'contactName', 200, HugeIconsStroke.user),
  phone('Phone', 'phone', 50, HugeIconsStroke.call02),
  email('Email', 'email', 200, HugeIconsStroke.mail01),
  place('Where they are', 'address', 500, HugeIconsStroke.location01),
  notes('Good to know', 'notes', 1000, HugeIconsStroke.note01);

  const _Detail(this.label, this.field, this.longest, this.icon);

  final String label;
  final String field;
  final int longest;
  final IconData icon;

  String? of(Supplier s) => switch (this) {
    name => s.name,
    person => s.person,
    phone => s.phone,
    email => s.email,
    place => s.place,
    notes => s.notes,
  };
}

class SupplierScreen extends ConsumerStatefulWidget {
  const SupplierScreen({
    super.key,
    required this.businessId,
    required this.supplierId,
    this.call = launchUrl,
  });

  final String businessId;
  final String supplierId;
  final Future<bool> Function(Uri) call;

  @override
  ConsumerState<SupplierScreen> createState() => _SupplierScreenState();
}

class _SupplierScreenState extends ConsumerState<SupplierScreen> {
  bool _busy = false;
  String get _id => widget.businessId;

  bool _denied = false;
  late final String? _account;

  @override
  void initState() {
    super.initState();
    _account = ref.read(authProvider).user?.id;
  }

  // A denied read also invalidates the right to change this supplier.
  // Do not keep re-fetching the statement if the permission cache lags.
  void _deny() {
    if (!mounted || _denied) return;
    setState(() => _denied = true);
    ref.invalidate(handsProvider(_id));
  }

  /// Hides, shows again or removes.
  Future<void> _act(
    SupplierAccess access,
    Future<void> Function(StockApi) act,
    String done, {
    bool leave = false,
  }) async {
    if (_busy || _denied || !access.allowed(ref)) return;
    setState(() => _busy = true);
    try {
      await act(ref.read(stockApiProvider(_id)));
      if (!mounted || _denied || !access.allowed(ref)) return;
      say(context, done);
      if (leave) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted || _denied || !access.allowed(ref)) return;
      if (SupplierAccess.refused(e)) {
        _deny();
      } else {
        say(context, plainError(e), problem: true);
      }
    } finally {
      if (mounted) {
        if (!_denied && access.allowed(ref)) {
          ref.invalidate(suppliersProvider(_id));
        }
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final worker = ref.watch(authProvider.select((a) => a.user?.id));
    if (_denied || worker == null || worker.isEmpty || worker != _account) {
      return SettingsPage(
        title: 'Supplier',
        lower: (context, tone, look) => SettingsNote(
          'Access changed. Reopen the supplier to check your permissions.',
          look: look,
        ),
      );
    }
    final read = ref.watch(suppliersProvider(_id));
    final s = (SupplierAccess.refused(read.error) ? null : read.valueOrNull)
        ?.where((s) => s.id == widget.supplierId)
        .firstOrNull;
    final orders = ref.watch(goodsOrdersProvider(_id)).asData?.value;
    final theirs = [
      for (final o in orders ?? const <GoodsOrder>[])
        if (o.supplier?.id == widget.supplierId) o,
    ];
    final access = ref.watch(handsProvider(_id));
    final grant = access.asData?.value;
    final scope =
        !access.isLoading &&
            !access.hasError &&
            grant != null &&
            grant.can('retail.manage')
        ? SupplierAccess(_id, worker, grant, _deny)
        : null;
    final provider = supplierStatementProvider((_id, widget.supplierId));
    final statement = scope != null && s != null ? ref.watch(provider) : null;
    if (statement != null) {
      ref.listen(provider, (_, answer) {
        if (!answer.isLoading && SupplierAccess.refused(answer.error)) {
          _deny();
        }
      });
    }
    final confirmed = statement?.isLoading == false
        ? statement?.asData?.value
        : null;
    return SettingsPage(
      title: s?.name ?? 'Supplier',
      lower: (context, tone, look) => s == null
          ? Padding(
              padding: const EdgeInsets.only(top: 16),
              child: read.isLoading
                  ? const Center(child: AzTurning(size: 26))
                  : read.hasError
                  ? SettingsProblem(
                      tone: tone,
                      text: plainError(read.error),
                      onRetry: () => ref.invalidate(suppliersProvider(_id)),
                    )
                  : SettingsNote('They are not here any more.', look: look),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (s.phone case final phone?) ...[
                  const SizedBox(height: 16),
                  SettingsButton(
                    key: const ValueKey('supplier-call'),
                    look: look,
                    solid: true,
                    icon: HugeIconsStroke.call02,
                    label: 'Call $phone',
                    onTap: () => widget.call(
                      Uri(
                        scheme: 'tel',
                        path: phone.replaceAll(RegExp(r'[^0-9+]'), ''),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SettingsCard(
                  tone: tone,
                  children: [
                    for (final d in _Detail.values)
                      if (scope != null || d.of(s) != null)
                        SettingsRow(
                          key: ValueKey('supplier-${d.name}'),
                          look: look,
                          icon: d.icon,
                          title: d.label,
                          subtitle: d.of(s) ?? 'Add it',
                          onTap: scope != null && !_busy
                              ? () => pushWithHorizontalTransition<Object?>(
                                  context,
                                  _PutRight(
                                    access: scope,
                                    supplier: s,
                                    detail: d,
                                  ),
                                )
                              : null,
                        ),
                  ],
                ),
                if (statement != null && scope != null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: SettingsGroupTitle(
                          'Supplier statement',
                          look: look,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh statement',
                        icon: Icon(HugeIconsStroke.refresh, color: look.ink),
                        onPressed: statement.isLoading
                            ? null
                            : () => ref.invalidate(provider),
                      ),
                    ],
                  ),
                  if (confirmed != null)
                    SupplierStatementCard(
                      access: scope,
                      supplier: s,
                      statement: confirmed,
                      tone: tone,
                      look: look,
                    )
                  else if (statement.isLoading)
                    const Center(child: AzTurning(size: 26))
                  else
                    SettingsProblem(
                      tone: tone,
                      text: plainError(statement.error),
                      onRetry: () => ref.invalidate(provider),
                    ),
                ],
                if (theirs.isNotEmpty) ...[
                  SettingsGroupTitle('What we ordered', look: look),
                  SettingsCard(
                    tone: tone,
                    children: [
                      for (final o in theirs.take(20))
                        PastOrderRow(businessId: _id, order: o, look: look),
                    ],
                  ),
                ],
                if (scope != null && orders != null) ...[
                  const SizedBox(height: 14),
                  SettingsCard(
                    tone: tone,
                    children: [
                      if (s.hidden)
                        SettingsRow(
                          key: const ValueKey('supplier-show'),
                          look: look,
                          icon: HugeIconsStroke.view,
                          title: 'Show them again',
                          onTap: () => _act(
                            scope,
                            (api) => api.putRight(s.id, {'isActive': true}),
                            'They can be chosen again.',
                          ),
                        )
                      else
                        SettingsRow(
                          key: const ValueKey('supplier-hide'),
                          look: look,
                          icon: HugeIconsStroke.viewOffSlash,
                          title: 'Hide them',
                          subtitle: 'Their old orders stay',
                          onTap: () => _act(
                            scope,
                            (api) => api.putRight(s.id, {'isActive': false}),
                            'Hidden. Their orders stay.',
                          ),
                        ),
                      // The server also checks for older purchases.
                      if (!s.hidden &&
                          theirs.isEmpty &&
                          confirmed != null &&
                          confirmed.entries.isEmpty &&
                          !confirmed.hasMore)
                        SettingsRow(
                          key: const ValueKey('supplier-remove'),
                          look: look,
                          icon: HugeIconsStroke.delete02,
                          danger: true,
                          title: 'Remove them',
                          onTap: () => _act(
                            scope,
                            (api) => api.removeSupplier(s.id),
                            '${s.name} is removed.',
                            leave: true,
                          ),
                        ),
                    ],
                  ),
                ],
                // Leave room to scroll the last action above a confirmation.
                const SizedBox(height: 76),
              ],
            ),
    );
  }
}

/// One detail, on its own page.
class _PutRight extends ConsumerStatefulWidget {
  const _PutRight({
    required this.access,
    required this.supplier,
    required this.detail,
  });

  final SupplierAccess access;
  String get businessId => access.businessId;
  final Supplier supplier;
  final _Detail detail;

  @override
  ConsumerState<_PutRight> createState() => _PutRightState();
}

class _PutRightState extends ConsumerState<_PutRight>
    with SavesOnce<_PutRight> {
  late final _text = TextEditingController(
    text: widget.detail.of(widget.supplier) ?? '',
  );
  _Detail get _d => widget.detail;
  bool get _ready => _d != _Detail.name || _text.text.trim().isNotEmpty;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (!_ready || !widget.access.allowed(ref)) return;
    FocusScope.of(context).unfocus();
    save(() async {
      try {
        await ref.read(stockApiProvider(widget.businessId)).putRight(
          widget.supplier.id,
          {_d.field: _text.text.trim()},
        );
      } catch (e) {
        if (mounted &&
            widget.access.allowed(ref) &&
            SupplierAccess.refused(e)) {
          widget.access.denied();
        }
        rethrow;
      }
      if (!mounted || !widget.access.allowed(ref)) {
        throw const FormatException('Check your access again.');
      }
    }, after: () => ref.invalidate(suppliersProvider(widget.businessId)));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.allowed(ref, watch: true)) {
      return SettingsPage(
        title: 'Supplier',
        lower: (context, tone, look) => SettingsNote(
          'Access changed. Open the supplier again.',
          look: look,
        ),
      );
    }
    return PopScope(
      canPop: !busy,
      child: SettingsPage(
        title: widget.supplier.name,
        lower: (context, tone, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              _d.label,
              look: look,
              error: error,
              errorKey: const ValueKey('supplier-error'),
            ),
            StepField(
              key: const ValueKey('supplier-field'),
              tone: tone,
              look: look,
              controller: _text,
              label: _d.label,
              autofocus: true,
              lines: _d == _Detail.notes || _d == _Detail.place ? 4 : 1,
              keyboard: switch (_d) {
                _Detail.phone => TextInputType.phone,
                _Detail.email => TextInputType.emailAddress,
                _ => null,
              },
              capitals: switch (_d) {
                _Detail.name || _Detail.person => TextCapitalization.words,
                _Detail.email => TextCapitalization.none,
                _ => TextCapitalization.sentences,
              },
              only: [LengthLimitingTextInputFormatter(_d.longest)],
              onChanged: () => setState(() {}),
              onDone: _save,
            ),
            StepButtons(
              nextKey: const ValueKey('supplier-save'),
              look: look,
              label: 'Save',
              busy: busy,
              onNext: _ready ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Their name, then their number. Leaves with the [Supplier].
class NewSupplier extends ConsumerStatefulWidget {
  const NewSupplier({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<NewSupplier> createState() => _NewSupplierState();
}

class _NewSupplierState extends ConsumerState<NewSupplier>
    with SavesOnce<NewSupplier> {
  final _name = TextEditingController(), _phone = TextEditingController();
  int _step = 0;
  Supplier? _made;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _go(int step) {
    if (step == 1 && _name.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      error = null;
    });
  }

  void _save() {
    FocusScope.of(context).unfocus();
    final phone = _phone.text.trim();
    save(
      () async => _made = await ref
          .read(stockApiProvider(widget.businessId))
          .addSupplier(_name.text.trim(), phone: phone.isEmpty ? null : phone),
      words: () => '${_made!.name} is added.',
      after: () => ref.invalidate(suppliersProvider(widget.businessId)),
      answer: () => _made,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && _step == 0,
    onPopInvokedWithResult: (left, _) {
      if (!left && !busy) _go(0);
    },
    child: SettingsPage(
      title: 'Supplier',
      lower: (context, tone, look) => StepSlider(
        step: _step,
        child: Column(
          key: ValueKey('supplier-step-$_step'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _step == 0
              ? [
                  StepQuestion('Who do you buy from?', look: look),
                  StepField(
                    key: const ValueKey('supplier-name'),
                    tone: tone,
                    look: look,
                    controller: _name,
                    label: 'A person or a company',
                    capitals: TextCapitalization.words,
                    autofocus: true,
                    only: [LengthLimitingTextInputFormatter(200)],
                    onChanged: () => setState(() {}),
                    onDone: () => _go(1),
                  ),
                  StepButtons(
                    nextKey: const ValueKey('supplier-next'),
                    look: look,
                    label: 'Next',
                    onNext: _name.text.trim().isEmpty ? null : () => _go(1),
                  ),
                ]
              : [
                  StepQuestion(
                    'What is their number?',
                    look: look,
                    under:
                        'So you can call them or send them an order. You '
                        'can leave it out.',
                    error: error,
                    errorKey: const ValueKey('supplier-error'),
                  ),
                  StepField(
                    key: const ValueKey('supplier-phone'),
                    tone: tone,
                    look: look,
                    controller: _phone,
                    label: 'Phone',
                    keyboard: TextInputType.phone,
                    autofocus: true,
                    only: [LengthLimitingTextInputFormatter(50)],
                    onChanged: () => setState(() {}),
                    onDone: _save,
                  ),
                  StepButtons(
                    nextKey: const ValueKey('supplier-save'),
                    look: look,
                    label: _phone.text.trim().isEmpty
                        ? 'Add without a number'
                        : 'Add',
                    busy: busy,
                    onBack: () => _go(0),
                    onNext: _save,
                  ),
                ],
        ),
      ),
    ),
  );
}

/// An order in a list: when, how it stands, what it cost.
class PastOrderRow extends StatelessWidget {
  const PastOrderRow({
    super.key,
    required this.businessId,
    required this.order,
    required this.look,
    this.showFrom = false,
  });

  final String businessId;
  final GoodsOrder order;
  final SettingsLook look;
  final bool showFrom;

  @override
  Widget build(BuildContext context) {
    final at = order.cameAt ?? order.made;
    final day = at == null ? '—' : DateFormat('EEE d MMM').format(at);
    final state = switch (order.state) {
      OrderState.draft => 'Draft',
      OrderState.onTheWay => 'On the way',
      OrderState.came => 'Came',
      OrderState.cancelled => 'Cancelled',
    };
    return SettingsRow(
      key: ValueKey('order-${order.id}'),
      look: look,
      icon: switch (order.state) {
        OrderState.draft => HugeIconsStroke.taskDaily01,
        OrderState.onTheWay => HugeIconsStroke.deliveryTruck01,
        OrderState.came => HugeIconsStroke.packageReceive,
        OrderState.cancelled => HugeIconsStroke.cancel01,
      },
      title: showFrom ? order.from : day,
      subtitle: showFrom ? '$state · $day' : state,
      value: cedis(order.total),
      onTap: () => pushWithHorizontalTransition<Object?>(
        context,
        GoodsOrderScreen(businessId: businessId, orderId: order.id),
      ),
    );
  }
}
