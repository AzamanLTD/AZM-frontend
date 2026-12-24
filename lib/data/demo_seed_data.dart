// =============================================================================
// AZAMAN — DEMO SEED DATA
//
// Comprehensive mock data for demo mode. Every endpoint the app calls
// is intercepted by DemoInterceptor (in api_client.dart) and served
// from these maps. Data is realistic: Ghanaian names, GHS currency,
// real-looking AZM IDs, plausible balances, timestamps within the last
// few days, etc.
//
// The demo user is "Pyrax Mensah" (AZM-000123456), a verified user with
// 12,450 AZM balance, 3 friends, 2 group chats, 4 marketplace ads,
// 2 savings goals, 1 active vault, 1 active susu.
// =============================================================================

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_pricing.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/models/business_models.dart';

class DemoSeedData {
  DemoSeedData._();

  /// A store or product shared into a demo chat, as the message fields a real
  /// share sends. It is read from the demo catalogue, so the card, the preview
  /// it opens and the shop always show the same item at the same price.
  static Map<String, dynamic> _sharedListing(
    String bizId, {
    String? productId,
  }) {
    Map<String, dynamic> priced(Object? json) =>
        addDemoCediPrices(json) as Map<String, dynamic>;
    final business = BusinessProfile.fromJson(
      priced(DemoMarketplaceSeed.getBusinessByBizId(bizId)['business']),
    );
    final product = productId == null
        ? null
        : BusinessProduct.fromJson(
            priced(DemoMarketplaceSeed.getProductById(productId)['product']),
          );
    final share = product == null
        ? MarketplaceShare.store(business)!
        : MarketplaceShare.product(business, product)!;
    // Demo pictures are drawn on the phone; a real share only ever carries a
    // public photo. The card opens the link in `content`, never the picture.
    final picture = product == null
        ? business.coverImageUrl
        : product.imageUrls.first;
    return {
      'content': share.link,
      'messageType': 'LINK',
      'mediaUrl': picture,
      'mediaType': 'LINK',
      'linkPreview': {...share.preview.toJson(), 'image': picture},
    };
  }

  // ── Demo User ─────────────────────────────────────────────────────────
  static const String demoUserId = '1';
  static const String demoUsername = 'Pyrax';
  static const String demoToken = 'demo-token-not-real';

  /// The demo user's picture: a drawn man avatar (see az_avatar_art.dart).
  static const String demoAvatar = 'art:person:man:11';

