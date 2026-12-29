// =============================================================================
// AZAMAN — CANONICAL ROUTE REGISTRY  (NEW-A, Step 1)
//
// ONE source of truth for every route name and location the GoRouter table
// serves. `app_router.dart` defines the routes; this file is the vocabulary
// everything else navigates with:
//
//   * `AzRouteNames.*` — the GoRouter route names (used by pushNamed/goNamed).
//   * `AzRoutes.*`     — const locations + typed builders for every
//                        parameterized route, so no call site re-concatenates
//                        a path by hand.
//
// Paths and names here are EXACTLY the ones app_router.dart has always used
// (NEW-A must not silently change deep-link paths to make the API prettier).
// If a path changes, change it here AND in the GoRoute in app_router.dart in
// the same commit — never construct a literal route string anywhere else.
// =============================================================================

/// GoRouter route names, mirrored from the GoRoute table in app_router.dart.
///
/// Keep alphabetically grouped the same way the router table is. A rename is
/// a breaking change for every pushNamed/goNamed call site — grep before
/// renaming.
abstract final class AzRouteNames {
  // Boot & shell
  static const home = 'home';

  /// The canonical app-shell destination (ONE navigation authority —
  /// see app_router.dart's '/home' route). The splash is the boot
  /// RESOLVER at '/', never the app itself.
  static const shell = 'shell';
  static const login = 'login';
  static const resetPassword = 'reset-password';
  static const resetPin = 'reset-pin';
  static const intro = 'intro';
  static const onboarding = 'onboarding';
  static const forceUpdate = 'force-update';

  // Notifications
  static const notifications = 'notifications';

  // Trade lifecycle
  static const dispute = 'dispute';

  // Settings & account
  static const settings = 'settings';
  static const profile = 'profile';
  static const profileEdit = 'profile-edit';
  static const accountActivity = 'account-activity';
  static const accountDelete = 'account-delete';
  static const support = 'support';
  static const supportConversation = 'support-conversation';
  static const transactions = 'transactions';
  static const receive = 'receive';
  static const paymentRequests = 'payment-requests';
  static const paymentRequestLink = 'payment-request-link';

  // Social
  static const friends = 'friends';
  static const messages = 'messages';
  static const referral = 'referral';
  static const contacts = 'contacts';
  static const azmAuction = 'azm-auction';

  // Marketplace + savings
  static const savings = 'savings';
  static const bills = 'bills';
  static const billsAdd = 'bills-add';
  static const billsPay = 'bills-pay';
  static const billsRequest = 'bills-request';
  static const billsRequestDetail = 'bills-request-detail';
  static const deposit = 'deposit';
  static const withdraw = 'withdraw';
  static const convert = 'convert';
  static const send = 'send';

  // Susu
  // Balance ↔ Visa card transfer from the Home deck seam.
  static const cardTransfer = 'card-transfer';
  static const susuHub = 'susu-hub';
  static const proofOfResidency = 'proof-of-residency';
  static const susuInvite = 'susu-invite';
  static const susuDetail = 'susu-detail';
  static const susuContract = 'susu-contract';
  static const susuPositionPicker = 'susu-position-picker';
  static const susuCompletion = 'susu-completion';

