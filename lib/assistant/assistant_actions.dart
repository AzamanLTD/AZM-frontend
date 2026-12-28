// =============================================================================
// AZAMAN: ASSISTANT ACTIONS
//
// What the in-app assistant can say about the page it was opened on, and the
// places it can take a member. Plain Dart: no widgets, network or providers.
//
// Safety comes from the shape of the API:
//   * An action is only a place to open. It never submits, pays or cancels.
//   * Constructors are private, so every path is one written in this file.
//     Text and page addresses choose an entry; they never become a path.
//   * Ids, tokens and query values in an address are never put into the copy.
//   * Features that wait at launch, staff check-in tools, account deletion and
//     business management are not offered.
//
// The router redirect, the money lock and the server still decide what the
// member may see after the page opens.
// =============================================================================

import 'package:azaman/router/route_registry.dart';
import 'local_intent_index.dart';

/// A place the assistant may offer to open.
class AssistantAction {
  const AssistantAction._(this.label, this.path, this.description);

  bool get opensFuel => identical(this, _fuel);
  final String label;

  /// A fixed location in the app's own route table.
  final String path;
  final String description;
}

/// What the assistant knows about the page on screen.
class AssistantPage {
  AssistantPage._(this.title, this.guidance, List<AssistantAction> actions)
    : actions = List.unmodifiable(actions);

  final String title;
  final String guidance;

  /// Suggestions for this page, best first. Empty before sign-in and during
  /// set-up, where the assistant must not lead the member away.
  final List<AssistantAction> actions;
}

const _home = AssistantAction._(
  'Home',
  AzRoutes.shell,
  'Go back to the start of the app.',
);
const _marketplace = AssistantAction._(
  'Marketplace',
  AzRoutes.businessMarketHome,
  'Browse every kind of store.',
);
final _eat = AssistantAction._(
  'Eat',
  AzRoutes.businessMarket(category: 'FOOD_BEVERAGE'),
  'Find restaurants and food.',
);
final _shop = AssistantAction._(
  'Shop',
  AzRoutes.businessMarket(category: 'RETAIL'),
  'Browse shops and their products.',
);
final _stay = AssistantAction._(
  'Stay',
  AzRoutes.businessMarket(category: 'HOSPITALITY'),
  'Find hotels and places to stay.',
);
const _ride = AssistantAction._(
  'Ride',
  '/marketplace/transit',
  'Search departures by route and day.',
);
// Fuel has no category address: its entrance is on the marketplace page.
const _fuel = AssistantAction._(
  'Fuel stations',
  AzRoutes.businessMarketHome,
  'Find a fuel station in the directory.',
);
const _findBusiness = AssistantAction._(
  'Find a business',
  AzRoutes.businessSearch,
  'Search for a business, service or product.',
);
const _saved = AssistantAction._(
  'Saved businesses',
  AzRoutes.savedBusinesses,
  'See the businesses you bookmarked.',
);
const _cart = AssistantAction._(
  'Cart',
  AzRoutes.cart,
  'Review your items before you check out.',
);
const _orders = AssistantAction._(
  'Orders & bookings',
  AzRoutes.ordersBookings,
  'See your orders and what needs you.',
);
final _trips = AssistantAction._(
  'Your trips',
  AzRoutes.ordersBookingsTab('trips'),
  'See booked trips and boarding passes.',
);
final _reservations = AssistantAction._(
  'Your reservations',
  AzRoutes.ordersBookingsTab('reservations'),
  'See the tables and stays you booked.',
);
final _storeBills = AssistantAction._(
  'Bills from businesses',
  AzRoutes.ordersBookingsTab('bills'),
  'See bills and invoices from businesses.',
);
const _loyalty = AssistantAction._(
  'Loyalty cards',
  AzRoutes.loyaltyCards,
  'See your stamps and points.',
);
const _nearby = AssistantAction._(
  'Nearby stores',
  AzRoutes.nearby,
  'Check which stores are near you.',
);
const _nearbySettings = AssistantAction._(
  'Nearby settings',
  AzRoutes.nearbyPreferences,
  'Review discovery and nearby alerts.',
);
const _chats = AssistantAction._(
  'Chats',
  AzRoutes.friends,
  'Open your conversations and stories.',
);
const _storyCamera = AssistantAction._(
  'New story',
  AzRoutes.storyCamera,
  'Take or choose a photo or video. You review it before posting.',
);
const _closeFriends = AssistantAction._(
  'Close friends',
  AzRoutes.closeFriends,
  'Review your private story audience.',
);
const _work = AssistantAction._(
  'Work',
  AzRoutes.workerHub,
  'Open your workplace and the tools for your role.',
);
const _shifts = AssistantAction._(
  'My shifts',
  AzRoutes.workerShifts,
  'See your scheduled shifts.',
);
const _swaps = AssistantAction._(
  'Open shift swaps',
  AzRoutes.workerSwaps,
  'See shifts that need cover.',
);
const _team = AssistantAction._(
  'Team',
  AzRoutes.workerTeam,
  'See the people you work with.',
);
const _timeOff = AssistantAction._(
  'Time off',
  AzRoutes.workerTimeOff,
  'See your leave requests or start one.',
);
const _payslips = AssistantAction._(
  'Payslips',
  AzRoutes.workerPayroll,
  'See your payslips and deductions.',
);
const _feedback = AssistantAction._(
  'Work feedback',
  AzRoutes.workerFeedback,
  'Read feedback from your workplace.',
);
const _notifications = AssistantAction._(
  'Notifications',
  AzRoutes.notifications,
  'See your latest alerts.',
);
const _alertSettings = AssistantAction._(
  'Notification settings',
  AzRoutes.notificationPreferences,
  'Review alert types and quiet hours.',
);
const _settings = AssistantAction._(
  'Settings',
  AzRoutes.settings,
  'Find theme, security, help and other settings.',
);
const _profile = AssistantAction._(
  'Profile',
  AzRoutes.profile,
  'See your photo, name and Azaman ID.',
);
const _accountActivity = AssistantAction._(
  'Account activity',
  AzRoutes.accountActivity,
  'Review sign-ins and security events.',
);
const _transactions = AssistantAction._(
  'Transactions',
  AzRoutes.transactions,
  'See money in, money out and pending payments.',
);
const _spending = AssistantAction._(
  'Spending',
  AzRoutes.spendingInsights,
  'See where your money went.',
);
const _paymentRecords = AssistantAction._(
  'Payment records',
  AzRoutes.paymentRequests,
  'See payment requests and records.',
);
const _search = AssistantAction._(
  'Search Azaman',
  AzRoutes.universalSearch,
  'Search app pages and your loaded activity.',
);

