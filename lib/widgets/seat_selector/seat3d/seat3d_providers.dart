import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'seat3d_catalogue.dart';

/// The bodies the app ships for the Ride 3D seat view, read once from
/// `assets/visual/seat3d/index.json`. Tests override it.
final seat3dCatalogueProvider = FutureProvider<Seat3dCatalogue>(
  (ref) => Seat3dCatalogue.load(),
);