  // Business marketplace
  static const businessMarketHome = 'business-market-home';
  static const businessMarketMix = 'business-market-mix';
  static const checkinQr = 'checkin-qr';
  static const yourStay = 'your-stay';
  static const businessCheckin = 'business-checkin';
  static const crewTrips = 'crew-trips';
  static const transitTrips = 'transit-trips';
  static const businessTransitTrips = 'business-transit-trips';
  static const transitSeatSelection = 'transit-seat-selection';
  static const myTransitTrips = 'my-transit-trips';
  static const ordersBookings = 'orders-bookings';
  static const transitBoardingQr = 'transit-boarding-qr';
  static const hotelBooking = 'hotel-booking';
  static const dineInTab = 'dine-in-tab';
  static const businessStories = 'business-stories';
  static const businessMarketOrders = 'business-market-orders';
  static const businessMarketInvoices = 'business-market-invoices';
  static const invoiceDetail = 'invoice-detail';
  static const payOutside = 'pay-outside';
  static const shoppingCode = 'shopping-code';
  static const tillBasket = 'till-basket';
  static const tillReceipt = 'till-receipt';
  static const paymentsToCheck = 'payments-to-check';
  static const paymentToCheck = 'payment-to-check';
  static const businessPeople = 'business-people';
  static const businessShifts = 'business-shifts';
  static const businessSales = 'business-sales';
  static const businessMoney = 'business-money';
  static const businessWages = 'business-wages';
  static const businessGuests = 'business-guests';
  static const businessVisitors = 'business-visitors';
  static const businessDelivery = 'business-delivery';
  static const businessStock = 'business-stock';
  static const businessFuel = 'business-fuel';
  static const businessNews = 'business-news';
  static const businessPage = 'business-page';
  static const businessInvoices = 'business-invoices';
  static const businessChats = 'business-chats';
  static const businessVehicles = 'business-vehicles';
  static const businessTrips = 'business-trips';
  static const businessRooms = 'business-rooms';
  static const businessRequest = 'business-request';
  static const businessGoods = 'business-goods';
  static const businessPlace = 'business-place';
  static const businessService = 'business-service';
  static const businessOrders = 'business-orders';
  static const businessReviews = 'business-reviews';
  static const businessMarketDashboard = 'business-market-dashboard';
  static const businessSearch = 'business-search';
  static const savedBusinesses = 'saved-businesses';
  static const cart = 'marketplace-cart';
  static const businessRegister = 'business-register';
  static const businessNotifications = 'business-notifications';
  static const businessProducts = 'business-products';
  static const businessProfile = 'business-profile';

  // Worker portal
  static const workerHub = 'worker-hub';
  static const workerShifts = 'worker-shifts';
  static const workerPayroll = 'worker-payroll';
  static const workerTeam = 'worker-team';
  static const workerTimeOff = 'worker-time-off';
  static const workerFeedback = 'worker-feedback';
  static const workerEwa = 'worker-ewa';
  static const workerSwaps = 'worker-swaps';

  // Storefront & discovery
  static const storefrontStaking = 'storefront-staking';
  static const storefront = 'storefront';
  static const storefrontDiscovery = 'storefront-discovery';
  static const storefrontOrderHistory = 'storefront-order-history';
  static const universalSearch = 'universal-search';
  static const spendingInsights = 'spending-insights';
  static const roundUpSavings = 'round-up-savings';

  // Stories
  static const closeFriends = 'close-friends';
  static const storyCamera = 'story-camera';
  static const storyEditor = 'story-editor';
  static const storyAnalytics = 'story-analytics';
  static const storyCreation = 'story-creation';

  // Loyalty & preferences
  static const loyaltyCards = 'loyalty-cards';
  static const notificationPreferences = 'notification-preferences';

  // Chat / wallet / orders / vault
  static const messageSearch = 'message-search';
  static const walletPass = 'wallet-pass';
  static const orderTracking = 'order-tracking';
  static const vaultYield = 'vault-yield';

  // Launch edition
  static const comingSoon = 'coming-soon';
}

/// Canonical route locations and typed builders.
///
/// Every parameterized route has a builder so call sites never interpolate
/// raw strings (the `/trade/:id` '#' convention lives HERE, once, instead of
/// being re-implemented at every call site).
abstract final class AzRoutes {
  // ── Boot & shell ────────────────────────────────────────────────────────
  /// `/` is the splash BOOT RESOLVER (public). The app shell lives at
  /// `/home` (guarded) — one navigation authority for the route stack:
  /// every exit that means "the app itself" targets this, never '/'.
  static const home = '/';
  static const shell = '/home';
  static const login = '/login';

  /// A new password without signing in. Reset links open it too.
  static const resetPassword = '/reset-password';

  /// Opened by the link in an email: choose a new PIN.
  static const resetPin = '/reset-pin';

  /// The PUBLIC first-launch intro (local `azaman_intro_seen` flag). Runs
  /// before login; unrelated to the authenticated setup below.
  static const intro = '/intro';
  static const onboarding = '/onboarding';

  /// Older links to the retired conversation now open the login screen.
  static const welcome = '/welcome';

  /// The primary phone step after account creation. Guarded: it needs a
  /// session because the code is bound to the signed-in user server-side.
  static const verifyPhone = '/verify-phone';
  static const verifyPhoneThenOpenBusiness = '$verifyPhone?then=business';
  static const verifyPhoneThenFriends = '$verifyPhone?then=friends';
  static const forceUpdate = '/force-update';
  static const notifications = '/notifications';