/// Words that lead to each action, separated by `|`: lower case, without
/// punctuation. A leading `=` means the phrase must be the whole request,
/// because the word is too common to look for inside a sentence.
final Map<AssistantAction, String> _phrases = {
  _home: '=home|home page|home screen|go home|take me home',
  _marketplace: 'marketplace|=market|=stores|browse stores',
  _eat:
      '=eat|food|restaurant|restaurants|hungry|breakfast|lunch|dinner|coffee|'
      'order food|something to eat|places to eat|book a table',
  _shop: 'shop|shops|shopping|clothes|shoes|groceries|buy something',
  _stay:
      '=stay|hotel|hotels|guest house|accommodation|place to stay|'
      'places to stay|book a room|book a hotel',
  _ride:
      '=ride|bus|buses|coach|bus ticket|departures|transport|book a ride|'
      'find a ride|book a trip|plan a trip',
  _fuel: 'fuel|petrol|diesel|fuel station|gas station|filling station',
  _findBusiness: 'find a business|search businesses|find a store|search stores',
  _saved:
      'saved businesses|saved stores|saved shops|saved restaurants|'
      'saved hotels|bookmarks|favourites|favorites|wishlist',
  _cart: 'cart|shopping cart|basket|my bag|checkout',
  _orders:
      '=order|orders|my order|food order|shop order|track order|'
      'track my order|booking|bookings',
  _trips:
      '=trip|trips|my trip|my ride|my bus|my ticket|my bus ticket|'
      'boarding pass|booking|bookings',
  _reservations:
      'reservation|reservations|my stay|my stays|my hotel|hotel booking|'
      'my hotel booking|my room|my table|check in qr|booking|bookings',
  _storeBills:
      '=bill|=bills|my bill|my bills|invoice|invoices|restaurant bill|'
      'hotel bill|shop bill',
  _loyalty: 'loyalty|loyalty card|loyalty cards|stamps|my points',
  _nearby: 'nearby|near me|stores near me|nearby stores',
  _nearbySettings:
      'nearby settings|nearby preferences|nearby notifications|'
      'nearby alerts|store discovery',
  _chats:
      'chat|chats|message|messages|inbox|conversations|friends|contacts|'
      'stories',
  _storyCamera:
      '=story|new story|post a story|add a story|create a story|'
      'make a story|share a story|story camera',
  _closeFriends:
      'close friends|story audience|who sees my story|'
      'who sees my stories|who can see my story|who can see my stories',
  _work:
      '=work|work mode|my work|my job|workplace|clock in|clock out|'
      'work tools|work chat',
  _shifts: 'shift|shifts|my shifts|work schedule|rota',
  _swaps:
      'swap shift|swap shifts|swap my shift|shift swap|shift swaps|'
      'cover a shift|open shifts|extra shift|extra shifts',
  _team:
      '=team|my team|work team|colleague|colleagues|teammates|'
      'who is on duty',
  _timeOff: 'time off|annual leave|sick leave|leave request|day off|days off',
  _payslips: 'payslip|payslips|payroll|wages|salary|my pay',
  _feedback: '=feedback|work feedback|my feedback',
  _notifications: 'notification|notifications|alerts',
  _alertSettings:
      'notification settings|notification preferences|alert settings|'
      'quiet hours|mute notifications|turn off notifications',
  _settings:
      '=help|settings|theme|dark mode|light mode|security|language|'
      'change password|change my password|change pin|change my pin|'
      'money lock|display currency|help and faq|contact support|'
      'customer support',
  _profile: 'profile|azaman id|my name|my photo|profile photo|profile picture',
  _accountActivity:
      'account activity|sign ins|login history|recent logins|security events',
  _transactions: 'transaction|transactions|payment history|money in|money out',
  _spending:
      'spending|my spending|spending insights|where my money went|'
      'where did my money go|how much did i spend|how much i spent',
  _paymentRecords:
      'payment record|payment records|payment request|payment requests|'
      'record a payment',
  _search: '=search|search the app|search azaman|find a page',
};

/// A web address, an app link or a typed path, none of which the assistant
/// follows.
final RegExp _addressLike = RegExp(
  r'[a-z][a-z0-9+.-]*:/|\bjavascript:|\bwww\.|(^|\s)/\w',
  caseSensitive: false,
);
final RegExp _leadIn = RegExp(
  r'^(please )?(can you )?(open|show me|show|go to|take me to)( the| my)? ',
);
const int _maxRequestLength = 500;

