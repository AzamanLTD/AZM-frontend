import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/marketplace/shop/confirmed_fulfilment.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

bool canSetDelivery(StaffAccess access) =>
    const {'RETAIL', 'FOOD_BEVERAGE'}.contains(access.business.category) &&
    access.canAny(const ['retail.manage', 'storefront.manage']);

const _path = '/business-os/shop/fulfilment-settings';

typedef _Plan = ({bool own, String primary, String backup});
typedef _Options = ({bool pickup, bool delivery, _Plan? plan});

String? _problem(
  _Options options, {
  required bool restaurant,
  required bool tableOrdering,
}) {
  if (!options.pickup && !options.delivery && !tableOrdering) {
    return 'Keep pickup or delivery on.';
  }
  final plan = options.plan;
  if (plan == null) {
    return options.delivery && !restaurant
        ? 'Choose a rider or a courier.'
        : null;
  }
  if (plan.primary.isEmpty && plan.backup.isNotEmpty) {
    return 'Enter the primary service first.';
  }
  if (!plan.own && plan.primary.isEmpty) {
    return 'Use store riders or enter a primary service.';
  }
  if (plan.backup.isNotEmpty &&
      plan.backup.toLowerCase() == plan.primary.toLowerCase()) {
    return 'Choose a different backup service.';
  }
  if ([
    plan.primary,
    plan.backup,
  ].any((s) => s.length > 60 || RegExp(r'[\x00-\x1f]').hasMatch(s))) {
    return 'Use up to 60 characters for each service name.';
  }
  return null;
}

// Private responses must be complete. Never replace an unreadable plan with defaults.
_Options _read(Json response, {required bool restaurant}) {
  final values = readMap(response['options']);
  final raw = values['deliveryPlan'];
  _Plan? plan;
  if (raw != null) {
    final data = readMap(raw);
    final names = (data['couriers'] as List).cast<String>();
    if (names.length > 2 || names.any((name) => name.trim().isEmpty)) {
      throw const FormatException();
    }
    plan = (
      own: data['inHouse'] as bool,
      primary: names.isEmpty ? '' : names.first.trim(),
      backup: names.length == 2 ? names.last.trim() : '',
    );
  }
  final options = (
    pickup: values['pickup'] as bool,
    delivery: values['delivery'] as bool,
    plan: plan,
  );
  // A restaurant may need to restore a service after QR ordering was
  // switched off. Read the saved values even when they can no longer be set.
  if ((!restaurant && !options.pickup && !options.delivery) ||
      (plan != null &&
          _problem(
                options,
                restaurant: restaurant,
                tableOrdering: restaurant,
              ) !=
              null)) {
    throw const FormatException();
  }
  return options;
}

class DeliverySettings extends ConsumerWidget {
  const DeliverySettings({super.key, required this.businessId});
  final String businessId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rights = ref.watch(staffAccessProvider);
    final access = rights.asData?.value;
    if (rights.isLoading ||
        rights.hasError ||
        access == null ||
        access.business.id != businessId ||
        !canSetDelivery(access)) {
      return SettingsPage(
        title: 'Delivery',
        lower: (_, tone, look) => rights.isLoading
            ? const Center(child: AzTurning(size: 26))
            : rights.hasError
            ? SettingsProblem(
                tone: tone,
                text: 'Check access to this shop.',
                onRetry: () => ref.invalidate(staffAccessProvider),
              )
            : SettingsNote(
                'Open a shop or restaurant you can manage in Work.',
                look: look,
              ),
      );
    }
    return _Editor(
      key: ValueKey(businessId),
      business: access.business.businessName,
      restaurant: access.business.category == 'FOOD_BEVERAGE',
      tableOrdering:
          access.business.category == 'FOOD_BEVERAGE' &&
          access.business.selfServiceDineIn,
      id: businessId,
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({
    super.key,
    required this.id,
    required this.business,
    required this.restaurant,
    required this.tableOrdering,
  });
  final String id;
  final String business;
  final bool restaurant;
  final bool tableOrdering;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final primary = TextEditingController();
  final backup = TextEditingController();
  _Options? current;
  bool pickup = false, delivery = false, own = false, busy = false;
  String? notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    primary.dispose();
    backup.dispose();
    super.dispose();
  }

  BusinessApi get api => BusinessApi(ref.read(apiClientProvider), widget.id);

