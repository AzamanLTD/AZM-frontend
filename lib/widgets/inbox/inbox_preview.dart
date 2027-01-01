import 'package:flutter/widgets.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Presentation only. An older inbox may have a placeholder but no type.
/// Never infer payment state or permissions from the words in a message.
enum InboxPreview {
  sticker('Sticker', HugeIconsStroke.smile),
  photo('Photo', HugeIconsStroke.image01),
  video('Video', HugeIconsStroke.video01),
  voice('Voice message', HugeIconsStroke.mic01),
  file('File', HugeIconsStroke.file01),
  link('Link', HugeIconsStroke.link01),
  store('Store', HugeIconsStroke.store01),
  order('Order', HugeIconsStroke.shoppingBag01),
  ticket('Ticket', HugeIconsStroke.invoice03),
  transfer('Transfer', HugeIconsStroke.invoice03),
  request('Request', HugeIconsStroke.invoice03),
  update('Susu update', HugeIconsStroke.coins01);

  const InboxPreview(this.label, this.icon);
  final String label;
  final IconData icon;

  static const disappearingType = 'DISAPPEARING';
  static const disappearingLabel = 'Disappearing message';

  /// The inbox can outlive a message and its sweep. Never retain the words,
  /// caption or media reference of a timed message, even before its deadline.
  /// Only a record type from the server, never a typed placeholder, is exempt.
  static bool isDisappearing(Map row) {
    final type = (row['messageType'] ?? row['type'])?.toString().toUpperCase();
    if (type == disappearingType) return true;
    final timer = row['disappearAfterSeconds'];
    if (row['expiresAt'] == null && (timer == null || timer == 0)) {
      return false;
    }
    return switch (of(type, '')) {
      InboxPreview.transfer ||
      InboxPreview.request ||
      InboxPreview.ticket ||
      InboxPreview.update ||
      InboxPreview.order => false,
      _ => true,
    };
  }

  /// Discard even the legacy flat preview when a REST response includes the
  /// original message. Do not copy arbitrary attachment fields into the cache.
  static Map<String, dynamic> friendRow(Map<String, dynamic> row) {
    final latest = row['latestMessage'];
    if (latest is! Map || !isDisappearing(latest)) return row;
    return {
      ...row,
      'lastMessage': disappearingLabel,
      'latestMessage': <String, dynamic>{
        'messageType': disappearingType,
        'content': disappearingLabel,
        'createdAt': latest['createdAt'],
        'isFromMe': latest['isFromMe'] == true || latest['isMe'] == true,
      },
    };
  }

  static String? _placeholder(String raw) {
    final text = raw.trim();
    if (text.length < 3 || !text.startsWith('[') || !text.endsWith(']')) {
      return null;
    }
    return text
        .substring(1, text.length - 1)
        .replaceAll(' ', '_')
        .toUpperCase();
  }

  static InboxPreview? of(String? type, String raw) =>
      switch (type?.toUpperCase() ?? _placeholder(raw)) {
        'STICKER' => sticker,
        'IMAGE' || 'IMAGE_PROOF' || 'PHOTO' => photo,
        'VIDEO' => video,
        'VOICE' || 'AUDIO' || 'VOICE_MESSAGE' => voice,
        'FILE' || 'DOCUMENT' => file,
        'LINK' => link,
        'STORE' || 'BUSINESS' => store,
        'ORDER' => order,
        'ESCROW_TICKET' ||
        'FINANCE_MOMENT' ||
        'TICKET_LINK' ||
        'TICKET' => ticket,
        'TRANSFER_SENT' ||
        'TRANSFER_COMPLETED' ||
        'TRANSFER_DECLINED' ||
        'PAYMENT_TRANSFER' => transfer,
        'TRANSFER_REQUEST' || 'MONEY_REQUEST' || 'BILL_PAY_REQUEST' => request,
        'SUSU_EVENT' => update,
        _ => null,
      };

  String text(String raw) {
    final trimmed = raw.trim();
    if (this == sticker ||
        trimmed.isEmpty ||
        of(null, trimmed) != null ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('http://')) {
      return label;
    }
    return raw;
  }
}