/// The one place [text] asks for, or null when it names none.
///
/// The phrase with the most words wins, then the longest, so "close friends"
/// is not read as "friends". When phrases tie, [page] settles it: "bookings"
/// means trips on a Ride page. Nothing is matched on a page that offers no
/// actions, which is every page before sign-in is finished.
AssistantAction? matchAssistantAction(String text, AssistantPage page) {
  if (page.actions.isEmpty ||
      text.length > _maxRequestLength ||
      _addressLike.hasMatch(text)) {
    return null;
  }
  final request = text
      .toLowerCase()
      .replaceAll(RegExp("['\u2019]"), '')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
  if (request.isEmpty) return null;
  final subject = request.replaceFirst(_leadIn, '');
  final padded = ' $request ';

  AssistantAction? best;
  var bestWords = 0;
  var bestLength = 0;
  var bestRank = 0;
  for (final entry in _phrases.entries) {
    final position = page.actions.indexOf(entry.key);
    final rank = position < 0 ? page.actions.length : position;
    for (final raw in entry.value.split('|')) {
      final exact = raw.startsWith('=');
      final phrase = exact ? raw.substring(1) : raw;
      if (exact ? subject != phrase : !padded.contains(' $phrase ')) continue;
      final words = phrase.split(' ').length;
      final better =
          words > bestWords ||
          (words == bestWords &&
              (phrase.length > bestLength ||
                  (phrase.length == bestLength && rank < bestRank)));
      if (better) {
        best = entry.key;
        bestWords = words;
        bestLength = phrase.length;
        bestRank = rank;
      }
    }
  }
  if (best == _nearby) return _intentIndex.suggest(subject) ?? best;
  return best ?? _intentIndex.suggest(subject);
}

/// Guidance for the page at [path], a location such as `/bookings?tab=trips`.
///
/// An address this app does not own gets the general page. The result never
/// contains any part of [path].
AssistantPage assistantPageFor(String path) {
  final uri = Uri.tryParse(path);
  if (uri == null || uri.hasScheme || uri.hasAuthority) return _general();
  // The raw path and query are compared as they are: decoding would throw on
  // a badly encoded link.
  final parts = uri.path.split('/').where((s) => s.isNotEmpty).toList();
  final query = uri.query.toUpperCase().split('&');
  final page = _pageFor(parts, query);

  // Do not offer to open the page the member is already on.
  final here = '/${parts.join('/')}${uri.hasQuery ? '?${uri.query}' : ''}';
  return AssistantPage._(page.title, page.guidance, [
    for (final action in page.actions)
      if (action.path != here || action.opensFuel) action,
  ]);
}

AssistantPage _general() => AssistantPage._(
  'Azaman',
  'Tell me where you want to go, such as your orders, chats or work.',
  [_marketplace, _orders, _chats, _work, _settings],
);

AssistantPage _setup(String title, String guidance) =>
    AssistantPage._(title, guidance, const []);