  // ── Trade lifecycle ─────────────────────────────────────────────────────
  static String dispute(String disputeId) => '/dispute/$disputeId';

  // ── Settings & account ──────────────────────────────────────────────────
  static const settings = '/settings';
  static const profile = '/profile';
  static const profileEdit = '/profile/edit';
  static const accountActivity = '/account/activity';
  static const accountDelete = '/account/delete';
  static const support = '/support';
  static String supportConversation(String id) => '/support/$id';
  static const transactions = '/transactions';

  // ── Social ───────────────────────────────────────────────────────────────
  static const friends = '/friends';
  static const messages = '/messages';
  static const referral = '/referral';

  /// The people in the phone book, and who of them is here.
  static const contacts = '/contacts';
  static const azmAuction = '/azm-auction';

  // ── Launch edition ───────────────────────────────────────────────────────
  /// Where a feature that waits at launch lands. [featureId] is a
  /// `LaunchFeature.id`.
  static String comingSoon(String featureId) => '/coming-soon/$featureId';

  // ── Marketplace + savings ────────────────────────────────────────────────
  static const savings = '/savings';

  /// Bills hub — the Home Bills bubble's canonical destination.
  static const bills = '/bills';
  // Children of /bills. They are pushed with `context.push` on the Hub's own
  // path, so the top-level depth rules treat them as one level under Bills.
  static const billsAddPath = '/bills/add';
  static const billsRequestPath = '/bills/request';
  static String billsPayPath(String accountId) => '/bills/pay/$accountId';
  static const receive = '/receive';
  static const paymentRequests = '/payment-requests';
  static String paymentRequestLink(String token) =>
      '/request/${Uri.encodeComponent(token)}';

  /// `/deposit?amount=&memo=` — Susu T-24h shortfall reminders pre-fill the
  /// Mobile Money tab with these two query parameters (Req 12.4).
  static String deposit({String? amount, String? memo}) {
    final params = <String>[
      if (amount != null) 'amount=${_encode(amount)}',
      if (memo != null) 'memo=${_encode(memo)}',
    ];
    return params.isEmpty ? '/deposit' : '/deposit?${params.join('&')}';
  }

  /// `/convert` — the honest conversion shell (Workstream G). The screen
  /// itself gates execution behind [kConvertExecutionSupported]; the route
  /// always exists so the launcher/navigation surface is stable.
  static String convert() => '/convert';

  /// `/send?to=&name=` — the Send surface (Workstream B). `to` is the
  /// recipient's AZM ID for the activity "Send Again" seed; the composer
  /// re-validates it against the backend identity contract before any
  /// money moves — the route carries the seed, never an assumption.
  static String send({String? to, String? name, String? mode}) {
    final params = <String>[
      if (to != null) 'to=${_encode(to)}',
      if (name != null) 'name=${_encode(name)}',
      if (mode != null) 'mode=${_encode(mode)}',
    ];
    return params.isEmpty ? '/send' : '/send?${params.join('&')}';
  }

  /// `/withdraw` — the Withdraw surface (Workstream C). Canonical rise
  /// route: every entry point (launcher, activity, P2P payouts) pushes
  /// through the router so the surface rises from a lower layer alike.
  static String withdraw() => '/withdraw';

  // ── Card transfer ─────────────────────────────────────────────────────────
  static const cardTransfer = '/card-transfer';

  // ── Susu ─────────────────────────────────────────────────────────────────
  static const susuHub = '/susu';
  static const proofOfResidency = '/proof-of-residency';

  /// The **public** invite redemption route — no JWT required.
  static String susuInvite(String token) => '/susu/invite/$token';
  static String susuDetail(String susuId) => '/susu/$susuId';
  static String susuContract(String susuId) => '/susu/$susuId/contract';
  static const susuPositionPicker = '/susu/position-picker';
  static const susuCompletion = '/susu/completion';

  // ── Business marketplace ─────────────────────────────────────────────────
  static const businessMarketHome = '/business-market';

