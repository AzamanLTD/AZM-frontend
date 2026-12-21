import 'package:flutter/material.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

/// The same vehicle follows a departure into the seat picker.
class RideVehicle extends StatelessWidget {
  const RideVehicle({
    super.key,
    this.type,
    this.make,
    this.model,
    this.photo,
    this.accent,
    this.name,
    this.shortName,
    required this.ink,
    this.staticThumbnail = false,
  });
  final String? type, make, model, photo, name, shortName;
  final Color? accent;
  final Color ink;
  final bool staticThumbnail;

  @override
  Widget build(BuildContext context) {
    final label = shortName?.isNotEmpty == true ? shortName : name;
    final url = Uri.tryParse(photo ?? '');
    final hasPhoto = url?.scheme == 'https' && url!.host.isNotEmpty;
    final large = hasPhoto || accent != null || shortName?.isNotEmpty == true;
    final width = staticThumbnail ? 46.0 : (large ? 72.0 : 56.0);
    final height = staticThumbnail ? 34.0 : (large ? 46.0 : 36.0);
    final sprite = AzVehicleImage.generic(
      type: type,
      make: make,
      model: model,
      livery: accent,
      placeholderColor: ink,
      width: width,
      height: height,
    );
    if (staticThumbnail && !hasPhoto && sprite.vehicle == null) {
      return AzVehicleImage.real(
        make: make,
        model: model,
        width: width,
        height: height,
      );
    }
    // The seat stage owns motion. Its header needs no extra tilt or clock subscription.
    final vehicle = sprite.vehicle;
    final art = staticThumbnail && vehicle != null
        ? vehicleLivery(
            accent,
            Image.asset(
              vehicle.albedoAsset,
              width: width,
              height: height,
              fit: BoxFit.contain,
              semanticLabel: type,
            ),
          )
        : sprite;
    final fallback = Semantics(
      label: label,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipRect(child: Transform.scale(scale: 1.55, child: art)),
          if (sprite.vehicle != null && label != null && label.isNotEmpty)
            Positioned(
              left: width * .44,
              top: height * .49,
              width: width * .28,
              height: height * .115,
              child: Transform.rotate(
                angle: -.59,
                child: ExcludeSemantics(
                  child: FittedBox(
                    child: ColoredBox(
                      color: Colors.white,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (!hasPhoto) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: AzamanNetworkImage(
        imageUrl: photo!,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorWidget: (_, __, ___) => fallback,
      ),
    );
  }
}