AssistantPage _pageFor(List<String> parts, List<String> query) {
  final first = parts.isEmpty ? '' : parts[0];
  final second = parts.length > 1 ? parts[1] : '';
  final third = parts.length > 2 ? parts[2] : '';

  switch (first) {
    case 'fuel-directory':
      return AssistantPage._(
        'Fuel stations',
        'Search by town or choose nearby stations. Check the address and opening hours before you travel.',
        [_marketplace, _nearby, _home],
      );
    // â”€â”€ Before the app itself â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    case '':
    case 'intro':
    case 'welcome':
    case 'login':
      return _setup(
        'Welcome',
        'Sign in or create your account to continue. Never share your PIN, '
            'password or one-time code with anyone.',
      );
    case 'onboarding':
      return _setup(
        'Set up your account',
        'Follow the steps on this page to finish setting up.',
      );
    case 'support':
      return AssistantPage._(
        'Write to Azaman',
        'Say what happened and which part of Azaman it is about. Answers come '
            'back to this page. Never share your PIN, password or one-time '
            'code, not even with us.',
        [_orders, _paymentRecords, _settings],
      );
    case 'reset-password':
      return _setup(
        'Reset your password',
        'Ask for a link or a code on this page, then choose a new password. '
            'Never share the link or the code with anyone.',
      );
    case 'reset-pin':
      return _setup(
        'Choose a new PIN',
        'Choose four digits on this page yourself. Never share your PIN or the '
            'link from the email with anyone, and do not type them into this '
            'chat.',
      );
    case 'verify-phone':
      return _setup(
        'Verify your phone',
        'Enter your code on this page yourself. Never share it with anyone, '
            'and do not type it into this chat.',
      );
    case 'force-update':
      return _setup(
        'Update Azaman',
        'This version is too old to continue. Update the app, then open it '
            'again.',
      );
    // A shared request opens without signing in, so it leads nowhere else.
    case 'request':
      return _setup(
        'Payment request',
        'Check who is asking, the amount and the reason before you act on '
            'this request.',
      );

    // A shared Azaman ID or name, and a code on a table.
    case 'id':
    case 'user':
      return AssistantPage._(
        'Shared profile',
        'Check that this is the person you know before you add them.',
        [_chats, _marketplace],
      );
    case 't':
    case 'table':
      return AssistantPage._(
        'Your table',
        'Opens the menu and the bill of the table whose code you scanned.',
        [_eat, _orders],
      );

    case 'home':
      return AssistantPage._(
        'Home',
        'Start here for stores, chats, bookings and work.',
        [_marketplace, _orders, _chats, _work, _notifications],
      );
    case 'search':
      return AssistantPage._(
        'Search',
        'Search finds app pages and your loaded activity. To look for a '
            'store, use Find a business.',
        [_findBusiness, _marketplace, _transactions],
      );

    // â”€â”€ Marketplace â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    case 'business-market':
      return _marketPage(second, third, query);
    case 'marketplace':
      return _bookingPage(second, third, query);
    case 'ride':
      return AssistantPage._(
        'Shared departure',
        'Check the route, date and time of this departure before you choose '
            'a seat.',
        [_ride, _trips, _chats],
      );
    case 'stays':
      return AssistantPage._(
        'Your stay',
        'See your room, dates, cost and check-in QR here. Show the QR at the '
            'front desk when you arrive.',
        [_reservations, _storeBills, _stay],
      );
    case 'business':
      return _businessPage(second, third);
    case 'biz':
      return second == 'cart'
          ? AssistantPage._(
              'Cart',
              'Check the items, notes and cedi total before you order. An '
                  'item without a confirmed price cannot be ordered yet.',
              [_marketplace, _orders, _saved],
            )
          : AssistantPage._(
              'Saved businesses',
              'Businesses you bookmark are kept here. Open one to see its '
                  'store page.',
              [_marketplace, _findBusiness, _nearby],
            );
    case 'storefront':
      return second == 'staking'
          ? AssistantPage._(
              'Store staking',
              'Read the terms on this page before you decide anything.',
              [_transactions, _marketplace],
            )
          : _storePage();
    case 'discover':
      return AssistantPage._(
        'Discover stores',
        'Browse storefronts here, or choose what you need: Eat, Shop, Stay, '
            'Ride or Fuel.',
        [_eat, _shop, _stay, _ride, _fuel],
      );
    case 'nearby':
      return second == 'preferences'
          ? AssistantPage._(
              'Nearby settings',
              'Choose whether Azaman may look for stores near you. Discovery '
                  'and nearby notifications are separate choices.',
              [_nearby, _alertSettings, _settings],
            )
          : AssistantPage._(
              'Nearby stores',
              'Check which stores are near you. Bluetooth must be on and '
                  'discovery allowed.',
              [_nearbySettings, _marketplace, _findBusiness],
            );
    case 'loyalty-cards':
    case 'wallet-pass':
      return AssistantPage._(
        'Loyalty cards',
        'See your stamps, points and passes here. Redeem a reward only when '
            'you are ready to use it at the business.',
        [_loyalty, _marketplace, _orders],
      );

    // â”€â”€ Orders and bookings â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    case 'bookings':
      return _hubPage(query);
    case 'my-orders':
      return _hubPage(const []);
    case 'orders':
      return AssistantPage._(
        'Order tracking',
        'Follow this order here. Confirm that you received it only after you '
            'have it.',
        [_orders, _chats, _notifications],
      );
    case 'pay-outside':
      return AssistantPage._(
        'Paying a shop',
        'Pay the shop yourself with the details shown here, then send the '
            'message or receipt you got. The shop confirms it.',
        [_storeBills, _orders, _chats],
      );
    case 'shopping-code':
      return AssistantPage._(
        'My shopping code',
        'Show this code at the till. What the cashier rings up then appears '
            'here, and the receipt stays on this phone. Nothing is paid with '
            'the code.',
        [_storeBills, _notifications],
      );
    case 'till-basket':
      return AssistantPage._(
        'Your basket',
        'What the cashier is ringing up for you now. If this is not your '
            'shopping, tap Not mine and the shop no longer sees you.',
        [_storeBills, _notifications],
      );
    case 'till-receipt' || 'r':
      return AssistantPage._(
        'Receipt',
        'What you bought, what it came to and how it was paid. Share sends it '
            'as a picture.',
        [_storeBills, _chats],
      );
    case 'business-people':
      return AssistantPage._(
        'People',
        'Choose somebody to see their job and what they can do. Every change '
            'is said in words before it is made, and the person is told.',
        [_work, _notifications],
      );
    case 'business-shifts':
      return AssistantPage._(
        'Shifts',
        'Choose a day to see who works. Plan a shift for one person or '
            'several, or plan an empty week like the one before. The people '
            'are told.',
        [_work, _notifications],
      );
    case 'business-sales':
      return AssistantPage._(
        'Sales',
        'What came in on a day or in seven, beside the same time a week '
            'before. Tap a bar to see that hour. Below stands what was sold '
            'and how it was paid.',
        [_work, _notifications],
      );
    case 'business-money':
      return AssistantPage._(
        'Money',
        'One month of what was written down here: takings, expenses and what '
            'is left. Azaman does not hold this money. Write down an expense '
            'with a picture of its paper. A restock and money given back are '
            'written down by themselves.',
        [_work, _notifications],
      );
    case 'business-wages':
      return AssistantPage._(
        'Wages',
        'What each person earned in a month, and who is paid. Tap a name to '
            'see how it was worked out. Working the month out and saying it '
            'was paid are done on the website, under Payroll.',
        [_work, _notifications],
      );
    case 'business-guests':
      return AssistantPage._(
        'Guest book',
        'The people who have had a bill here. Find somebody by name or Azaman '
            'ID, and tap them to copy the ID.',
        [_work, _notifications],
      );
    case 'business-visitors':
      return AssistantPage._(
        'Visitors',
        'How many times your page was opened in 7, 30 or 90 days, what people '
            'did there, and how they found it.',
        [_work, _notifications],
      );
    case 'business-stock':
      return AssistantPage._(
        'Stock',
        'What runs low, what is on its way, and counting the shelves. Tap '
            'something that runs low to order more. When an order comes, open '
            'it and say so: it goes on the shelf.',
        [_work, _notifications],
      );
    case 'business-delivery':
      return AssistantPage._(
        'Pickup and delivery',
        'Choose how customers can get their orders, then tap Save changes. '
            'For delivery, choose your own rider or list a primary and backup '
            'service. Staff arrange each trip and confirm the fee before switching.',
        [_work, _notifications],
      );
    case 'business-fuel':
      return AssistantPage._(
        'Fuel and prices',
        'What each station has now. Tap Have it or Finished; drivers see the '
            'answer with its age. Tap a price to change it, at one station or '
            'at all of them. If nothing changed, say that all of it is still '
            'right.',
        [_work, _notifications],
      );
    case 'business-invoices':
      return AssistantPage._(
        'Invoices',
        'Who still has to pay and by when. New invoice asks who it is for, '
            'what it is for and when they should pay; you look at it before it '
            'is sent. Open one to remind them, or to say that they paid.',
        [_work, _notifications],
      );
    case 'business-chats':
      return AssistantPage._(
        'Customer chats',
        'Customers who wait for an answer stand first. Everybody here who may '
            'answer sees the same chats, and one answer settles it for all.',
        [_work, _notifications],
      );
    case 'business-vehicles':
      return AssistantPage._(
        'Vehicles',
        'Choose a vehicle to see its next trips, its papers and its repairs, '
            'to correct it or to take it off the road.',
        [_work, _notifications],
      );
    case 'business-trips':
      return AssistantPage._(
        'Trips',
        'Choose a trip to sell a ticket, to see its passengers or to change '
            'its time, its vehicle or its crew. Seats nobody paid yet stand '
            'on top.',
        [_work, _notifications],
      );
    case 'business-rooms':
      return AssistantPage._(
        'Rooms',
        'Choose a room to correct it, to change its pictures or to close it '
            'for some days. Prices has the weekend price, the day price and '
            'special nights.',
        [_work, _notifications],
      );
    case 'business-place':
      return AssistantPage._(
        'Your place',
        'Where you are, when you are open, your pictures and your papers. One '
            'switch closes you for now. Tap a branch for its hours, its place '
            'on the map and its tables.',
        [_work, _notifications],
      );
    case 'business-service':
      return AssistantPage._(
        'Tables and kitchen',
        'Tap a table to serve it, add dishes or take the bill. Kitchen has the '
            'orders to cook, Bookings has who is coming and who is waiting at '
            'the door.',
        [_work, _notifications],
      );
    case 'business-request':
      return AssistantPage._(
        'Request',
        'Accept it, decline it with a reason, or offer other dates. The guest '
            'is told at once.',
        [_work, _notifications],
      );
    case 'business-orders':
      return AssistantPage._(
        'Store orders',
        'What a customer says is wrong stands first. The big button takes an '
            'order to its next step. Tap an order to see everything in it, to '
            'take a step back or to cancel it.',
        [_work, _notifications],
      );
    case 'business-news':
      return AssistantPage._(
        'News',
        'What you tell the people who follow you. Tap Write news, see how it '
            'looks, then send it. Only a few can go out in a week, and people '
            'can stop the news of one shop and still follow it. Show a picture '
            'for a day puts one among their stories for 24 hours.',
        [_work, _notifications],
      );
    case 'business-page':
      return AssistantPage._(
        'Your page',
        'Your own page as customers see it. Tap it to fill the screen. Under '
            'it, choose a look, a colour, the words at the top and what '
            'stands first. Customers see nothing new until you tap Put it '
            'live. The pieces of the page and their order are made on the '
            'computer.',
        [_work, _notifications],
      );
    case 'business-reviews':
      return AssistantPage._(
        'Reviews',
        'What customers said, those nobody answered first. Answer writes '
            'under the review, where everybody reads it. Tap a number of '
            'stars to see only those.',
        [_work, _notifications],
      );
    case 'business-goods':
      return AssistantPage._(
        'What we sell',
        'Search for something, tap its price to change the price, or switch it '
            'off when it is sold out. Tap its name to change anything else.',
        [_work, _notifications],
      );
    case 'payments-to-check':
      return AssistantPage._(
        'Payments to check',
        'Look in your own account first, then say whether the money came. The '
            'customer is told what you answer.',
        [_work, _notifications],
      );
    case 'dispute':
      return AssistantPage._(
        'Dispute',
        'See what the dispute is about, what is held and what was decided. '
            'Write to Azaman from here if you have more to show.',
        [_notifications, _orders, _settings],
      );

    // â”€â”€ Work â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    case 'worker':
      return _workPage(second);
    case 'presence':
      return AssistantPage._(
        'Workplace check',
        'This check is for staff at the workplace. If it does not accept '
            'you, ask your manager to check your staff record.',
        [_work, _shifts],
      );

    // â”€â”€ Chat and stories â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    case 'friends':
    case 'messages':
      return AssistantPage._(
        'Chats',
        'Switch between Personal and Work conversations here. Stories are at '
            'the top.',
        [_storyCamera, _closeFriends, _work],
      );
    case 'chat':
      return AssistantPage._(
        'Search messages',
        'Type a word you remember to find the message.',
        [_chats, _notifications],
      );
    case 'story-camera':
      return AssistantPage._(
        'New story',
        'Take a photo, record up to two minutes of video, or choose from '
            'your library. You review it before it is posted.',
        [_closeFriends, _chats],
      );
    case 'story-editor':
    case 'story-create':
      return AssistantPage._(
        'Edit your story',
        'Check your story before you post it. If you leave now, your edits '
            'are lost. Keep this page open until posting is confirmed.',
        [_closeFriends, _chats],
      );
    case 'story-analytics':
      return AssistantPage._(
        'Story results',
        'See how a business story performed.',
        [_storyCamera, _chats],
      );
    case 'close-friends':
      return AssistantPage._(
        'Close friends',
        'The people on this list are your private story audience. Search to '
            'add a friend.',
        [_storyCamera, _chats],
      );

    // â”€â”€ Settings and account â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    case 'settings':
      return AssistantPage._(
        'Settings',
        'Use Search settings to find theme, security, help and more. '
            'Never type your PIN or password into this chat.',
        [_profile, _alertSettings, _nearbySettings, _accountActivity],
      );
    case 'profile':
      return AssistantPage._(
        'Profile',
        'Update your photo, name and bio here. Your Azaman ID card is here '
            'too.',
        [_orders, _settings],
      );
    case 'account':
      return second == 'delete'
          ? AssistantPage._(
              'Close your account',
              'Read this page carefully before you continue. I cannot close '
                  'an account for you.',
              [_settings, _transactions, _orders],
            )
          : AssistantPage._(
              'Account activity',
              'Look for sign-ins or changes you do not recognise. If you see '
                  'one, open Security in Settings.',
              [_settings, _notifications],
            );
    case 'notifications':
      return AssistantPage._(
        'Notifications',
        'See your latest alerts here. You can choose which ones you get in '
            'Notification settings.',
        [_alertSettings, _orders, _chats],
      );
    case 'notification-preferences':
      return AssistantPage._(
        'Notification settings',
        'Choose which alerts reach you and how. Quiet hours mute alerts that '
            'are not critical.',
        [_notifications, _nearbySettings, _settings],
      );
    case 'contacts':
      return AssistantPage._(
        'Contacts',
        'See who from your phone book is on Azaman, add them, or invite the '
            'others.',
        [_chats, _profile],
      );
    case 'referral':
      return AssistantPage._(
        'Refer friends',
        'Find your referral code here and share it with people you know.',
        [_chats, _profile],
      );

    // â”€â”€ Money â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    case 'transactions':
      return AssistantPage._(
        'Transactions',
        'Search by name, shop or reference number. Payments still waiting '
            'for confirmation are listed as pending.',
        [_spending, _orders, _paymentRecords],
      );
    case 'spending-insights':
      return AssistantPage._(
        'Spending',
        'See what you spent this month and where it went. Only activity that '
            'has loaded is counted.',
        [_transactions, _orders],
      );
    case 'payment-requests':
      return AssistantPage._(
        'Payment records',
        'See payment requests and their status. Check the person and the '
            'amount before you act on one.',
        [_transactions, _spending, _chats],
      );
    case 'send':
    case 'receive':
    case 'deposit':
    case 'withdraw':
    case 'convert':
    case 'card-transfer':
      return AssistantPage._(
        'Money',
        'Check the person, the account and the cedi amount yourself. I '
            'cannot move money or approve a payment for you.',
        [_transactions, _paymentRecords, _settings],
      );
    case 'savings':
    case 'round-up':
    case 'vault':
      return AssistantPage._(
        'Savings',
        'Review your savings and any terms on this page. I cannot move money '
            'for you.',
        [_transactions, _spending],
      );
    case 'susu':
      // An invite also opens without signing in.
      return second == 'invite'
          ? _setup(
              'Susu invite',
              'Check who invited you, the contribution and the rules before '
                  'you join a group.',
            )
          : _susuPage();
    case 'proof-of-residency':
      return _susuPage();
    case 'bills':
      return AssistantPage._(
        'Bills',
        'Choose a bill type to begin. Check the account number and the name '
            'before you confirm anything.',
        [_transactions, _storeBills],
      );
    case 'coming-soon':
      return AssistantPage._(
        'Coming soon',
        'This feature is not open yet. You can ask to be told when it opens.',
        [_home, _marketplace, _orders],
      );
  }
  return _general();
}