  /// The stores marketplace, optionally on one category (its wire value).
  static String businessMarket({String? category}) =>
      category == null || category.isEmpty
      ? businessMarketHome
      : '$businessMarketHome?category=${Uri.encodeQueryComponent(category)}';
  static const businessMarketMix = '/business-market/mix';
  static const businessMarketDashboard = '/business-market/dashboard';
  static const businessMarketOrders = '/business-market/orders';
  static const businessMarketInvoices = '/business-market/invoices';
  static String businessTransitTrips(String bizId) =>
      '/business-market/$bizId/transit';
  static String hotelBooking(String bizId) =>
      '/business-market/$bizId/hotel-booking';
  static String dineInTab(String tabId) => '/business-market/dine-in/$tabId';
  static String businessStories(String bizId) =>
      '/business-market/$bizId/stories';
  static String invoiceDetail(String invoiceId) =>
      '/business-market/invoices/$invoiceId';

  /// Paying a shop directly for one bill. [kind] is the server's name for it.
  static String payOutside(String kind, String id) =>
      '/pay-outside/${kind.toLowerCase()}/${Uri.encodeComponent(id)}';

  /// What customers paid a shop directly, for the people who answer it.
  static String paymentsToCheck(String business) =>
      '/payments-to-check?business=${_encode(business)}';

  /// One of them, for the shop. [kind] is the server's name for the bill.
  static String paymentToCheck(String kind, String id) =>
      '/payments-to-check/${kind.toLowerCase()}/${Uri.encodeComponent(id)}';

  /// The people who work for a business, for those who may see them.
  static String businessPeople(String business) =>
      '/business-people?business=${_encode(business)}';

  /// Who works when, for those who may see it.
  static String businessShifts(String business) =>
      '/business-shifts?business=${_encode(business)}';

  /// What came in on a day or in seven, for those who may see the money.
  static String businessSales(String business) =>
      '/business-sales?business=${_encode(business)}';

  /// One month: what came in, what went out and what is left.
  static String businessMoney(String business) =>
      '/business-money?business=${_encode(business)}';

  /// What the team earned in a month, and who has been paid.
  static String businessWages(String business) =>
      '/business-wages?business=${_encode(business)}';

  /// The people who have had a bill at a restaurant.
  static String businessGuests(String business) =>
      '/business-guests?business=${_encode(business)}';

  /// How many looked at the business's page, and what they did there.
  static String businessVisitors(String business) =>
      '/business-visitors?business=${_encode(business)}';

  /// What runs low in a shop, what is on its way, and counting the shelves.
  static String businessDelivery(String business) =>
      '/business-delivery?business=${_encode(business)}';
  static String businessStock(String business) =>
      '/business-stock?business=${_encode(business)}';

  /// What each station has and what it costs.
  static String businessFuel(String business) =>
      '/business-fuel?business=${_encode(business)}';

  /// What a business tells the people who follow it.
  static String businessNews(String business, {bool eventEntry = false}) =>
      '/business-news?business=${_encode(business)}${eventEntry ? '&entry=1' : ''}';

  /// How the business's own page looks to its customers.
  static String businessPage(String business) =>
      '/business-page?business=${_encode(business)}';

  /// What people owe a business, with one invoice opened on top.
  static String businessInvoices(String business, {String? invoice}) =>
      '/business-invoices?business=${_encode(business)}'
      '${invoice == null ? '' : '&invoice=${_encode(invoice)}'}';

  /// What customers wrote to a business, with one chat opened on top.
  static String businessChats(String business, {String? customer}) =>
      '/business-chats?business=${_encode(business)}'
      '${customer == null ? '' : '&customer=${_encode(customer)}'}';

  /// The vehicles of a transport business.
  static String businessVehicles(String business) =>
      '/business-vehicles?business=${_encode(business)}';

  /// The trips of a transport business, a day at a time; [trip] opens one.
  static String businessTrips(String business, {String? trip}) =>
      '/business-trips?business=${_encode(business)}'
      '${trip == null ? '' : '&trip=${_encode(trip)}'}';

  static String businessParcelQueue(String business, String trip) =>
      '${businessTrips(business, trip: trip)}&parcelQueue=1';

  /// The rooms of a hotel, and what they cost.
  static String businessRooms(String business) =>
      '/business-rooms?business=${_encode(business)}';

  /// One request that waits for the business's answer.
  static String businessRequest(String business, String request) =>
      '/business-request?business=${_encode(business)}'
      '&request=${_encode(request)}';

  /// What a shop or a restaurant sells: its products, its menu.
  static String businessGoods(String business) =>
      '/business-goods?business=${_encode(business)}';

  /// The orders of a shop or a restaurant, or [order] itself.
  static String businessOrders(String business, {String? order}) =>
      '/business-orders?business=${_encode(business)}'
      '${order == null ? '' : '&order=${_encode(order)}'}';

