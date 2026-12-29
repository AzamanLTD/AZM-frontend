import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_loading.dart';

import 'driver_fuel_page.dart';
import 'fuel_request_api.dart';

/// A notice names only the category. The signed-in driver's current
/// request supplies every station detail, including the reference.
class FuelNoticeLanding extends ConsumerWidget {
  const FuelNoticeLanding({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(fuelRequestApiProvider);
    return ValueListenableBuilder<bool>(
      valueListenable: AppConfig.demoModeListenable,
      builder: (context, preview, _) {
        if (preview || api.userId == null) return const _Directory();
        // Never retain a snapshot from the previous account during a read.
        return _Current(key: ObjectKey(api), api: api);
      },
    );
  }
}

class _Directory extends ConsumerWidget {
  const _Directory();

  @override
  Widget build(BuildContext context, WidgetRef ref) => FuelEntranceScreen(
    isDark: Theme.of(context).brightness == Brightness.dark,
    tier: azTierOf(context, ref),
  );
}

class _Current extends StatefulWidget {
  const _Current({required super.key, required this.api});
  final FuelRequestApi api;

  @override
  State<_Current> createState() => _CurrentState();
}

class _CurrentState extends State<_Current> {
  late Future<FuelRequest?> _read = widget.api.current();
  bool _closed = false;

  @override
  Widget build(BuildContext context) {
    if (_closed) return const _Directory();
    return FutureBuilder<FuelRequest?>(
      future: _read,
      builder: (context, result) {
        if (result.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(
              child: AzTurning(size: 30, label: 'Checking fuel request'),
            ),
          );
        }
        if (result.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Fuel request')),
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Could not check your fuel request.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(120, 48),
                        ),
                        onPressed: () {
                          final next = widget.api.current();
                          setState(() {
                            _read = next;
                          });
                        },
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        final request = result.data;
        if (request == null || !request.isActive) return const _Directory();
        return DriverFuelPage.status(
          request: request,
          onClosed: () {
            if (mounted) setState(() => _closed = true);
          },
        );
      },
    );
  }
}