  /// The drawn picture of a demo person, by username. Anyone not listed gets a
  /// stable picture picked from their name, so no demo person is ever left
  /// with a bare initial.
  static String avatarFor(String name) {
    const known = <String, String>{
      demoUsername: demoAvatar,
      'Bella': 'art:person:woman:1',
      'Lamar': 'art:person:cap:7',
      'Ibrah': 'art:person:glasses:4',
      'Alfred': 'art:person:headphones:6',
      'adwoa_boateng': 'art:person:gele:5',
      'crypto_gh': 'art:person:moon:0',
      'ama_k': 'art:person:braids:2',
      'yaw_o': 'art:person:football:3',
    };
    final hit = known[name];
    if (hit != null) return hit;
    var h = 0;
    for (final u in name.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    const styles = [
      'woman',
      'man',
      'sun',
      'cap',
      'leaf',
      'glasses',
      'bird',
      'braids',
    ];
    return 'art:person:${styles[h % styles.length]}:${h % 8}';
  }

  // ── /auth/me/{id} ─────────────────────────────────────────────────────
  static Map<String, dynamic> authMe() => {
    'user': {
      'id': 1,
      'username': demoUsername,
      'inviteCode': demoUsername,
      'email': 'pyrax@demo.azaman.app',
      'role': 'USER',
      'profilePictureUrl': demoAvatar,
      'azamanId': 'AZM-000123456',
      'availableBalance': 12450.00,
      'vendorUnallocatedBalance': 0,
      'escrowLockedBalance': 350.00,
      'disputeEscrowBalance': 0,
      'azmBalance': 12450.00,
      'kycStatus': 'VERIFIED',
      'banStatus': 'ACTIVE',
    },
  };

  // ── /users/dashboard ──────────────────────────────────────────────────
  static Map<String, dynamic> dashboard() => {
    'data': {
      'totalBalance': 12450.00,
      'availableBalance': 12450.00,
      'escrowLocked': 350.00,
      'azmBalance': 12450.00,
      'yellowCardRate': 15.42,
      'ghsEquivalent': 192045.90,
    },
  };

  // ── /users/preferences ────────────────────────────────────────────────
  static Map<String, dynamic> preferences() => {
    'data': {
      'theme': 'system',
      'shortcuts': ['deposit', 'withdraw', 'send', 'susu'],
      'notifications': {'trades': true, 'messages': true, 'marketing': false},
    },
  };

  // ── /users/onboarding ────────────────────────────────────────────────
  static Map<String, dynamic> onboarding() => {
    'data': {'completed': true},
  };

  // ── /friends ─────────────────────────────────────────────────────────
  static List<Map<String, dynamic>> friends() => [
    {
      'friendshipId': 101,
      'friend': {
        'id': 2,
        'username': 'Bella',
        'profilePictureUrl': 'art:person:woman:1',
      },
      'latestMessage': {
        'content': 'Hey Pyrax! Are we still on for Friday?',
        'createdAt': _hoursAgo(2),
        'messageType': 'TEXT',
      },
      'unreadCount': 3,
    },
    {
      'friendshipId': 102,
      'friend': {
        'id': 3,
        'username': 'Lamar',
        'profilePictureUrl': 'art:person:cap:7',
      },
      'latestMessage': {
        'content': 'Sent you the GHS 200 for the susu',
        'createdAt': _hoursAgo(5),
        'messageType': 'TEXT',
      },
      'unreadCount': 0,
    },
    {
      'friendshipId': 103,
      'friend': {
        'id': 4,
        'username': 'Ibrah',
        'profilePictureUrl': 'art:person:glasses:4',
      },
      'latestMessage': {
        'content': 'Booked for Saturday. We could all wear these tees!',
        'createdAt': _hoursAgo(25, 50),
        'messageType': 'TEXT',
      },
      'unreadCount': 1,
    },
  ];

  // ── /friends/{id}/profile ────────────────────────────────────────────
  /// The profile of the friend in a demo thread, in the shape the real route
  /// answers with. Only values the demo seed actually has: the counts and
  /// rates it cannot back are left out, so the screen shows a dash.
  static Map<String, dynamic> friendProfile(String friendshipId) {
    final match = friends().where(
      (f) => '${f['friendshipId']}' == friendshipId,
    );
    if (match.isEmpty) return {'error': 'Not found'};
    final f = match.first['friend'] as Map<String, dynamic>;
    return {
      'profile': {
        'friendshipId': friendshipId,
        'friendSince': _hoursAgo(24 * 120),
        'friendshipStatus': 'ACCEPTED',
        'mutualTradesCompleted': 0,
        'friend': {
          'id': f['id'],
          'username': f['username'],
          'profilePictureUrl': f['profilePictureUrl'],
          'kycStatus': 'VERIFIED',
          'role': 'USER',
          // Trades and completion rate are left out on purpose: the demo has
          // no such history, so the profile shows "\u2014", not an invented 0.
          'positiveReviews': 0,
          'negativeReviews': 0,
          'completedTransactions': 0,
          'createdAt': _hoursAgo(24 * 200),
        },
      },
    };
  }

  // ── /friends/chat/{id}/messages ──────────────────────────────────────
  static Map<String, dynamic> friendMessages(String friendshipId) {
    // The real route answers with the friend alongside the messages; the
    // thread header reads the picture and presence from it.
    final match = friends().where(
      (f) => '${f['friendshipId']}' == friendshipId,
    );
    final friend = match.isEmpty ? null : match.first['friend'];
    final body = _friendMessagesBody(friendshipId);
    return {
      ...body,
      // Each message carries its sender's picture, so a money card shows a
      // face and not an initial.
      'messages': [
        for (final m in body['messages'] as List)
          {
            ...m as Map<String, dynamic>,
            'senderAvatar': avatarFor('${m['senderUsername']}'),
          },
      ],
      'friend': ?friend,
    };
  }

  static Map<String, dynamic> _friendMessagesBody(String friendshipId) {
    switch (friendshipId) {
      case '101':
        return {
          'messages': [
            // Earlier in the thread: a photo, a voice note, a file and a link,
            // so the thread Recap has something real to count.
            {
              'id': 'm101-0a',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': '',
              'messageType': 'IMAGE',
              'mediaUrl': 'art:eat:2',
              'createdAt': _hoursAgo(30),
              'status': 'READ',
            },
            {
              'id': 'm101-0b',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': '',
              'messageType': 'AUDIO',
              'mediaUrl': 'https://example.invalid/demo/voice-note.m4a',
              'createdAt': _hoursAgo(29),
              'status': 'READ',
            },
            {
              'id': 'm101-0c',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': 'Republic Bar menu.pdf',
              'messageType': 'DOCUMENT',
              'mediaUrl': 'https://example.invalid/demo/menu.pdf',
              'createdAt': _hoursAgo(28),
              'status': 'READ',
            },
            {
              'id': 'm101-0d',
              'senderId': 2,
              'senderUsername': 'Bella',
              ..._sharedListing(
                DemoMarketplaceSeed.restaurantBizId,
                productId: 'dish-jollof',
              ),
              'createdAt': _hoursAgo(27),
              'status': 'READ',
            },
            {
              'id': 'm101-1',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': 'Hey Pyrax! Are we still on for Friday?',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(2),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-2',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': 'Yes! 6pm at Republic Bar right?',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(1, 55),
              'status': 'READ',
            },
            {
              'id': 'm101-3',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': "Perfect! Don't forget to bring the speaker",
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(1, 50),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-4',
              'senderId': 2,
              'senderUsername': 'Bella',
              'messageType': 'TRANSFER_COMPLETED',
              'content': 'For the speaker rental',
              'metadata': {
                'amount': 150.00,
                'currency': 'GHS',
                'type': 'received',
                'status': 'COMPLETED',
                'memo': 'For the speaker rental',
                'reference': 'AZM-TXN-001',
              },
              'createdAt': _hoursAgo(1, 45),
              'status': 'DELIVERED',
            },
            // Finance moments: a bill from a restaurant, a split with
            // per-person states the server confirmed, and a request that is
            // still open.
            {
              'id': 'm101-4b',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'bill',
                'businessName': "Chef Abby's",
                'title': 'Table 6, Friday lunch',
                'amountGhs': '312.00',
                'status': 'PENDING',
                'items': [
                  {
                    'name': 'Jollof and chicken',
                    'qty': 2,
                    'amountGhs': '160.00',
                  },
                  {'name': 'Waakye special', 'qty': 1, 'amountGhs': '70.00'},
                  {'name': 'Fresh juice', 'qty': 3, 'amountGhs': '60.00'},
                  {'name': 'Service charge', 'amountGhs': '22.00'},
                ],
              },
              'createdAt': _hoursAgo(1, 30),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-5',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'split',
                'title': 'Friday dinner at Republic Bar',
                'amountGhs': '480.00',
                'people': [
                  {
                    'name': 'Bella',
                    'avatarUrl': avatarFor('Bella'),
                    'status': 'PAID',
                    'amountGhs': '120.00',
                  },
                  {
                    'name': demoUsername,
                    'avatarUrl': demoAvatar,
                    'status': 'PENDING',
                    'amountGhs': '120.00',
                    'you': true,
                    'requestId': 'demo-share-1',
                  },
                  {
                    'name': 'Lamar',
                    'avatarUrl': avatarFor('Lamar'),
                    'status': 'PAID',
                    'amountGhs': '120.00',
                  },
                  {
                    'name': 'Ibrah',
                    'avatarUrl': avatarFor('Ibrah'),
                    'status': 'PENDING',
                    'amountGhs': '120.00',
                  },
                ],
              },
              'createdAt': _hoursAgo(1, 20),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-6',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'request',
                'transferId': 'demo-transfer-1',
                'title': 'Your share of the table deposit',
                'amountGhs': '150.00',
                'status': 'PENDING',
              },
              'createdAt': _hoursAgo(1, 10),
              'status': 'DELIVERED',
            },
            // Every ticket case, so the thread shows who each one is from:
            // I sent, I requested (pending), they requested and it is paid,
            // and a request I declined.
            {
              'id': 'm101-7',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': 'Taxi share',
              'messageType': 'TRANSFER_COMPLETED',
              'metadata': {
                'amount': 40.00,
                'currency': 'GHS',
                'type': 'sent',
                'status': 'COMPLETED',
                'memo': 'Taxi share',
                'reference': 'AZM-TXN-004',
                'method': 'Azaman transfer',
              },
              'createdAt': _hoursAgo(1, 5),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-8',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': 'Lunch last week',
              'messageType': 'TRANSFER_REQUEST',
              'metadata': {
                'amount': 60.00,
                'currency': 'GHS',
                'status': 'pending',
                'transferId': 'demo-transfer-2',
                'memo': 'Lunch last week',
                'reference': 'AZM-REQ-004',
                'method': 'Azaman transfer',
              },
              'createdAt': _hoursAgo(1, 2),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-9',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'request',
                'title': 'Coffee run',
                'amountGhs': '45.00',
                'status': 'PAID',
                'reference': 'AZM-REQ-003',
                'method': 'Azaman transfer',
              },
              'createdAt': _hoursAgo(1),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-10',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'request',
                'title': 'Parking fee',
                'amountGhs': '25.00',
                'status': 'DECLINED',
              },
              'createdAt': _hoursAgo(0, 50),
              'status': 'DELIVERED',
            },
            // Every ticket state opens a detail page: a request waiting on
            // me, two of mine that closed unpaid, and money Bella sent.
            {
              'id': 'm101-11',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'request',
                'title': 'Gym day pass',
                'amountGhs': '80.00',
                'status': 'PENDING',
                'transferId': 'demo-transfer-3',
                'reference': 'AZM-REQ-005',
                'method': 'Azaman transfer',
              },
              'createdAt': _hoursAgo(0, 40),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-12',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'request',
                'title': 'Concert ticket',
                'amountGhs': '150.00',
                'status': 'DECLINED',
                'reference': 'AZM-REQ-006',
                'method': 'Azaman transfer',
              },
              'createdAt': _hoursAgo(0, 30),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-13',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'request',
                'title': 'Rent top-up',
                'amountGhs': '200.00',
                'status': 'EXPIRED',
                'reference': 'AZM-REQ-007',
                'method': 'Azaman transfer',
              },
              'createdAt': _hoursAgo(0, 20),
              'status': 'DELIVERED',
            },
            {
              'id': 'm101-14',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': 'Thanks for lunch',
              'messageType': 'TRANSFER_COMPLETED',
              'metadata': {
                'amount': 35.00,
                'currency': 'GHS',
                'type': 'received',
                'status': 'COMPLETED',
                'memo': 'Thanks for lunch',
                'reference': 'AZM-TXN-005',
                'method': 'Azaman transfer',
              },
              'createdAt': _hoursAgo(0, 10),
              'status': 'DELIVERED',
            },
          ],
          'hasMore': false,
        };
      case '102':
        return {
          'messages': [
            {
              'id': 'm102-1',
              'senderId': 3,
              'senderUsername': 'Lamar',
              'content': "Bro, the susu this month - I'll pay on Monday",
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(6),
              'status': 'READ',
            },
            {
              'id': 'm102-2',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': "No worries, I've got you covered",
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(5, 50),
              'status': 'READ',
            },
            {
              'id': 'm102-4',
              'senderId': 3,
              'senderUsername': 'Lamar',
              'messageType': 'TRANSFER_COMPLETED',
              'content': 'Susu contribution - August',
              'metadata': {
                'amount': 200.00,
                'currency': 'GHS',
                'type': 'received',
                'status': 'COMPLETED',
                'memo': 'Susu contribution - August',
                'reference': 'AZM-TXN-002',
              },
              'createdAt': _hoursAgo(4, 55),
              'status': 'READ',
            },
            {
              'id': 'm102-5',
              'senderId': 3,
              'senderUsername': 'Lamar',
              'content': '',
              'messageType': 'FINANCE_MOMENT',
              'metadata': {
                'financeMoment': 'receipt',
                'title': 'Susu snacks order, Kaneshie',
                'businessName': 'Kaneshie Snacks Corner',
                'amountGhs': '64.50',
                'status': 'PAID',
                'items': [
                  {'name': 'Meat pie', 'qty': 3, 'amountGhs': '30.00'},
                  {'name': 'Bofrot', 'qty': 5, 'amountGhs': '17.50'},
                  {'name': 'Sobolo 500ml', 'qty': 2, 'amountGhs': '17.00'},
                ],
              },
              'createdAt': _hoursAgo(4, 30),
              'status': 'READ',
            },
          ],
          'hasMore': false,
        };
      case '103':
        return {
          'messages': [
            {
              'id': 'm103-1',
              'senderId': 4,
              'senderUsername': 'Ibrah',
              'content': 'Check out this place I found for the team meetup!',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(28),
              'status': 'DELIVERED',
            },
            {
              'id': 'm103-2',
              'senderId': 4,
              'senderUsername': 'Ibrah',
              ..._sharedListing(DemoMarketplaceSeed.hotelBizId),
              'createdAt': _hoursAgo(27, 55),
              'status': 'DELIVERED',
            },
            // Two photos of that same place.
            for (final (i, photo) in const [
              DemoMedia.hAlt,
              DemoMedia.hThird,
            ].indexed)
              {
                'id': 'm103-2-photo-${i + 1}',
                'senderId': 4,
                'senderUsername': 'Ibrah',
                'content': '',
                'messageType': 'IMAGE',
                'mediaUrl': photo,
                'createdAt': _hoursAgo(27, 54 - i),
                'status': 'DELIVERED',
              },
            {
              'id': 'm103-3',
              'senderId': 1,
              'senderUsername': demoUsername,
              'messageType': 'TRANSFER_COMPLETED',
              'content': 'Team meetup deposit',
              'metadata': {
                'amount': 75.00,
                'currency': 'GHS',
                'type': 'sent',
                'status': 'COMPLETED',
                'memo': 'Team meetup deposit',
                'reference': 'AZM-TXN-003',
              },
              'createdAt': _hoursAgo(27),
              'status': 'READ',
            },
            {
              'id': 'm103-4',
              'senderId': 4,
              'senderUsername': 'Ibrah',
              'content': 'Perfect! That covers the venue. Thank you!',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(26, 30),
              'status': 'DELIVERED',
            },
            {
              'id': 'm103-5',
              'senderId': 4,
              'senderUsername': 'Ibrah',
              ..._sharedListing(
                DemoMarketplaceSeed.retailBizId,
                productId: 'prod-tshirt',
              ),
              'createdAt': _hoursAgo(26),
              'status': 'DELIVERED',
            },
            {
              'id': 'm103-6',
              'senderId': 4,
              'senderUsername': 'Ibrah',
              'content': 'Booked for Saturday. We could all wear these tees!',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(25, 50),
              'status': 'DELIVERED',
            },
          ],
          'hasMore': false,
        };
      default:
        return {'messages': [], 'hasMore': false};
    }
  }

  // ── /friends/chat/conversations ────────────────────────────────────
  static Map<String, dynamic> personalChatConversations() => {
    'success': true,
    'chats': [
      {
        'id': 'chat-1',
        'contactId': 3,
        'contactAzamanId': 'AZM-000000003',
        'contactName': 'ama_serwaa',
        'lastMessage': 'Hey! Are we still on for Friday?',
        'lastMessageTime': _hoursAgo(2),
        'unreadCount': 2,
      },
      {
        'id': 'chat-2',
        'contactId': 5,
        'contactAzamanId': 'AZM-000000005',
        'contactName': 'Alfred',
        'lastMessage': 'Sent you the GHS 150 for lunch 🙏',
        'lastMessageTime': _hoursAgo(8),
        'unreadCount': 0,
      },
      {
        'id': 'chat-3',
        'contactId': 7,
        'contactAzamanId': 'AZM-000000007',
        'contactName': 'kofi_danku',
        'lastMessage': 'The USDT rate is looking good today',
        'lastMessageTime': _hoursAgo(26),
        'unreadCount': 0,
      },
    ],
  };

  // ── /friends/requests ────────────────────────────────────────────────
  static Map<String, dynamic> friendRequests() => {
    'success': true,
    'total': 1,
    'requests': [
      {
        'id': 201,
        'fromUser': {
          'id': 5,
          'username': 'Alfred',
          'profilePictureUrl': 'art:person:headphones:6',
        },
        'requester': {
          'id': 5,
          'username': 'Alfred',
          'profilePictureUrl': 'art:person:headphones:6',
        },
        'createdAt': _hoursAgo(12),
        'status': 'PENDING',
      },
    ],
  };

  // ── /friends/chat/unread-count ───────────────────────────────────────
  static Map<String, dynamic> unreadCount() => {'unreadCount': 4};

  // ── /group-chats ─────────────────────────────────────────────────────
  static List<Map<String, dynamic>> groupChats() => [
    {
      'id': 'grp-1',
      'name': 'Friday Squad',
      'description': 'Weekend plans and chill',
      'avatarUrl': null,
      'status': 'ACTIVE',
      'susuGroupId': null,
      'susuStatus': null,
      'members': [
        {
          'id': 1,
          'userId': 1,
          'user': {
            'username': demoUsername,
            'profilePictureUrl': 'art:person:man:11',
          },
          'role': 'ADMIN',
        },
        {
          'id': 2,
          'userId': 2,
          'user': {
            'username': 'Bella',
            'profilePictureUrl': 'art:person:woman:1',
          },
          'role': 'MEMBER',
        },
        {
          'id': 3,
          'userId': 3,
          'user': {
            'username': 'Lamar',
            'profilePictureUrl': 'art:person:cap:7',
          },
          'role': 'MEMBER',
        },
        {
          'id': 4,
          'userId': 4,
          'user': {
            'username': 'Ibrah',
            'profilePictureUrl': 'art:person:glasses:4',
          },
          'role': 'MEMBER',
        },
      ],
      'updatedAt': _hoursAgo(1),
    },
    {
      'id': 'grp-2',
      'name': 'Susu Circle - August',
      'description': 'Monthly rotational savings group',
      'avatarUrl': null,
      'status': 'ACTIVE',
      'susuGroupId': 'susu-1',
      'susuGroup': {'status': 'ACTIVE', 'initiationDeadline': null},
      'members': [
        {
          'id': 1,
          'userId': 1,
          'user': {
            'username': demoUsername,
            'profilePictureUrl': 'art:person:man:11',
          },
          'role': 'ADMIN',
        },
        {
          'id': 3,
          'userId': 3,
          'user': {
            'username': 'Lamar',
            'profilePictureUrl': 'art:person:cap:7',
          },
          'role': 'MEMBER',
        },
        {
          'id': 5,
          'userId': 5,
          'user': {
            'username': 'Alfred',
            'profilePictureUrl': 'art:person:headphones:6',
          },
          'role': 'MEMBER',
        },
        {
          'id': 6,
          'userId': 6,
          'user': {
            'username': 'adwoa_boateng',
            'profilePictureUrl': 'art:person:gele:5',
          },
          'role': 'MEMBER',
        },
      ],
      'updatedAt': _hoursAgo(3),
    },
  ];

  // ── /group-chats/{id}/messages ───────────────────────────────────────
  static Map<String, dynamic> groupMessages(String groupId) {
    switch (groupId) {
      case 'grp-1':
        return {
          'messages': [
            {
              'id': 'g1-1',
              'senderId': 2,
              'senderUsername': 'Bella',
              'content': "Who's bringing the Jollof?",
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(3),
              'status': 'READ',
            },
            {
              'id': 'g1-2',
              'senderId': 3,
              'senderUsername': 'Lamar',
              'content': 'I got the drinks covered',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(2, 45),
              'status': 'READ',
            },
            {
              'id': 'g1-3',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': "I'll bring the speaker and playlist",
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(2, 30),
              'status': 'READ',
            },
            {
              'id': 'g1-4',
              'senderId': 4,
              'senderUsername': 'Ibrah',
              'content': 'Legend!',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(1),
              'status': 'READ',
            },
          ],
          'hasMore': false,
        };
      case 'grp-2':
        return {
          'messages': [
            {
              'id': 'g2-1',
              'senderId': 1,
              'senderUsername': demoUsername,
              'content': 'Susu cycle 2 starts Monday! Everyone ready?',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(24),
              'status': 'READ',
            },
            {
              'id': 'g2-2',
              'senderId': 3,
              'senderUsername': 'Lamar',
              'content': "Ready! I'll pay Monday morning",
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(20),
              'status': 'READ',
            },
            {
              'id': 'g2-3',
              'senderId': 6,
              'senderUsername': 'adwoa_boateng',
              'content': 'Same here. Thanks for organizing this',
              'messageType': 'TEXT',
              'createdAt': _hoursAgo(5),
              'status': 'READ',
            },
          ],
          'hasMore': false,
        };
      default:
        return {'messages': [], 'hasMore': false};
    }
  }

  // ── /oracle/rates ─────────────────────────────────────────────────────
  static Map<String, dynamic> oracleRates() => {
    'success': true,
    'data': {
      'liveUsdToGhs': 15.42,
      'liveRetailRate': 15.38,
      'liveCorporateRate': 15.45,
      'rateSource': 'YELLOWCARD',
      'lastSync': _minutesAgo(3),
      // The freshness contract the app requires before it will use a rate,
      // so a cedi transfer can be composed and reviewed in the demo.
      'pair': 'USDC/GHS',
      'settlementCurrency': 'USDC',
      'displayCurrency': 'GHS',
      'isFresh': true,
      'lastExternalSync': DateTime.now().toUtc().toIso8601String(),
      'externalRateAgeSeconds': 5,
      'rateFreshnessMaxAgeSeconds': 900,
    },
  };

  // ── /trades/active ───────────────────────────────────────────────────
  static Map<String, dynamic> activeTrades() => {
    'trades': [
      {
        'id': 'trade-1',
        'status': 'IN_PROGRESS',
        'amountFiat': 1542.00,
        'amountCrypto': 100.00,
        'vendorUsername': 'crypto_gh',
        'isDisputed': false,
      },
    ],
  };

  // ── /trades/history ──────────────────────────────────────────────────
  static Map<String, dynamic> tradeHistory() => {
    'success': true,
    'history': [
      {
        'id': 'trade-1',
        'status': 'IN_PROGRESS',
        'amountFiat': 1542.00,
        'amountCrypto': 100.00,
        'vendorUsername': 'crypto_gh',
        'createdAt': _hoursAgo(20),
        'iAmVendor': false,
      },
      {
        'id': 'trade-2',
        'status': 'COMPLETED',
        'amountFiat': 771.00,
        'amountCrypto': 50.00,
        'vendorUsername': 'pay_fast',
        'createdAt': _hoursAgo(72),
        'iAmVendor': false,
      },
      {
        'id': 'trade-3',
        'status': 'COMPLETED',
        'amountFiat': 308.40,
        'amountCrypto': 20.00,
        'vendorUsername': 'crypto_gh',
        'createdAt': _hoursAgo(120),
        'iAmVendor': false,
      },
    ],
  };

  // ── /wallet/history ──────────────────────────────────────────────────
  static Map<String, dynamic> walletHistory() => {
    'success': true,
    'history': [
      {
        'id': 'w-1',
        'type': 'WITHDRAWAL',
        'amount': 500.00,
        'currency': 'GHS',
        'status': 'PENDING',
        'payoutMethod': 'MOMO',
        'network': 'MTN',
        'createdAt': _hoursAgo(4),
      },
      {
        'id': 'w-2',
        'type': 'DEPOSIT',
        'amount': 200.00,
        'currency': 'USDC',
        'status': 'COMPLETED',
        'createdAt': _hoursAgo(48),
      },
      {
        'id': 'w-3',
        'type': 'PEER_TRANSFER',
        'amount': 150.00,
        'currency': 'GHS',
        'status': 'COMPLETED',
        'createdAt': _hoursAgo(72),
      },
    ],
  };

  // ── /users/me/security-logs ─────────────────────────────────────────
  /// 30 synthetic security events so Account Activity is a genuinely
  /// long-scroll surface in demo mode (and in restoration tests).
  static Map<String, dynamic> securityLogs(int page, int limit) {
    const titles = [
      'Signed in',
      'Password changed',
      'New device sign-in',
      'PIN updated',
      'Two-factor method changed',
      'Session revoked',
      'Login from new location',
      'Security key registered',
    ];
    final logs = List.generate(30, (i) {
      final idx = 29 - i; // newest first
      return {
        'id': 'sec-${idx + 1}',
        'title': titles[idx % titles.length],
        'body': 'Security event recorded on the AZM account.',
        'createdAt': _hoursAgo(idx * 8),
        'isRead': idx < 5,
      };
    });
    final start = (page - 1) * limit;
    final end = (start + limit).clamp(0, logs.length);
    return {
      'success': true,
      'logs': logs.sublist(start, end),
      'total': logs.length,
    };
  }

  // ── /finance/transactions ────────────────────────────────────────────
  // The real answer's shape (`transactions`, `amountUsdc`, `metadata`), at the
  // demo rate of 15.42 cedis to the dollar. Cedi is the recorded truth; the
  // dollar figure is what the ledger stores beside it.
  static Map<String, dynamic> financeTransactions() {
    const rate = 15.42;
    Map<String, dynamic> row(
      String id,
      String type,
      double ghs,
      int hoursAgo, {
      bool out = false,
      String status = 'COMPLETED',
      String? who,
      String? provider,
      String? note,
      double feeGhs = 0,
    }) => {
      'id': id,
      'type': type,
      'amountUsdc': double.parse((ghs / rate).toStringAsFixed(2)),
      'feeUsdc': double.parse((feeGhs / rate).toStringAsFixed(2)),
      'status': status,
      'createdAt': _hoursAgo(hoursAgo),
      'providerRef': 'AZM-${id.toUpperCase()}-REF',
      'metadata': {
        'direction': out ? 'out' : 'in',
        'amountGhs': ghs,
        'rateAtInitiation': rate,
        'provider': ?provider,
        'counterparty': ?who,
        'description': ?note,
      },
    };
    return {
      'success': true,
      'transactions': [
        row(
          't-01',
          'INTERNAL_TRANSFER',
          48.00,
          1,
          out: true,
          who: 'Chef Abby\'s Kitchen',
          note: 'Order AZM-1001',
        ),
        row(
          't-02',
          'WITHDRAWAL_FIAT',
          500.00,
          4,
          out: true,
          status: 'PENDING',
          provider: 'MTN MoMo',
          feeGhs: 5,
        ),
        row(
          't-03',
          'INTERNAL_TRANSFER',
          200.00,
          9,
          who: 'Bella Owusu',
          note: 'For the susu',
        ),
        row(
          't-04',
          'SUSU_CONTRIBUTION',
          150.00,
          26,
          out: true,
          who: 'Susu Circle - August',
        ),
        row(
          't-05',
          'INTERNAL_TRANSFER',
          35.00,
          30,
          out: true,
          who: 'Kofi Mensah',
          note: 'Lunch',
        ),
        row('t-06', 'DEPOSIT_FIAT', 1000.00, 52, provider: 'Vodafone Cash'),
        row(
          't-07',
          'BUSINESS_INVOICE_PAYMENT',
          320.00,
          75,
          out: true,
          who: 'Accra Fuel Co.',
          note: 'Fuel',
        ),
        row('t-08', 'AZM_REWARD', 12.50, 100, note: 'Store voucher cashback'),
        row('t-09', 'SUSU_PAYOUT', 1800.00, 170, who: 'Susu Circle - July'),
        row(
          't-10',
          'WITHDRAWAL_FIAT',
          300.00,
          190,
          out: true,
          status: 'FAILED',
          provider: 'AirtelTigo Money',
        ),
        row(
          't-11',
          'INTERNAL_TRANSFER',
          80.00,
          240,
          out: true,
          who: 'Ama Boateng',
          note: 'Cinema',
        ),
        row('t-12', 'DEPOSIT_FIAT', 600.00, 330, provider: 'MTN MoMo'),
        row(
          't-13',
          'BUSINESS_INVOICE_PAYMENT',
          95.00,
          380,
          out: true,
          who: 'Bus to Kumasi',
          note: 'Ticket',
        ),
      ],
      'hasMore': false,
      'nextCursor': null,
    };
  }

  // ── /notifications ──────────────────────────────────────────────────
  // One row of every kind the Notification Center knows, so each swipe
  // button can be tried: a message (Reply, Mute), a payment request (Pay), a
  // transfer request with its id (Pay, Decline), a bill (Pay now), an order
  // (Track), a susu turn (Open), a friend request (Review), a security alert
  // (Review), a deposit and a welcome with nothing to open (Mark read,
  // Delete), and a read story reaction.
  static Map<String, dynamic> notifications() => {
    'success': true,
    'notifications': [
      ...DemoState.instance.extraNotifications,
      {
        'id': 'n-expired-seed',
        'category': 'STOREFRONT',
        'title': 'Order cancelled',
        'body':
            'Your order AZM-3999 from Chef Abby\'s was cancelled because it was not paid in time.',
        'isRead': false,
        'actionPayload': {
          'type': 'ORDER_EXPIRED',
          'orderId': 'ord-demo-x1',
          'orderRef': 'AZM-3999',
          'reason': 'UNPAID_TIMEOUT',
          'route': '/my-orders',
        },
        'createdAt': _hoursAgo(1),
      },
      {
        'id': 'n-1',
        'category': 'MESSAGE',
        'title': 'Bella sent you a message',
        'body': 'Bella: Hey Pyrax! Are we still on for Friday?',
        'isRead': false,
        'actionPayload': {
          'action': 'OPEN_CHAT',
          'conversationId': '101',
          'friendName': 'Bella',
          'friendId': '2',
        },
        'createdAt': _hoursAgo(0, 12),
      },
      {
        'id': 'n-2',
        'category': 'MONEY',
        'title': 'New payment request',
        'body':
            'Lamar requested GH\u20B5 120.00 from you for the weekend trip.',
        'isRead': false,
        'actionPayload': {
          'route': '/payment-requests',
          'action': 'OPEN_PAYMENT_REQUESTS',
          'requestId': 'pr-1',
        },
        'createdAt': _hoursAgo(0, 36),
      },
      {
        'id': 'n-3',
        'category': 'MONEY',
        'title': 'Ibrah asked you for GH\u20B5 45.00',
        'body': 'Reason: "Lunch at Buka". Open to review and pay.',
        'isRead': false,
        'actionPayload': {
          'action': 'OPEN_FRIEND_TRANSFER_REQUEST',
          'friendshipId': '103',
          'transferId': 'tr-1',
        },
        'createdAt': _hoursAgo(1, 30),
      },
      {
        'id': 'n-4',
        'category': 'MONEY',
        'title': 'ECG bill due in 2 days',
        'body': 'Your electricity bill of GH\u20B5 86.40 is due on Friday.',
        'isRead': false,
        'actionPayload': {'route': '/bills'},
        'createdAt': _hoursAgo(3),
      },
      {
        'id': 'n-5',
        'category': 'MONEY',
        'title': 'Order on its way',
        'body': 'Your order AZM-1001 is being prepared by the store.',
        'isRead': false,
        'actionPayload': {
          'action': 'OPEN_ORDER',
          'orderId': 'ord-1001',
          'orderRef': 'AZM-1001',
        },
        'createdAt': _hoursAgo(5),
      },
      {
        'id': 'n-6',
        'category': 'MONEY',
        'title': 'Your susu turn is next',
        'body': 'Your contribution to Susu Circle - August is due soon.',
        'isRead': false,
        'actionPayload': {'action': 'OPEN_SUSU', 'susuId': 'susu-1'},
        'createdAt': _hoursAgo(7),
      },
      {
        'id': 'n-7',
        'category': 'SOCIAL',
        'title': 'New friend request',
        'body': 'Alfred wants to be your friend.',
        'isRead': false,
        'actionPayload': {'action': 'OPEN_FRIEND_REQUEST'},
        'createdAt': _hoursAgo(9),
      },
      {
        'id': 'n-8',
        'category': 'SECURITY_ACCOUNT',
        'title': 'New sign-in on your account',
        'body': 'A sign-in from Accra was approved with your PIN.',
        'isRead': false,
        'createdAt': _hoursAgo(26),
      },
      {
        'id': 'n-9',
        'category': 'MONEY',
        'title': 'Deposit received',
        'body': 'GH\u20B5 200.00 from MTN MoMo is in your balance.',
        'isRead': false,
        'createdAt': _hoursAgo(29),
      },
      {
        'id': 'n-10',
        'category': 'SOCIAL',
        'title': 'Bella liked your story',
        'body': 'Your story from Saturday has 14 likes.',
        'isRead': true,
        'createdAt': _hoursAgo(52),
      },
      {
        'id': 'n-11',
        'category': 'SYSTEM',
        'title': 'Welcome to Azaman',
        'body':
            'Your account is ready. Explore Eat, Shop, Stay, Ride and Fuel.',
        'isRead': true,
        'createdAt': _hoursAgo(200),
      },
      {
        'id': 'n-12',
        'category': 'MONEY',
        'title': 'Order cancelled: not paid in time',
        'body':
            'Order AZM-0998 was released because the payment did not arrive '
            'within 30 minutes. Nothing was charged.',
        'isRead': false,
        'actionPayload': {
          'action': 'ORDER_EXPIRED',
          'orderId': 'ord-0998',
          'orderRef': 'AZM-0998',
          'reason': 'payment_not_received',
        },
        'createdAt': _hoursAgo(27),
      },
    ],
  };

  // ── /notifications/unread-count ─────────────────────────────────────
  static Map<String, dynamic> unreadNotifications() => {
    'success': true,
    'count': (notifications()['notifications'] as List)
        .where((n) => (n as Map)['isRead'] == false)
        .length,
  };

  // ── /savings/overview ───────────────────────────────────────────────
  static Map<String, dynamic> savingsOverview() => {
    'data': {
      'totalSavedGhs': 3200.00,
      'goals': [
        {
          'id': 'g-1',
          'name': 'New Laptop',
          'currentAmountGhs': 1800.00,
          'targetAmountGhs': 3500.00,
          'frequency': 'WEEKLY',
        },
        {
          'id': 'g-2',
          'name': 'Accra Trip',
          'currentAmountGhs': 1400.00,
          'targetAmountGhs': 2000.00,
          'frequency': 'MONTHLY',
        },
      ],
    },
  };

  // ── /vaults ──────────────────────────────────────────────────────────
  static Map<String, dynamic> vaults() => {
    'data': [
      {
        'id': 'v-1',
        'name': 'Emergency Fund',
        'balance': 2000.00,
        'currency': 'GHS',
        'lockedUntil': _daysFromNow(30),
        'apy': 8.5,
        'yieldEnabled': true,
        'autoRule': null,
      },
    ],
  };

  // ── /susu/me ─────────────────────────────────────────────────────────
  static Map<String, dynamic> susuGroups() => {
    'data': [
      {
        'id': 'susu-1',
        'name': 'Susu Circle - August',
        'status': 'ACTIVE',
        'contributionAmount': 200.00,
        'currency': 'GHS',
        'cycle': 2,
        'totalCycles': 4,
        'memberCount': 4,
        'nextPayoutUser': 'Lamar',
        'nextPayoutDate': _daysFromNow(7),
        'createdAt': _hoursAgo(240),
      },
    ],
  };

  // ── Susu detail fixtures ────────────────────────────────────────────
  // ONE deterministic Susu, internally consistent across EVERY route that
  // serves it: the /susu/me summary, the Phase-4 detail, the member roster,
  // the cycle schedule and the group-chat status route all agree on the
  // roster (grp-2's members), the slots, the cycle position (2 of 4) and
  // the payout order. Dates derive from the same relative helpers so the
  // demo drifts with the wall clock but never contradicts itself:
  //   • cycle 1 paid adwoa_boateng 7 days ago (slot 1, PAID_OUT)
  //   • cycle 2 collects now, pays Lamar in 7 days (slot 2, COLLECTING)
  //   • cycles 3 and 4 are pending — me (slot 3), then Alfred (slot 4)
  static Map<String, dynamic> susuDetail() => {
    'id': 'susu-1',
    'name': 'Susu Circle - August',
    'status': 'ACTIVE',
    'contributionUsdc': 200.00,
    'frequency': 'WEEKLY',
    'totalCycles': 4,
    'contractVersion': 'v1.0',
    'contractHash': 'demo-contract-hash',
    'activatedAt': _daysAgo(21),
    'initiator': {'id': 1, 'displayName': demoUsername},
    'members': susuMembers(),
    'cycles': susuCycles(),
  };

  static List<Map<String, dynamic>> susuMembers() => [
    {
      'susuMemberId': 'sm-1',
      'userId': 1,
      'displayName': demoUsername,
      'avatar': 'art:person:man:11',
      'cycleSlot': 3,
      'status': 'ACTIVE',
      'role': 'ADMIN',
    },
    {
      'susuMemberId': 'sm-3',
      'userId': 3,
      'displayName': 'Lamar',
      'avatar': 'art:person:cap:7',
      'cycleSlot': 2,
      'status': 'ACTIVE',
      'role': 'MEMBER',
    },
    {
      'susuMemberId': 'sm-5',
      'userId': 5,
      'displayName': 'Alfred',
      'avatar': 'art:person:headphones:6',
      'cycleSlot': 4,
      'status': 'ACTIVE',
      'role': 'MEMBER',
    },
    {
      'susuMemberId': 'sm-6',
      'userId': 6,
      'displayName': 'adwoa_boateng',
      'avatar': 'art:person:gele:5',
      'cycleSlot': 1,
      'status': 'ACTIVE',
      'role': 'MEMBER',
    },
  ];

  static List<Map<String, dynamic>> susuCycles() => [
    {
      'id': 'sc-1',
      'cycleNumber': 1,
      'scheduledRunAt': _daysAgo(7),
      'status': 'PAID_OUT',
      'payoutUserId': 6,
      'paidOutAt': _hoursAgo(156),
      'payoutAmount': 800.00,
    },
    {
      'id': 'sc-2',
      'cycleNumber': 2,
      'scheduledRunAt': _daysFromNow(7),
      'status': 'COLLECTING',
      'payoutUserId': 3,
    },
    {
      'id': 'sc-3',
      'cycleNumber': 3,
      'scheduledRunAt': _daysFromNow(14),
      'status': 'PENDING',
      'payoutUserId': 1,
    },
    {
      'id': 'sc-4',
      'cycleNumber': 4,
      'scheduledRunAt': _daysFromNow(21),
      'status': 'PENDING',
      'payoutUserId': 5,
    },
  ];

  // The group-chat susu status payload — same Susu, seen from the group
  // profile. The roster / contribution / cadence match the detail above.
  static Map<String, dynamic> susuGroupStatus() => {
    'susuGroupId': 'susu-1',
    'status': 'ACTIVE',
    'contributionUsdc': 200.00,
    'frequency': 'WEEKLY',
    'totalCycles': 4,
    'memberCount': 4,
    'readyCount': 4,
    'members': const [],
  };

  // ── /azm/summary ─────────────────────────────────────────────────────
  static Map<String, dynamic> azmSummary() => {
    'data': {
      'azmBalance': 12450.00,
      'totalEarned': 1860.00,
      'totalSpent': 410.00,
      'stakingTier': 'GOLD',
      'stakingApy': 12.5,
      'loginStreak': 7,
      'rewardsAvailable': 45.00,
    },
  };

  // ── /azm/rates ───────────────────────────────────────────────────────
  static Map<String, dynamic> azmRates() => {
    'data': {
      'azmToGhs': 1.0,
      'azmToUsd': 0.0649,
      'lastUpdated': _minutesAgo(5),
    },
  };

  // ── /azm/spend/options ──────────────────────────────────────────────
  static Map<String, dynamic> spendOptions() => {
    'data': [
      {'id': 'airtime', 'label': 'Airtime', 'icon': 'phone'},
      {'id': 'data', 'label': 'Data Bundle', 'icon': 'wifi'},
      {'id': 'electricity', 'label': 'Electricity', 'icon': 'bolt'},
      {'id': 'water', 'label': 'Water', 'icon': 'water_drop'},
    ],
  };

  // ── /azm/spend/card-skins ───────────────────────────────────────────
  static Map<String, dynamic> cardSkins() => {
    'data': [
      {
        'id': 'default',
        'name': 'Classic Gold',
        'price': 0,
        'owned': true,
        'equipped': true,
      },
      {
        'id': 'midnight',
        'name': 'Midnight',
        'price': 50,
        'owned': true,
        'equipped': false,
      },
      {
        'id': 'sunset',
        'name': 'Sunset',
        'price': 100,
        'owned': false,
        'equipped': false,
      },
      {
        'id': 'ocean',
        'name': 'Ocean Depth',
        'price': 150,
        'owned': false,
        'equipped': false,
      },
    ],
  };

  // ── /ads/mine (vendor dashboard — the demo user's own P2P ads) ──────
  static Map<String, dynamic> myAds() => {
    'ads': [
      {
        'id': 1,
        'type': 'SELL',
        'crypto': 'USDT',
        'pricePerUSD': 15.42,
        'margin': 2.8,
        'minLimit': 50,
        'maxLimit': 500,
        'paymentMethod': 'ZELLE',
        'terms': 'Zelle only. Fast release within 10 minutes.',
        'status': 'ACTIVE',
        'createdAt': _hoursAgo(2),
        'activeHoursStart': '08:00',
        'activeHoursEnd': '22:00',
        'maxPaymentWindow': 15,
      },
      {
        'id': 2,
        'type': 'SELL',
        'crypto': 'USDT',
        'pricePerUSD': 15.50,
        'margin': 3.3,
        'minLimit': 100,
        'maxLimit': 1000,
        'paymentMethod': 'US_BANK_TRANSFER',
        'terms': 'US bank transfer only. Chase, BofA, Wells Fargo.',
        'status': 'ACTIVE',
        'createdAt': _hoursAgo(5),
        'activeHoursStart': '09:00',
        'activeHoursEnd': '21:00',
        'maxPaymentWindow': 20,
      },
      {
        'id': 3,
        'type': 'BUY',
        'crypto': 'USDT',
        'pricePerUSD': 15.35,
        'margin': 1.9,
        'minLimit': 30,
        'maxLimit': 300,
        'paymentMethod': 'VENMO',
        'terms': 'Venmo only. No third-party payments.',
        'status': 'PAUSED',
        'createdAt': _daysAgo(1),
        'activeHoursStart': '08:00',
        'activeHoursEnd': '20:00',
        'maxPaymentWindow': 15,
      },
    ],
  };

  // ── /stories/feed ───────────────────────────────────────────────────
  static Map<String, dynamic> storiesFeed() => {
    'groups': [
      {
        'authorId': 2,
        'author': {
          'username': 'Bella',
          'profilePictureUrl': 'art:person:woman:1',
        },
        'hasUnseen': true,
        'isBoosted': false,
        'stories': [
          {
            'id': 's-1',
            'mediaUrl': 'art:eat:5',
            'mediaType': 'IMAGE',
            'caption': 'Friday vibes at the spot',
            'durationSeconds': 5,
            'boosted': false,
            'seen': false,
            'createdAt': _hoursAgo(3),
          },
          {
            'id': 's-1b',
            'mediaUrl': 'art:eat:6',
            'mediaType': 'IMAGE',
            'caption': 'Dinner was unreal',
            'durationSeconds': 5,
            'boosted': false,
            'seen': false,
            'createdAt': _hoursAgo(2),
          },
        ],
      },
      {
        'authorId': 3,
        'author': {
          'username': 'Lamar',
          'profilePictureUrl': 'art:person:cap:7',
        },
        'hasUnseen': true,
        'isBoosted': false,
        'stories': [
          {
            'id': 's-2',
            'mediaUrl': 'art:ride:7',
            'mediaType': 'IMAGE',
            'caption': 'New office setup',
            'durationSeconds': 5,
            'boosted': false,
            'seen': false,
            'createdAt': _hoursAgo(8),
          },
          {
            'id': 's-2b',
            'mediaUrl': 'art:ride:8',
            'mediaType': 'IMAGE',
            'caption': 'Late night grind',
            'durationSeconds': 5,
            'boosted': false,
            'seen': false,
            'createdAt': _hoursAgo(6),
          },
        ],
      },
      {
        'authorId': 10,
        'author': {
          'username': 'crypto_gh',
          'profilePictureUrl': 'art:person:moon:0',
        },
        'hasUnseen': false,
        'isBoosted': true,
        'stories': [
          {
            'id': 's-3',
            'mediaUrl': 'art:shop:9',
            'mediaType': 'IMAGE',
            'caption': 'New rates just dropped!',
            'durationSeconds': 5,
            'boosted': true,
            'seen': true,
            'createdAt': _hoursAgo(20),
          },
          {
            'id': 's-3b',
            'mediaUrl': 'art:shop:10',
            'mediaType': 'IMAGE',
            'caption': 'USDC pairs now live',
            'durationSeconds': 5,
            'boosted': false,
            'seen': true,
            'createdAt': _hoursAgo(5),
          },
        ],
      },
    ],
  };

  // ── /storefront/discover ─────────────────────────────────────────────
  static Map<String, dynamic> storefrontDiscover() => {
    'data': [
      {
        'id': 'biz-1',
        'name': "Chef Abby's",
        'logoUrl': 'art:logo:eat:1',
        'accentColor': '#F59E0B',
        'verified': true,
        'rating': 4.8,
        'followerCount': 1200,
        'isFollowing': false,
        'category': 'FOOD',
      },
      {
        'id': 'biz-2',
        'name': 'Advenr',
        'logoUrl': 'art:logo:ride:2',
        'accentColor': '#4F8EF7',
        'verified': true,
        'rating': 4.6,
        'followerCount': 850,
        'isFollowing': true,
        'category': 'FOOD',
      },
      {
        'id': 'biz-3',
        'name': 'Mr. Price',
        'logoUrl': 'art:logo:shop:3',
        'accentColor': '#00D97E',
        'verified': false,
        'rating': 4.3,
        'followerCount': 340,
        'isFollowing': false,
        'category': 'RETAIL',
      },
    ],
  };

  // ── /azm-stake/tier ──────────────────────────────────────────────────
  static Map<String, dynamic> stakingTier() => {
    'data': {
      'tier': 'GOLD',
      'apy': 12.5,
      'minimumStake': 1000.00,
      'currentStake': 5000.00,
      'rewardsEarned': 1860.00,
    },
  };

  // ── /azm-stake/stakes ────────────────────────────────────────────────
  static Map<String, dynamic> stakes() => {
    'data': [
      {
        'id': 'st-1',
        'amount': 5000.00,
        'tier': 'GOLD',
        'apy': 12.5,
        'startDate': _daysFromNow(-30),
        'endDate': _daysFromNow(335),
        'rewardsEarned': 1860.00,
        'status': 'ACTIVE',
      },
    ],
  };

  // ── /azm-auction/current ─────────────────────────────────────────────
  static Map<String, dynamic> auctionCurrent() => {
    'data': {
      'id': 'auc-1',
      'title': 'Rare Gold Skin NFT',
      'description': 'Limited edition gold card skin',
      'currentBid': 250.00,
      'bidders': 12,
      'endsAt': _daysFromNow(2),
      'image': null,
    },
  };

  // ── /azm/spend/history ───────────────────────────────────────────────
  static Map<String, dynamic> spendHistory() => {
    'data': [
      {
        'id': 'sp-1',
        'category': 'Airtime',
        'amount': 20.00,
        'date': _hoursAgo(48),
      },
      {
        'id': 'sp-2',
        'category': 'Data Bundle',
        'amount': 35.00,
        'date': _hoursAgo(96),
      },
    ],
  };

  // ── /trade-accounts/supported-methods ───────────────────────────────
  static Map<String, dynamic> supportedMethods() => {
    'data': [
      {'id': 'MTN_MOMO', 'label': 'MTN Mobile Money'},
      {'id': 'TELEKEL_CASH', 'label': 'Telecel Cash'},
      {'id': 'VODAFONE_CASH', 'label': 'Vodafone Cash'},
      {'id': 'BANK_TRANSFER', 'label': 'Bank Transfer'},
    ],
  };

  // ── /kyc/status ──────────────────────────────────────────────────────
  static Map<String, dynamic> kycStatus() => {
    'data': {'status': 'VERIFIED'},
    'kyc': {'status': 'VERIFIED', 'canReinitialize': false},
  };

  // ── /users/profile ───────────────────────────────────────────────────
  static Map<String, dynamic> userProfile() => {
    'data': {
      'id': 1,
      'username': demoUsername,
      'inviteCode': demoUsername,
      'email': 'pyrax@demo.azaman.app',
      'role': 'USER',
      'profilePictureUrl': 'art:person:man:11',
      'azamanId': 'AZM-000123456',
      'kycStatus': 'VERIFIED',
    },
  };

  // ── /users/me/milestones ────────────────────────────────────────────
  static Map<String, dynamic> milestones() => {
    'data': [
      {
        'id': 'ms-1',
        'title': 'First Trade',
        'completed': true,
        'date': _daysFromNow(-60),
      },
      {
        'id': 'ms-2',
        'title': 'First Deposit',
        'completed': true,
        'date': _daysFromNow(-90),
      },
      {
        'id': 'ms-3',
        'title': '7-Day Login Streak',
        'completed': true,
        'date': _hoursAgo(1),
      },
      {
        'id': 'ms-4',
        'title': 'First Susu Cycle',
        'completed': false,
        'date': null,
      },
    ],
  };

  // ── /vaults/yield/strategies ────────────────────────────────────────
  static Map<String, dynamic> yieldStrategies() => {
    'data': [
      {'id': 'conservative', 'name': 'Conservative', 'apy': 5.5, 'risk': 'LOW'},
      {'id': 'balanced', 'name': 'Balanced', 'apy': 8.5, 'risk': 'MEDIUM'},
      {'id': 'aggressive', 'name': 'Aggressive', 'apy': 12.0, 'risk': 'HIGH'},
    ],
  };

  // ── /round-up ────────────────────────────────────────────────────────
  static Map<String, dynamic> roundUp() => {
    'data': {'enabled': true, 'totalSaved': 42.50},
  };

  // ── /wallet/deposit-address/polygon ─────────────────────────────────
  static Map<String, dynamic> depositAddress() => {
    'data': {'address': '0xDemo1234567890abcdef1234567890abcdef1234'},
  };

  // ── Empty/generic responses ──────────────────────────────────────────
  static Map<String, dynamic> emptyData() => {'data': []};

  /// Pre-seeded saved MoMo accounts for the deposit flow (demo mode).
  static Map<String, dynamic> savedMomoAccounts() => {
    'accounts': [
      {
        'id': 'momo-001',
        'nickname': 'My MTN',
        'provider': 'MTN',
        'phoneNumber': '+233244123456',
        'accountName': 'Kwame Mensah',
        'isVerified': true,
        'isPrimary': true,
        'lastUsedAt': DateTime.now()
            .subtract(const Duration(hours: 2))
            .toUtc()
            .toIso8601String(),
        'createdAt': DateTime.now()
            .subtract(const Duration(days: 30))
            .toUtc()
            .toIso8601String(),
      },
      {
        'id': 'momo-002',
        'nickname': 'Telecel Acct',
        'provider': 'TELECEL',
        'phoneNumber': '+233500987654',
        'accountName': 'Ama Boateng',
        'isVerified': true,
        'isPrimary': false,
        'lastUsedAt': DateTime.now()
            .subtract(const Duration(days: 5))
            .toUtc()
            .toIso8601String(),
        'createdAt': DateTime.now()
            .subtract(const Duration(days: 15))
            .toUtc()
            .toIso8601String(),
      },
    ],
  };

  /// Demo deposit validation response — simulates a successful name lookup.
  static Map<String, dynamic> depositValidateName() => {
    'success': true,
    'data': 'Kwame Mensah',
  };

  /// Demo Moolre deposit initiation — no OTP required, returns a reference.
  static Map<String, dynamic> depositInitiated() => {
    'success': true,
    'data': {
      'reference': 'DEP-DEMO-\${DateTime.now().millisecondsSinceEpoch}',
      'amountGhs': null, // filled by the interceptor from the request body
      'instructions':
          'Approve the mobile money prompt on your phone to complete the deposit.',
      'requiresOtp': false,
    },
  };

  /// Demo deposit OTP confirmation.
  static Map<String, dynamic> depositOtpConfirmed() => {
    'success': true,
    'data': {'reference': 'DEP-DEMO-CONFIRMED', 'status': 'COMPLETED'},
  };
  static Map<String, dynamic> nullData() => {'data': null};
  static Map<String, dynamic> okSuccess() => {
    'data': {'ok': true},
  };

  /// The demo user, in the `sender` shape the backend embeds in every
  /// message payload.
  static Map<String, dynamic> _demoSender() => {
    'id': 1,
    'username': demoUsername,
    'profilePictureUrl': authMe()['user']['profilePictureUrl'],
  };

  /// POST /friends/chat/{id}/messages — mirrors the REAL backend contract
  /// (directMessageController.sendMessage: 201 {success, message}). The
  /// client's send path reads `message.id` / `message.createdAt` to
  /// upgrade the optimistic bubble; the generic okSuccess envelope made
  /// every demo send fail with an unspecific retry state (the generic
  /// Chat failure). This echoes the sent content back as a
  /// server-canonical row, exactly like production.
  static Map<String, dynamic> sentDirectMessage({
    required String friendshipId,
    required Map<String, dynamic> body,
  }) {
    final now = DateTime.now();
    return {
      'success': true,
      'message': {
        'id': 'fm-demo-${now.millisecondsSinceEpoch}',
        'friendshipId': friendshipId,
        'senderId': 1,
        'sender': _demoSender(),
        'receiverId': _friendIdFor(friendshipId),
        'content': body['content'],
        'messageType': body['messageType'] ?? 'TEXT',
        if (body['metadata'] != null) 'metadata': body['metadata'],
        if (body['mediaUrl'] != null) 'mediaUrl': body['mediaUrl'],
        if (body['mediaType'] != null) 'mediaType': body['mediaType'],
        if (body['mediaMimeType'] != null)
          'mediaMimeType': body['mediaMimeType'],
        if (body['mediaSize'] != null) 'mediaSize': body['mediaSize'],
        if (body['mediaDuration'] != null)
          'mediaDuration': body['mediaDuration'],
        if (body['mediaWaveformPeaks'] != null)
          'mediaWaveformPeaks': body['mediaWaveformPeaks'],
        if (body['linkPreview'] != null) 'linkPreview': body['linkPreview'],
        if (body['replyToId'] != null) 'replyToId': body['replyToId'],
        if (body['replyToText'] != null) 'replyToText': body['replyToText'],
        if (body['replyToSenderName'] != null)
          'replyToSenderName': body['replyToSenderName'],
        'isRead': false,
        'createdAt': now.toUtc().toIso8601String(),
      },
    };
  }

  /// POST /group-chats/{id}/messages — mirrors the REAL backend contract
  /// (groupChatController.sendMessage: 201 {success, message}) where the
  /// service flattens the nested `media` body into mediaUrl/mediaType/...
  /// exactly as the client's ChatMessage.fromJson expects on reload.
  static Map<String, dynamic> sentGroupMessage({
    required String groupId,
    required Map<String, dynamic> body,
  }) {
    final now = DateTime.now();
    final media = body['media'] is Map<String, dynamic>
        ? body['media'] as Map<String, dynamic>
        : null;
    return {
      'success': true,
      'message': {
        'id': 'gm-demo-${now.millisecondsSinceEpoch}',
        'groupId': groupId,
        'senderId': 1,
        'sender': _demoSender(),
        'type': body['type'] ?? 'TEXT',
        'content': body['content'],
        if (body['metadata'] != null) 'metadata': body['metadata'],
        if (media != null) ...{
          if (media['url'] != null) 'mediaUrl': media['url'],
          if (media['type'] != null) 'mediaType': media['type'],
          if (media['mimeType'] != null) 'mediaMimeType': media['mimeType'],
          if (media['size'] != null) 'mediaSize': media['size'],
          if (media['duration'] != null) 'mediaDuration': media['duration'],
          if (media['waveformPeaks'] != null)
            'mediaWaveformPeaks': media['waveformPeaks'],
          if (media['linkPreview'] != null) 'linkPreview': media['linkPreview'],
        },
        if (body['replyToId'] != null) 'replyToId': body['replyToId'],
        if (body['replyToText'] != null) 'replyToText': body['replyToText'],
        if (body['replyToSenderName'] != null)
          'replyToSenderName': body['replyToSenderName'],
        'createdAt': now.toUtc().toIso8601String(),
      },
    };
  }

  /// The peer user id on the other side of a demo friendship, used to give
  /// the sent-direct-message envelope the same `receiverId` the real
  /// payload carries. Unknown ids fall back to Bella (the 101 peer).
  static int _friendIdFor(String friendshipId) {
    for (final f in friends()) {
      if (f['friendshipId'].toString() == friendshipId) {
        return (f['friend']['id'] as num).toInt();
      }
    }
    return 2;
  }

  // ── Helper: timestamps ───────────────────────────────────────────────
  static String _hoursAgo(int hours, [int addMinutes = 0]) {
    final now = DateTime.now();
    final t = now.subtract(Duration(hours: hours, minutes: addMinutes));
    return t.toUtc().toIso8601String();
  }

  static String _minutesAgo(int minutes) {
    final t = DateTime.now().subtract(Duration(minutes: minutes));
    return t.toUtc().toIso8601String();
  }

  static String _daysAgo(int days) {
    final t = DateTime.now().subtract(Duration(days: days));
    return t.toUtc().toIso8601String();
  }

  static String _daysFromNow(int days) {
    final t = DateTime.now().add(Duration(days: days));
    return t.toUtc().toIso8601String();
  }
}