AssistantPage _susuPage() => AssistantPage._(
  'Susu',
  'Check the group, the contribution and the payout order before you agree '
      'to anything.',
  [_chats, _transactions],
);

AssistantPage _storePage() => AssistantPage._(
  'Store',
  'Look through what this business offers. Check the price and terms before '
      'you order or book.',
  [_cart, _saved, _orders, _marketplace],
);

AssistantPage _ridePage() => AssistantPage._(
  'Ride',
  'Choose where you leave from, where you are going and the day. Then pick a '
      'departure and a seat.',
  [_trips, _marketplace],
);

AssistantPage _staffPage(String title) => AssistantPage._(
  title,
  'This page is for the business and its staff. What you can do here depends '
  'on your role.',
  [_work, _chats],
);

AssistantPage _marketPage(String second, String third, List<String> query) {
  switch (second) {
    case 'orders':
      return _hubPage(const []);
    case 'invoices':
      return _hubPage(const ['TAB=BILLS']);
    case 'dashboard':
      return _staffPage('Business');
    case 'dine-in':
      return AssistantPage._(
        'Your table',
        'See what is on your tab here. Check the items and the total before '
            'you pay.',
        [_storeBills, _reservations, _eat],
      );
  }
  switch (third) {
    case 'transit':
      return _ridePage();
    case 'hotel-booking':
      return AssistantPage._(
        'Book a stay',
        'Choose your dates and room. Check the terms and the total before '
            'you book.',
        [_reservations, _stay],
      );
    case 'stories':
      return AssistantPage._(
        'Business stories',
        'Watch what this business has shared. Open its store page to order '
            'or book.',
        [_marketplace, _saved],
      );
  }
  if (second.isNotEmpty && second != 'mix') return _general();

  if (query.contains('CATEGORY=FOOD_BEVERAGE')) {
    return AssistantPage._(
      'Eat',
      'Pick a restaurant, then choose dishes or book a table. Tell the '
          'kitchen about allergies in the order notes.',
      [_cart, _orders, _reservations, _saved],
    );
  }
  if (query.contains('CATEGORY=RETAIL')) {
    return AssistantPage._(
      'Shop',
      'Open a shop to see its products. Check the option, the price and '
          'pickup or delivery before you order.',
      [_cart, _orders, _saved],
    );
  }
  // Older links use the retired category name for hotels.
  if (query.contains('CATEGORY=HOSPITALITY') ||
      query.contains('CATEGORY=REAL_ESTATE')) {
    return AssistantPage._(
      'Stay',
      'Open a hotel to see its rooms and choose dates. Read the terms before '
          'you book.',
      [_reservations, _saved, _nearby],
    );
  }
  if (query.contains('CATEGORY=LOGISTICS')) {
    return AssistantPage._(
      'Ride',
      'Choose an operator, or search every departure by route and day.',
      [_ride, _trips],
    );
  }
  if (query.contains('CATEGORY=FUEL')) {
    return AssistantPage._(
      'Fuel',
      'Find a station and get directions. Fuel purchases are not open in the '
          'app yet.',
      [_nearby, _marketplace],
    );
  }
  return AssistantPage._(
    'Marketplace',
    'Choose Eat, Shop, Stay, Ride or Fuel, or search for a business by name. '
        'Fuel helps you find a station; you cannot buy fuel in the app yet.',
    [_eat, _shop, _stay, _ride, _findBusiness, _cart, _orders],
  );
}

