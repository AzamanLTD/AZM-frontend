import 'package:azaman/widgets/az_message.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

class CategoryMerchantCard extends StatelessWidget {
  const CategoryMerchantCard({
    super.key,
    required this.vertical,
    required this.title,
    required this.description,
    required this.eyebrow,
    required this.onTap,
    this.alternate = false,
    this.testing = false,
    this.routeNames,
    this.phone,
    this.coverUrl,
    this.logoUrl,
    this.badge,
    this.action,
    this.cover,
  });
  final PortholeVertical vertical;
  final String title, description, eyebrow;
  final String? coverUrl, logoUrl, routeNames, phone;
  final Widget? badge, action, cover;
  final VoidCallback onTap;
  final bool alternate;

  /// One of Azaman's own testing businesses: the card carries the tag.
  final bool testing;
  @override
  Widget build(BuildContext context) {
    const charcoal = Color(0xff23262d);
    final base = alternate ? const Color(0xffc0befa) : charcoal;
    final ink = alternate ? charcoal : Colors.white;
    final fallback = vertical == PortholeVertical.ride
        ? Image.asset(
            'assets/visual/vehicles/ride_entrance.webp',
            fit: BoxFit.cover,
          )
        : const SizedBox.shrink();
    final number = phone?.trim().replaceAll(RegExp(r'[\s().-]'), '') ?? '';
    final callable = RegExp(r'^\+?[0-9]{7,15}$').hasMatch(number);
    final initial = Center(
      child: Text(
        title.trim().characters.take(1).toString().toUpperCase(),
        style: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w800),
      ),
    );
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34),
          child: ColoredBox(
            color: base,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ExcludeSemantics(
                    child:
                        cover ??
                        ((coverUrl ?? '').isEmpty
                            ? fallback
                            : AzamanNetworkImage(
                                imageUrl: coverUrl!,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => fallback,
                              )),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomLeft,
                        end: Alignment.topRight,
                        colors: [
                          base,
                          base.withValues(alpha: .96),
                          base.withValues(alpha: .15),
                        ],
                        stops: const [0, .45, 1],
                      ),
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 78,
                          height: 72,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Color.lerp(base, Colors.white, .22),
                            borderRadius: const BorderRadius.only(
                              bottomRight: Radius.circular(34),
                            ),
                          ),
                          child:
                              badge ??
                              ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: SizedBox.square(
                                  dimension: 48,
                                  child: (logoUrl ?? '').isEmpty
                                      ? initial
                                      : AzamanNetworkImage(
                                          imageUrl: logoUrl!,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, __, ___) => initial,
                                        ),
                                ),
                              ),
                        ),
                        if (vertical == PortholeVertical.ride &&
                            eyebrow.isNotEmpty)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 17, 0, 8),
                              child: Tooltip(
                                message: routeNames ?? eyebrow,
                                excludeFromSemantics: true,
                                child: Text(
                                  eyebrow,
                                  semanticsLabel: routeNames,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        if (action != null)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: action!,
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 22, 16, 18),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (vertical != PortholeVertical.ride &&
                                    eyebrow.trim().isNotEmpty)
                                  Text(
                                    eyebrow.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: alternate
                                          ? charcoal
                                          : const Color(0xffffcd9c),
                                      letterSpacing: .6,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                if (testing)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: 4,
                                      bottom: 5,
                                    ),
                                    child: TestingTag(ink: ink),
                                  ),
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 23,
                                    height: 1.18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (callable)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: ink,
                                      padding: EdgeInsets.zero,
                                      minimumSize: const Size(48, 48),
                                    ),
                                    onPressed: () async {
                                      var opened = false;
                                      try {
                                        opened = await launchUrl(
                                          Uri(scheme: 'tel', path: number),
                                        );
                                      } catch (_) {
                                        opened = false;
                                      }
                                      if (!opened && context.mounted) {
                                        ScaffoldMessenger.maybeOf(
                                          context,
                                        )?.showSnackBar(
                                          azMessage(
                                            'Could not open the dialler. Call $phone',
                                            kind: AzMessageKind.problem,
                                          ),
                                        );
                                      }
                                    },
                                    icon: const Icon(
                                      HugeIconsStroke.call,
                                      size: 17,
                                    ),
                                    label: Text(
                                      phone!,
                                      semanticsLabel: 'Call $title at $phone',
                                    ),
                                  ),
                                if (description.trim().isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text(
                                    description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink,
                                      fontSize: 14,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: alternate
                                    ? charcoal
                                    : const Color(0xffffbe85),
                                width: 2,
                              ),
                            ),
                            child: const CircleAvatar(
                              radius: 24,
                              backgroundColor: Colors.white,
                              child: Icon(
                                HugeIconsStroke.arrowRight01,
                                color: charcoal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
