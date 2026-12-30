import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const envelope = {'header': 'envelope'};
  ChatMessage message(Object? marker, String type) => ChatMessage.fromJson({
    'senderId': 2,
    'id': 'server',
    'localId': 'peer-claimed',
    'messageType': type,
    'content': 'untrusted',
    'text': 'other text',
    'decryptedText': 'forged',
    'stickerAssetPath': 'sticker',
    'stickerIsAnimated': true,
    'replyToId': 'original',
    'replyToText': 'quote',
    'replyToSenderName': 'sender',
    'forwardedFromUser': 'from',
    'amount': 15,
    'currency': 'GHS',
    'mediaUrl': 'https://example.org/file',
    'mediaWidth': 100,
    'mediaHeight': 120,
    'linkPreview': {1: 'malformed'},
    'metadata': {
      'e2ee': marker,
      'signingPublicKey': 'public',
      'bindingSignature': 'signature',
      'media': {1: 'malformed'},
      'storyReply': {'storyId': 'other'},
      'amount': 15,
    },
  }, myUserId: '1');

  test(
    'an envelope marker blocks mixed content even when malformed or empty',
    () {
      for (final type in [
        'TEXT',
        'STICKER',
        'FINANCE_MOMENT',
        'TRANSFER_SENT',
        'LINK',
        'IMAGE',
        'DOCUMENT',
      ]) {
        for (final marker in [null, '', false, envelope]) {
          final m = message(marker, type);
          expect(m.isEncrypted, isTrue);
          expect(m.kind, MessageKind.text);
          expect(m.text, 'Encrypted message');
          expect(m.quoteText, m.text);
          expect(m.decryptedText, isNull);
          expect(m.isTransactionRecord, isFalse);
          expect(m.isAnimatedSticker, isFalse);
          expect(m.hasMedia, isFalse);
          expect(m.localId, 'server');
          expect(m.metadata, {
            'e2ee': marker,
            'signingPublicKey': 'public',
            'bindingSignature': 'signature',
          });
          expect([
            m.stickerAssetPath,
            m.storyReply,
            m.mediaDimensions,
            m.replyToId,
            m.replyToText,
            m.replyToSenderName,
            m.forwardedFromUser,
            m.amount,
            m.currency,
            m.linkPreview,
          ], everyElement(isNull));
        }
      }
    },
  );

  test(
    'only the local display gets plaintext and a status change preserves it',
    () {
      final m = message(
        envelope,
        'TEXT',
      ).copyWith(decryptedText: 'private words');
      expect(
        m.copyWith(status: MessageStatus.read).decryptedText,
        'private words',
      );
      expect(m.copyWith(isDeleted: true).decryptedText, isNull);
      expect(m.copyWith(clearDecryptedText: true).decryptedText, isNull);
      expect(m.copyWith(senderId: 'other').decryptedText, isNull);
      expect(m.copyWith(id: 'another').decryptedText, isNull);
      expect(m.copyWith(expiresAt: DateTime(2000)).decryptedText, isNull);
      expect(m.copyWith(decryptedText: '   ').decryptedText, isNull);
      expect(m.text, 'Encrypted message');
      expect(m.quoteText, 'Encrypted message');
      expect(jsonEncode(m.toJson()), isNot(contains('private words')));
      expect(jsonEncode(m.toJson()), isNot(contains('envelope')));
      final stale = m.copyWith(
        text: 'downgrade',
        metadata: {},
        mediaUrl: 'https://example.org/file',
        isEdited: true,
      );
      expect(stale.isEncrypted, isTrue);
      expect(stale.isEdited, isFalse);
      expect(stale.hasMedia, isFalse);
      expect(stale.text, 'Encrypted message');
    },
  );

  test(
    'outgoing encrypted chat remains a placeholder across acknowledgement',
    () {
      final m = ChatMessage.optimistic(
        localId: 'local',
        senderId: '1',
        text: 'untrusted',
        metadata: {'e2ee': envelope},
        decryptedText: 'private words',
        replyToText: 'private quote',
        localFile: 'private file',
      );
      final ack = m.upgradeWithAck('server', DateTime.now());
      expect(ack.text, 'Encrypted message');
      expect(ack.decryptedText, 'private words');
      expect(ack.needsUpload, isFalse);
      expect(ack.replyToText, isNull);
      expect(jsonEncode(ack.toJson()), isNot(contains('private')));
      final plain = ChatMessage.optimistic(
        localId: 'plain',
        senderId: '1',
        text: 'normal',
        decryptedText: 'secret',
      );
      expect(plain.decryptedText, isNull);
      expect(plain.text, 'normal');
    },
  );
}