AssistantPage _bookingPage(String second, String third, List<String> query) {
  switch (second) {
    case '':
      return _marketPage('', '', query);
    case 'booking':
      return AssistantPage._(
        'Check-in QR',
        'Show this QR at the front desk when you arrive. Do not share it '
            'with anyone else.',
        [_reservations, _storeBills],
      );
    case 'business':
      return _staffPage(third == 'trips' ? 'Crew trips' : 'Check-in');
    case 'transit':
      if (third.isEmpty) return _ridePage();
      if (third == 'my-trips') return _hubPage(const ['TAB=TRIPS']);
      if (third == 'boarding') {
        return AssistantPage._(
          'Boarding pass',
          'Show this pass to the crew when you board. Do not share it with '
              'anyone else.',
          [_trips, _ride],
        );
      }
      return AssistantPage._(
        'Choose a seat',
        'Pick a free seat, then check the passenger details, route and fare '
            'before you book.',
        [_trips, _ride],
      );
  }
  return _general();
}

AssistantPage _businessPage(String second, String third) {
  switch (second) {
    case '':
      return _general();
    case 'search':
      return AssistantPage._(
        'Find a business',
        'Search for a business, service or product.',
        [_marketplace, _saved, _nearby],
      );
    case 'register':
      return AssistantPage._(
        'Register a business',
        'Enter your business details, and check them before you submit.',
        [_profile, _settings],
      );
    case 'notifications':
      return _staffPage('Business alerts');
  }
  return third == 'products'
      ? AssistantPage._(
          'Products',
          'Open a product to see its details and price before you add it to '
              'your cart.',
          [_cart, _saved, _orders],
        )
      : _storePage();
}

