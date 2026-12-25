// lib/business_chats/customer_chats_data.dart
// =============================================================================
// THE CHATS OF A BUSINESS WITH ITS CUSTOMERS, shared by everybody there who may
// answer (the right customers.messages).
//
//   GET  /direct-messages/business-inbox?businessId=
//   GET  /direct-messages/thread?businessId=&userId=&limit=&before=
//   POST /direct-messages/send { businessId, userId, text, localId }
//
// A message counts as sent when the server says so. One that got no answer is
// tried again with the same localId, so a customer never reads it twice.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

@immutable
class CustomerChat {
  const CustomerChat({
    required this.customerId,
    required this.name,
    required this.waiting,
    this.picture,
    this.last,
    this.at,
  });

  final String customerId;
  final String name;
  final String? picture;

  /// The beginning of the newest message, whoever wrote it.
  final String? last;
  final DateTime? at;

  /// What the customer wrote since anybody here answered.
  final int waiting;

  static CustomerChat? read(Json j) {
    final user = readMap(j['user']);
    final id = readText(user['id']);
    return id == null
        ? null
        : CustomerChat(
            customerId: id,
            name: readText(user['name']) ?? 'A customer',
            picture: readText(user['avatarUrl']),
            last: readText(j['lastMessagePreview']),
            at: readTime(j['lastMessageTime']),
            waiting: readInt(j['unreadCount']) ?? 0,
          );
  }
}

@immutable
class ChatLine {
  const ChatLine({
    required this.id,
    required this.text,
    required this.at,
    required this.ours,
    this.by,
  });

  final String id;
  final String text;
  final DateTime at;

  /// The business wrote it, whoever answered.
  final bool ours;

  /// The colleague who did; null for the person who reads this and for the
  /// customer.
  final String? by;

  static ChatLine? read(Json j) {
    final id = readText(j['id']), at = readTime(j['createdAt']);
    final text = readText(j['text']);
    if (id == null || at == null || text == null) return null;
    return ChatLine(
      id: id,
      text: text,
      at: at,
      ours: j['senderType'] == 'business',
      by: readText(j['by']),
    );
  }
}

typedef ChatPart = ({List<ChatLine> lines, bool more});

class CustomerChatsApi extends BusinessApi {
  CustomerChatsApi(super.client, String super.businessId);

  static const _path = '/direct-messages';
  static const part = 40;

  String get _business => Uri.encodeQueryComponent(businessId!);

  static List<Json> _rows(Object? v) => v is List
      ? readList(v, (j) => j)
      : throw const FormatException('The messages could not be read.');

  Future<List<CustomerChat>> inbox() async {
    final body = await read('$_path/business-inbox?businessId=$_business');
    return [
      for (final j in _rows(body['conversations'])) ?CustomerChat.read(j),
    ];
  }

  /// The newest ones, or those before [before]. Oldest first.
  Future<ChatPart> lines(String customer, {DateTime? before}) async {
    final body = await read(
      '$_path/thread?businessId=$_business'
      '&userId=${Uri.encodeQueryComponent(customer)}&limit=$part'
      '${before == null ? '' : '&before=${Uri.encodeQueryComponent(before.toUtc().toIso8601String())}'}',
    );
    return (
      lines: [for (final j in _rows(body['messages'])) ?ChatLine.read(j)],
      more: body['more'] == true,
    );
  }

  Future<ChatLine> send(String customer, String text, String localId) async {
    final body = await post('$_path/send', {
      'businessId': businessId,
      'userId': customer,
      'text': text,
      'localId': localId,
    });
    return ChatLine.read(readMap(body['message'])) ??
        (throw const FormatException('The server did not confirm this.'));
  }
}

final customerChatsApiProvider = Provider.autoDispose
    .family<CustomerChatsApi, String>(
      (ref, business) =>
          CustomerChatsApi(ref.watch(apiClientProvider), business),
    );

/// Something was written in a chat of a business this person works for or owns.
/// Only a hint to look again; it carries no message.
final customerChatSignalsProvider = Provider<Stream<void>>(
  (ref) => ref.watch(socketServiceProvider).customerChatChanges,
);

final customerChatsProvider = FutureProvider.autoDispose
    .family<List<CustomerChat>, String>((ref, business) {
      final signals = ref
          .watch(customerChatSignalsProvider)
          .listen((_) => ref.invalidateSelf());
      ref.onDispose(signals.cancel);
      return ref.watch(customerChatsApiProvider(business)).inbox();
    });