  /// What customers said about a business, [review] first.
  static String businessReviews(String business, {String? review}) =>
      '/business-reviews?business=${_encode(business)}'
      '${review == null ? '' : '&review=${_encode(review)}'}';

  /// The place itself: its branches, hours, tables, words and papers.
  static String businessPlace(String business) =>
      '/business-place?business=${_encode(business)}';

  /// A restaurant at work: its floor, kitchen, bookings and till.
  static String businessService(String business) =>
      '/business-service?business=${_encode(business)}';
  static const businessSearch = '/business/search';
  static String businessSearchFor(String words) =>
      '$businessSearch?q=${_encode(words)}';
  static const savedBusinesses = '/biz/saved';
  // Mounted under /biz/ (like saved) so it never collides with `/business/:bizId`.
  static const cart = '/biz/cart';
  static const businessRegister = '/business/register';
  static const businessNotifications = '/business/notifications';
  static String businessProducts(String bizId, {String? name}) => name == null
      ? '/business/$bizId/products'
      : '/business/$bizId/products?name=${_encode(name)}';
  static String businessProfile(String bizId) => '/business/$bizId';

  // ── Worker portal ───────────────────────────────────────────────────────
  static const workerHub = '/worker';
  static const workerShifts = '/worker/shifts';
  static const workerPayroll = '/worker/payroll';
  static const workerTeam = '/worker/team';
  static const workerTimeOff = '/worker/time-off';
  static const workerFeedback = '/worker/feedback';
  static const workerEwa = '/worker/ewa';
  static const workerSwaps = '/worker/swaps';

  // ── Storefront & discovery ──────────────────────────────────────────────
  static const storefrontStaking = '/storefront/staking';
  static String storefront(String businessProfileId, {String? name}) =>
      name == null
      ? '/storefront/$businessProfileId'
      : '/storefront/$businessProfileId?name=${_encode(name)}';
  static const storefrontDiscovery = '/discover/storefronts';
  static const storefrontOrderHistory = '/my-orders';

  /// At a till: the code to show, the basket while it is rung up, and a
  /// receipt this person keeps.
  static const shoppingCode = '/shopping-code';
  static String tillBasket(String id) => '/till-basket/${_encode(id)}';
  static String tillReceipt(String orderId) =>
      '/till-receipt/${_encode(orderId)}';

  static String parcelDepartures(String origin, String destination) => Uri(
    path: '/marketplace/transit',
    queryParameters: {'mode': 'parcel', 'from': origin, 'to': destination},
  ).toString();

  /// Orders & bookings: store orders, trips, reservations, bills.
  static const ordersBookings = '/bookings';
  static String ordersBookingsTab(String tab) => '/bookings?tab=$tab';
  static const universalSearch = '/search';
  static const spendingInsights = '/spending-insights';
  static const roundUpSavings = '/round-up';

  // ── Stories ──────────────────────────────────────────────────────────────
  static const closeFriends = '/close-friends';
  static const storyCamera = '/story-camera';
  static const storyEditor = '/story-editor';
  static const storyCreation = '/story-create';
  static String storyAnalytics(String businessId, {String? name}) =>
      name == null
      ? '/story-analytics/$businessId'
      : '/story-analytics/$businessId?name=${_encode(name)}';

  // ── Loyalty & preferences ────────────────────────────────────────────────
  static const loyaltyCards = '/loyalty-cards';
  static const notificationPreferences = '/notification-preferences';

  // ── Chat / wallet / orders / vault ───────────────────────────────────────
  static String messageSearch(String conversationId) =>
      '/chat/$conversationId/search';
  static String walletPass(
    String passType,
    String itemId, {
    String? title,
    String? subtitle,
  }) => '/wallet-pass/$passType/$itemId';
  static String orderTracking(String orderId, {String? orderRef}) =>
      orderRef == null
      ? '/orders/$orderId/tracking'
      : '/orders/$orderId/tracking?orderRef=${_encode(orderRef)}';
  static String vaultYield(String vaultId) => '/vault/$vaultId/yield';

  static const String nearby = '/nearby';
  static const String nearbyPreferences = '/nearby/preferences';

  static String presenceVerify(String locationId) =>
      '/presence/verify?locationId=${_encode(locationId)}';

  static String _encode(String value) => Uri.encodeQueryComponent(value);
}