AssistantPage _hubPage(List<String> query) {
  if (query.contains('TAB=TRIPS')) {
    return AssistantPage._(
      'Your trips',
      'Find your booked trips and boarding passes here. Read what happens to '
          'your money before you cancel.',
      [_ride, _orders, _reservations],
    );
  }
  if (query.contains('TAB=RESERVATIONS') || query.contains('TAB=STAYS')) {
    return AssistantPage._(
      'Your reservations',
      'Tables and stays you booked are here. Read the terms before you '
          'cancel one.',
      [_stay, _eat, _orders],
    );
  }
  if (query.contains('TAB=BILLS') || query.contains('TAB=INVOICES')) {
    return AssistantPage._(
      'Bills from businesses',
      'Open a bill to check who sent it, the items and the amount before you '
          'pay.',
      [_orders, _transactions],
    );
  }
  return AssistantPage._(
    'Orders & bookings',
    'Look for Needs you to see what is waiting on you. Open an order to see '
        'its status.',
    [_trips, _reservations, _storeBills, _marketplace],
  );
}

AssistantPage _workPage(String second) {
  switch (second) {
    case 'shifts':
      return AssistantPage._(
        'My shifts',
        'See when you work next. If you cannot make a shift, use Find cover '
            'to ask your colleagues.',
        [_swaps, _timeOff, _team, _work],
      );
    case 'swaps':
      return AssistantPage._(
        'Open shift swaps',
        'You can offer to cover an open shift. It is yours only after a '
            'manager approves.',
        [_shifts, _team, _work],
      );
    case 'team':
      return AssistantPage._(
        'Team',
        'See your colleagues and who is on duty now.',
        [_shifts, _swaps, _work],
      );
    case 'time-off':
      return AssistantPage._(
        'Time off',
        'Choose your days and the type of leave. Check My Requests for the '
            'answer.',
        [_shifts, _swaps, _work],
      );
    case 'payroll':
      return AssistantPage._(
        'Payslips',
        'See your pay and deductions in cedis. If an amount is unavailable, '
            'ask your manager.',
        [_shifts, _work],
      );
    case 'ewa':
      return AssistantPage._(
        'Earned wages',
        'See what you have earned before payday. Check the fee before you ask '
            'for any of it early.',
        [_payslips, _shifts, _work],
      );
    case 'feedback':
      return AssistantPage._(
        'Work feedback',
        'Read the feedback from your workplace here.',
        [_team, _shifts, _work],
      );
  }
  return AssistantPage._(
    'Work',
    'Clock in on Today. The next tab follows your role: Floor or Kitchen for '
        'Eat, Till or Stock for Shop, Front desk or Rooms for Stay, Trips '
        'for Ride and Station for Fuel. If a tool is missing, ask your '
        'manager.',
    [_shifts, _swaps, _team, _timeOff, _payslips, _feedback],
  );
}

