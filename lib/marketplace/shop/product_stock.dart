// =============================================================================
// What a shop tells its customers about stock.
//
// The server decides it (services/productStockDisplay.publicStockFields on
// every public product read): stockState, stockLeft (only when low),
// restockExpected / restockEta (only when sold out, from a real purchase
// order). The app only reads it. A product the owner does not count says
// nothing about stock: it is never shown as "in stock" or "0 left".
// =============================================================================

import 'package:flutter/material.dart';

enum StockState { untracked, inStock, low, soldOut }

@immutable
class ProductStock {
  final StockState state;

  /// Units left, only when [state] is [StockState.low].
  final int? left;

  /// Sold out with stock on the way (a purchase order the shop placed).
  /// Null when unknown.
  final bool? restockExpected;

  /// The day it is expected back ("2026-12-20"), when the shop gave one.
  final DateTime? restockEta;

  const ProductStock({
    this.state = StockState.untracked,
    this.left,
    this.restockExpected,
    this.restockEta,
  });

  static const untracked = ProductStock();

  bool get soldOut => state == StockState.soldOut;

  /// From a public product read. [soldOutFlag] is the server's `soldOut`
  /// (also set when the kitchen or shop marked it unavailable), which wins
  /// over an older server that sent no stockState.
  factory ProductStock.fromJson(Map<String, dynamic> json) {
    final soldOutFlag = json['soldOut'] == true;
    final state = switch ('${json['stockState'] ?? ''}'.toUpperCase()) {
      'IN_STOCK' => StockState.inStock,
      'LOW' => StockState.low,
      'SOLD_OUT' => StockState.soldOut,
      _ => soldOutFlag ? StockState.soldOut : StockState.untracked,
    };
    final rawLeft = json['stockLeft'];
    final left = rawLeft is num
        ? rawLeft.toInt()
        : int.tryParse('${rawLeft ?? ''}');
    final eta = DateTime.tryParse('${json['restockEta'] ?? ''}');
    final restock = json['restockExpected'];
    return ProductStock(
      state: soldOutFlag ? StockState.soldOut : state,
      left: state == StockState.low && left != null && left > 0 ? left : null,
      restockExpected: restock is bool ? restock : null,
      restockEta: eta,
    );
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// The short line a shelf shows, or null when there is nothing to say:
  /// "Only 2 left", "Sold out", "Back soon", "Back 20 Dec".
  String? get shelfNote {
    switch (state) {
      case StockState.low:
        return left == null ? 'Few left' : 'Only $left left';
      case StockState.soldOut:
        final eta = restockEta;
        if (eta != null) return 'Back ${eta.day} ${_months[eta.month - 1]}';
        if (restockExpected == true) return 'Back soon';
        return 'Sold out';
      case StockState.inStock:
      case StockState.untracked:
        return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ProductStock &&
      other.state == state &&
      other.left == left &&
      other.restockExpected == restockExpected &&
      other.restockEta == restockEta;

  @override
  int get hashCode => Object.hash(state, left, restockExpected, restockEta);
}

/// The stock line under a product, readable on any card colour in light and
/// dark. "Only 2 left" is a warning chip: white on deep amber (about 7.7:1),
/// never amber text on a coloured card. "Sold out" and "Back 20 Dec" are
/// plain text in [quietColor] (the card's own secondary ink).
class StockNote extends StatelessWidget {
  const StockNote({
    super.key,
    required this.stock,
    required this.quietColor,
    this.fontSize = 11.5,
  });

  final ProductStock stock;
  final Color quietColor;
  final double fontSize;

  static const warningFill = Color(0xFF8A3B00);
  static const warningInk = Colors.white;

  @override
  Widget build(BuildContext context) {
    final note = stock.shelfNote;
    if (note == null) return const SizedBox.shrink();
    if (stock.state != StockState.low) {
      return Text(
        note,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: quietColor,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: const ShapeDecoration(
        color: warningFill,
        shape: StadiumBorder(),
      ),
      child: Text(
        note,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: warningInk,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
