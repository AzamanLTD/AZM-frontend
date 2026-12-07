// =============================================================================
// EAT SECTION ICONS — a glyph for each part of a restaurant's menu.
//
// Restaurants name their sections freely ("Breakfast", "From the grill",
// "Waakye corner"), so the glyph comes from the words in the name. A name
// nothing matches gets the plain spoon-and-fork.
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// The id of the "Most ordered" row the Eat page puts first.
const String eatMostOrderedId = '__most_ordered';

const List<(List<String>, IconData)> _rules = [
  (
    ['most ordered', 'popular', 'best seller', 'bestseller'],
    HugeIconsStroke.fire02,
  ),
  (['breakfast', 'morning', 'brunch'], HugeIconsStroke.sun03),
  (['coffee', 'tea', 'hot drink'], HugeIconsStroke.coffee02),
  (
    ['grill', 'bbq', 'barbecue', 'suya', 'kebab', 'chichinga', 'kofi brokeman'],
    HugeIconsStroke.bbqGrill,
  ),
  (['rice', 'jollof', 'waakye', 'fried rice'], HugeIconsStroke.riceBowl01),
  (
    ['soup', 'stew', 'fufu', 'banku', 'kenkey', 'omo tuo', 'swallow'],
    HugeIconsStroke.servingFood,
  ),
  (['fish', 'seafood', 'tilapia', 'prawn', 'shrimp'], HugeIconsStroke.fishFood),
  (['chicken', 'wings'], HugeIconsStroke.chickenThighs),
  (['meat', 'beef', 'goat', 'steak', 'lamb'], HugeIconsStroke.steak),
  (['burger'], HugeIconsStroke.hamburger01),
  (['pizza'], HugeIconsStroke.pizza01),
  (['noodle', 'pasta', 'spaghetti', 'indomie'], HugeIconsStroke.noodles),
  (['salad', 'vegetarian', 'vegan', 'veg'], HugeIconsStroke.vegetarianFood),
  (
    ['side', 'snack', 'kelewele', 'fries', 'chips', 'small chops'],
    HugeIconsStroke.frenchFries01,
  ),
  (['bread', 'bakery', 'pastry', 'pastries'], HugeIconsStroke.croissant),
  (['dessert', 'sweet', 'cake', 'ice cream'], HugeIconsStroke.iceCream01),
  (
    [
      'drink',
      'juice',
      'beverage',
      'sobolo',
      'water',
      'soda',
      'smoothie',
      'cocktail',
    ],
    HugeIconsStroke.drink,
  ),
  (['lunch', 'dinner', 'supper', 'main', 'special'], HugeIconsStroke.dish01),
];

/// The glyph for a menu section called [title].
IconData eatSectionIcon(String title, {String? id}) {
  if (id == eatMostOrderedId) return HugeIconsStroke.fire02;
  final name = title.toLowerCase();
  for (final (words, icon) in _rules) {
    for (final word in words) {
      // Whole words (and their plurals) only: "steak" is not "tea".
      if (RegExp(r'\b' + RegExp.escape(word) + r's?\b').hasMatch(name)) {
        return icon;
      }
    }
  }
  return HugeIconsStroke.spoonAndFork;
}
