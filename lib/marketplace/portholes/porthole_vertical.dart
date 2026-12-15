// =============================================================================
// THE FIVE PORTHOLES  (plan E.3, U.3)
//
// The marketplace has exactly five verticals: Eat, Shop, Stay, Ride, Fuel.
// Each has a colour, a label and the wire the existing marketplace home screen
// already understands. Real Estate is not here and never will be.
//
// Fuel has no business category on the server yet, so it has no wire: its
// porthole opens the Fuel entrance page (an honest "not open yet" state).
// =============================================================================

import 'package:flutter/painting.dart';

enum PortholeVertical {
  eat(
    label: 'Eat',
    color: Color(0xFFE4572E),
    wire: 'FOOD_BEVERAGE',
    description: 'Restaurants and food',
  ),
  shop(
    label: 'Shop',
    color: Color(0xFF7B5CD6),
    wire: 'RETAIL',
    description: 'Stores and products',
  ),
  stay(
    label: 'Stay',
    color: Color(0xFF0E9AA7),
    wire: 'HOSPITALITY',
    description: 'Hotels and rooms',
  ),
  ride(
    label: 'Ride',
    color: Color(0xFF2F9E5B),
    wire: 'LOGISTICS',
    description: 'Buses and trips',
  ),
  fuel(
    label: 'Fuel',
    color: Color(0xFFE0A100),
    wire: null,
    description: 'Fuel stations',
  );

  const PortholeVertical({
    required this.label,
    required this.color,
    required this.wire,
    required this.description,
  });

  final String label;
  final Color color;

  /// The business-category wire the marketplace home opens on, or null when
  /// the server has no category for this vertical yet.
  final String? wire;

  final String description;

  /// The default order, as in the plan.
  static const List<PortholeVertical> defaultOrder = PortholeVertical.values;
}
