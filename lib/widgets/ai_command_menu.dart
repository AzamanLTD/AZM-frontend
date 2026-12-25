import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/thinking_orb.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class AiCommandMenu extends ConsumerStatefulWidget {
  const AiCommandMenu({super.key, this.scrollController});

  /// The sheet's own scroll controller, supplied by [show].
  final ScrollController? scrollController;

  // NEW-B: Panel weight — a capability list that grows as the admin API gains
  // endpoints, so it is scrollable and wants detents rather than a whisper
  // sized to whatever happens to be loaded right now.
  //
  // The list scrolls through the controller the sheet hands it. Without that
  // the list would scroll inside the detent and dragging it would never move
  // the panel, so the two would feel like separate surfaces.
  static void show(BuildContext context) {
    AzamanSheet.showPanel<void>(
      context,
      builder: (_, scrollController) =>
          AiCommandMenu(scrollController: scrollController),
    );
  }

  @override
  ConsumerState<AiCommandMenu> createState() => _AiCommandMenuState();
}

class _AiCommandMenuState extends ConsumerState<AiCommandMenu>
    with SingleTickerProviderStateMixin {
  List<dynamic> _capabilities = [];
  bool _isLoading = true;
  String? _error;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _fetchCapabilities();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pulseController.loopInMotion(context, reverse: true, rest: 1);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _fetchCapabilities() async {
    try {
      final response = await apiClient.get('/admin/ai/capabilities');
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (mounted) {
          setState(() {
            _capabilities = data['capabilities'] ?? [];
            _isLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _error = 'Failed to load capabilities';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Network error';
          _isLoading = false;
        });
      }
    }
  }

  IconData _iconFor(String name) {
    final n = name.toLowerCase();
    if (n.contains('cfo') || n.contains('financial'))
      return HugeIconsStroke.bank;
    if (n.contains('dispute')) return HugeIconsStroke.legalHammer;
    if (n.contains('queue')) return HugeIconsStroke.playListAdd;
    if (n.contains('match')) return HugeIconsStroke.agreement01;
    return HugeIconsStroke.sparkles;
  }

  Color _colorFor(String name, AzamanColors c) {
    final n = name.toLowerCase();
    if (n.contains('cfo') || n.contains('financial')) return c.success;
    if (n.contains('dispute')) return c.danger;
    if (n.contains('queue')) return c.warning;
    if (n.contains('match')) return c.accent;
    return c.accent;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.7,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          _buildHandle(colors),
          _buildHeader(colors),
          Expanded(
            child: _isLoading
                ? _buildLoading(colors)
                : _error != null
                ? _buildError(colors)
                : _buildCapabilitiesList(colors),
          ),
          SizedBox(height: bottomInset),
        ],
      ),
    );
  }

  Widget _buildHandle(AzamanColors colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: colors.textTertiary.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _buildHeader(AzamanColors colors) {
    return FadeTransition(
      opacity: _pulseController,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: colors.accent.withValues(alpha: 0.15)),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colors.accent.withValues(alpha: 0.2),
                    colors.accent.withValues(alpha: 0.05),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                HugeIconsStroke.sparkles,
                color: colors.accent,
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI COMMAND CENTER',
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Neural capabilities active',
                  style: TextStyle(color: colors.textTertiary, fontSize: 11),
                ),
              ],
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Refresh',
              icon: Icon(
                HugeIconsStroke.refresh,
                color: colors.textTertiary,
                size: 18,
              ),
              onPressed: () {
                setState(() {
                  _isLoading = true;
                  _error = null;
                });
                _fetchCapabilities();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoading(AzamanColors colors) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // F-052: ThinkingOrb was orphaned (zero importers). The AI command
          // sheet's loading state is its natural home — the orb is the app's
          // designed "AI is thinking" indicator, and a Material spinner is
          // not part of the vocabulary.
          ThinkingOrb(size: 26, color: colors.accent),
          const SizedBox(height: 16),
          Text(
            'Syncing neural network...',
            style: TextStyle(color: colors.textTertiary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildError(AzamanColors colors) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            HugeIconsStroke.cloud,
            color: colors.danger.withValues(alpha: 0.5),
            size: 48,
          ),
          const SizedBox(height: 12),
          Text(
            _error!,
            style: TextStyle(color: colors.textTertiary, fontSize: 13),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: Colors.black,
              elevation: 0,
            ),
            icon: const Icon(HugeIconsStroke.refresh, size: 16),
            label: const Text('Retry'),
            onPressed: () {
              setState(() {
                _isLoading = true;
                _error = null;
              });
              _fetchCapabilities();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCapabilitiesList(AzamanColors colors) {
    if (_capabilities.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              HugeIconsStroke.brain02,
              color: colors.textTertiary.withValues(alpha: 0.3),
              size: 48,
            ),
            const SizedBox(height: 12),
            Text(
              'No AI capabilities reported',
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _capabilities.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final cap = _capabilities[index];
        final name = cap['name'] ?? 'Capability ${index + 1}';
        final desc = cap['description'] ?? '';
        final status = cap['status'] ?? 'idle';
        final isActive = status == 'active';
        final icon = _iconFor(name);
        final color = _colorFor(name, colors);

        return Container(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isActive ? color.withValues(alpha: 0.4) : colors.divider,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            // Control-plane navigation removed (marketplace milestone,
            // 2026-09-30): the CFO/financial capability tile used to push the
            // admin AiOperationsScreen. Admin surfaces live in AZM-adminPortal;
            // the customer app has no path to them.
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: null,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: color, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? colors.success
                                      : colors.textTertiary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (desc.isNotEmpty)
                            Text(
                              desc,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