  Future<void> _load() async {
    if (busy) return;
    setState(() {
      busy = true;
      current = null;
      notice = null;
    });
    try {
      final values = _read(
        await api.read(_path),
        restaurant: widget.restaurant,
      );
      if (!mounted) return;
      current = values;
      pickup = values.pickup;
      delivery = values.delivery;
      own = values.plan?.own ?? false;
      primary.text = values.plan?.primary ?? '';
      backup.text = values.plan?.backup ?? '';
    } catch (_) {
      notice = 'Could not read the delivery settings for this business.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  _Options get draft => (
    pickup: pickup,
    delivery: delivery,
    plan: !delivery
        ? current?.plan
        : !own && primary.text.trim().isEmpty && backup.text.trim().isEmpty
        ? null
        : (own: own, primary: primary.text.trim(), backup: backup.text.trim()),
  );

  Future<void> _save() async {
    if (busy || current == null) return;
    final wanted = draft;
    final error = _problem(
      wanted,
      restaurant: widget.restaurant,
      tableOrdering: widget.tableOrdering,
    );
    if (error != null) {
      setState(() => notice = error);
      return;
    }
    final plan = wanted.plan;
    final body = <String, dynamic>{
      if (wanted.pickup != current!.pickup) 'pickup': wanted.pickup,
      if (wanted.delivery != current!.delivery) 'delivery': wanted.delivery,
      if (delivery && plan != null && plan != current!.plan)
        'deliveryPlan': {
          'inHouse': plan.own,
          'couriers': [
            if (plan.primary.isNotEmpty) plan.primary,
            if (plan.backup.isNotEmpty) plan.backup,
          ],
        },
    };
    if (body.isEmpty) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      final saved = _read(
        await api.patch(_path, body),
        restaurant: widget.restaurant,
      );
      if (!mounted) return;
      ref.invalidate(storeFulfilmentOptionsProvider(widget.id));
      ref.invalidate(arrivalOptionsProvider(widget.id));
      if (saved != wanted) {
        notice = 'These settings changed. Reload to check the latest options.';
      } else {
        current = saved;
        notice = 'Delivery settings saved.';
        if (!delivery) {
          own = saved.plan?.own ?? false;
          primary.text = saved.plan?.primary ?? '';
          backup.text = saved.plan?.backup ?? '';
        }
      }
    } catch (_) {
      notice = 'Save not confirmed. Reload to check before trying again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _changed() => setState(() => notice = null);

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Delivery',
    upper: (_, tone, look) => Row(
      children: [
        Icon(
          HugeIconsStroke.packageReceive,
          size: 36,
          color: tone.upper.textPrimary,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            widget.business,
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 20,
            ),
          ),
        ),
      ],
    ),
    lower: (_, tone, look) {
      if (current == null) {
        return busy
            ? const Center(child: AzTurning(size: 26))
            : SettingsProblem(tone: tone, text: notice!, onRetry: _load);
      }
      Widget option(
        IconData icon,
        String label,
        String hint,
        bool value,
        ValueChanged<bool> update,
      ) => SettingsSwitchRow(
        key: ValueKey('delivery-setting-$label'),
        look: look,
        tone: tone,
        icon: icon,
        title: label,
        subtitle: hint,
        value: value,
        onChanged: busy
            ? null
            : (next) {
                update(next);
                _changed();
              },
      );
      Widget courier(int n, String label, TextEditingController controller) =>
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                AzSquircle(
                  side: 34,
                  color: look.iconTint,
                  child: Center(
                    child: Text('$n', style: TextStyle(color: look.ink)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: controller,
                    enabled: !busy,
                    maxLength: 60,
                    textInputAction: n == 1
                        ? TextInputAction.next
                        : TextInputAction.done,
                    onChanged: (_) => _changed(),
                    style: TextStyle(color: look.ink),
                    decoration: InputDecoration(
                      labelText: label,
                      counterText: '',
                      labelStyle: TextStyle(color: look.quietInk),
                    ),
                  ),
                ),
              ],
            ),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroupTitle('At checkout', look: look),
          SettingsCard(
            tone: tone,
            children: [
              option(
                HugeIconsStroke.store01,
                'Pickup',
                widget.restaurant
                    ? 'Collect at the restaurant'
                    : 'Collect at the shop',
                pickup,
                (v) => pickup = v,
              ),
              option(
                HugeIconsStroke.deliveryTruck01,
                'Delivery',
                'Bring the order to the customer',
                delivery,
                (v) => delivery = v,
              ),
            ],
          ),
          if (widget.restaurant)
            SettingsNote(
              widget.tableOrdering
                  ? 'Turn off both services to take orders only at a table. Customers can scan the table code.'
                  : 'Keep pickup or delivery on unless table QR ordering is enabled.',
              look: look,
            ),
          if (delivery) ...[
            SettingsGroupTitle('Who delivers?', look: look),
            SettingsCard(
              tone: tone,
              children: [
                option(
                  HugeIconsStroke.package,
                  'Store riders',
                  'Use your own team',
                  own,
                  (v) => own = v,
                ),
                courier(1, 'Primary service', primary),
                courier(2, 'Backup service', backup),
              ],
            ),
            SettingsNote(
              'Enter service names only. Staff arrange each delivery manually and confirm the fee before switching couriers.',
              look: look,
            ),
          ] else
            SettingsNote(
              'Your saved rider and courier choices stay on file while delivery is off.',
              look: look,
            ),
          if (notice != null)
            Semantics(
              liveRegion: true,
              child: SettingsNote(notice!, look: look),
            ),
          const SizedBox(height: 18),
          if (draft != current || busy)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: SettingsButton(
                look: look,
                solid: true,
                label: 'Save changes',
                busy: busy,
                onTap: _save,
              ),
            ),
          if (!busy)
            TextButton(
              onPressed: _load,
              child: Text(
                draft != current
                    ? 'Discard edits and reload'
                    : 'Reload settings',
                style: TextStyle(color: look.groundInk),
              ),
            ),
        ],
      );
    },
  );
}