/// A request can prefill only advertised towns. A bare pair must match both.
/// Nothing the user typed becomes a URL or an argument to the places lookup.
final _tripRequest = RegExp(
  r'^(?:(?:.+? )?from |(?:(?:find|show)(?: me)? )?(?:a |the )?(?:next |nearest )?(?:bus|buses|coach|bus ticket|ride) (?=to ))?(.+? )?to (.+?)(?: (?:today|tomorrow))?\??$',
  caseSensitive: false,
);

bool wantsRidePair(String text, AssistantAction? action) {
  if (action != null && action != _ride) return false;
  if (text.length > 180 || _addressLike.hasMatch(text)) return false;
  final normalized = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (action == null &&
      !RegExp(
        r'^[a-zA-Z-]+(?: [a-zA-Z-]+)? to [a-zA-Z-]+(?: [a-zA-Z-]+)?$',
      ).hasMatch(normalized)) {
    return false;
  }
  return _tripRequest.hasMatch(normalized);
}

AssistantAction? rideFromPlaces(String text, Iterable<String> places) {
  final pair = _tripRequest.firstMatch(
    text.trim().replaceAll(RegExp(r'\s+'), ' '),
  );
  if (pair == null) return null;
  final names = {
    for (final town in places) town.trim().toLowerCase(): town.trim(),
  };
  final from = names[pair[1]?.trim().toLowerCase()];
  final to = names[pair[2]!.trim().toLowerCase()];
  if (to == null || from == to || (pair[1] != null && from == null)) {
    return null;
  }
  if (from == null &&
      !RegExp(
        r'\b(bus|buses|ride|coach)\b',
        caseSensitive: false,
      ).hasMatch(text)) {
    return null;
  }
  return AssistantAction._(
    'Ride',
    Uri(
      path: _ride.path,
      queryParameters: {if (from != null) 'from': from, 'to': to},
    ).toString(),
    'Search departures ${from == null ? "" : "from $from "}to $to. Choose the day in Ride.',
  );
}

// Ambiguity is preferable to steering someone to an unrelated screen.
// Restrict inferred destinations to discovery and personal scheduling.
final _intentIndex = LocalIntentIndex<AssistantAction>({
  _eat: [
    'grab a bite',
    'something tasty',
    'place for supper',
    'get a meal',
    'eat out tonight',
    'meal nearby',
    'local cuisine',
  ],
  _shop: [
    'buy supplies',
    'browse goods',
    'retail items',
    'get toiletries',
    'buy household items',
    'purchase supplies',
  ],
  _stay: [
    'place to sleep',
    'spend the night',
    'somewhere overnight',
    'room for tonight',
    'overnight lodging',
    'overnight accommodation',
  ],
  _ride: [
    'travel by road',
    'catch a coach',
    'intercity travel',
    'bus station schedule',
    'travel tomorrow',
    'public transport',
  ],
  _fuel: [
    'fill my tank',
    'fill up the car',
    'refuel',
    'gasoline',
    'top up my tank',
    'refill the car',
  ],
  _shifts: [
    'when am i working',
    'what time do i start',
    'working hours',
    'next duty',
    'duty roster',
    'roster',
  ],
  _timeOff: [
    'request vacation',
    'ask for leave',
    'book a holiday',
    'vacation days',
  ],
  _chats: [
    'talk to friends',
    'my inbox',
    'talk to someone',
    'text conversations',
    'chat history',
  ],
});

/// The Work shell supplies a tab label, never a staff name, business, task or
/// room identifier. Unknown labels fall back to general workplace guidance.
AssistantPage workAssistantPage(String? station) {
  final copy = switch (station) {
    'Rooms' =>
      'Open your assigned room and check each item. Review the note and any photo before you mark it done. Wait for confirmation before leaving the room.',
    'Front desk' =>
      'Open an arrival to check its status. Confirm a pending booking before check-in. Use the front desk for guest checks.',
    'Floor' =>
      'Open the table first. Check whether a colleague has taken it before claiming it or adding another order.',
    'Kitchen' =>
      'Open a ticket to review the items. Mark food ready only when it is ready for collection.',
    'Till' =>
      'Find an item or scan its barcode. Review the quantity and cash received before confirming the sale.',
    'Stock' =>
      'Choose the product and check the latest count before making a correction. Refresh if another sale changed the count.',
    'Pickups' =>
      'Open the order and check the collection details before handing it over.',
    'Trips' =>
      'Open the correct departure and check the passenger list. Confirm the ticket before boarding.',
    'Seats' =>
      'Choose a departure and check the seats again before collecting cash.',
    'Vehicles' => 'Select a vehicle to check its details against the trip.',
    'Station' =>
      'Choose a station to check the address, directions, regular hours and any special hours.',
    'Today' =>
      'Check the selected workplace and your scheduled shift before clocking in.',
    'Team' =>
      'Check who is on duty or open your team tools to coordinate cover.',
    'Me' =>
      'Open your personal work tools to check shifts or request time off.',
    _ => null,
  };
  if (copy == null) return _workPage('');
  return AssistantPage._('Work · $station', copy, [
    _shifts,
    _team,
    _timeOff,
    _swaps,
  ]);
}
