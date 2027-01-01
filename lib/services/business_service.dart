// =============================================================================
// BUSINESS SERVICE — Flutter V3 Marketplace Sprint (2026-06-21)
//
// The single REST entry point for the entire Premium Marketplace (mounted at
// /api/business, plus the customer invoice list on /api/users/invoices).
//
// Mirrors `TicketService`: an `ApiClient` on the instance, `jsonDecode` of the
// body, a thrown `BusinessServiceException` on non-2xx. The backend wraps every
// payload in `{ success: true, ... }`; we unwrap the relevant key.
//
// Pagination: most list endpoints are cursor-based ({ hasMore, nextCursor });
// `searchNearby` is the lone offset-based endpoint ({ hasMore, nextPage }) so
// it has its own record shape with an `int? nextPage`.
//
// Return shapes use NAMED records (e.g. `.businesses`, `.hasMore`,
// `.nextCursor`) so call sites read clearly.
// =============================================================================

import 'package:azaman/services/workplace_headers.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';

typedef BusinessPage = ({
  List<BusinessProfile> businesses,
  bool hasMore,
  String? nextCursor,
});
typedef ProductPage = ({
  List<BusinessProduct> products,
  bool hasMore,
  String? nextCursor,
});
typedef ReviewPage = ({
  List<BusinessReview> reviews,
  bool hasMore,
  String? nextCursor,
});
typedef InvoicePage = ({
  List<BusinessInvoice> invoices,
  bool hasMore,
  String? nextCursor,
});
typedef OrderPage = ({
  List<BusinessOrder> orders,
  bool hasMore,
  String? nextCursor,
});
typedef NearbyPage = ({
  List<BusinessLocation> locations,
  bool hasMore,
  int? nextPage,
});

class BusinessService {
  final ApiClient _client;

  /// Optional DI seam (same convention as the MarketplaceBookingService
  /// fix in this PR): production callers use the bare `BusinessService()`
  /// and keep their own client; tests inject a fake so route-level tests
  /// can exercise the real screens against a controlled backend.
  BusinessService({ApiClient? apiClient, String? catalogueWorkplace})
    : _client = apiClient ?? ApiClient(),
      _catalogueHeaders = workplaceHeaders(catalogueWorkplace);

  final Map<String, String>? _catalogueHeaders;

  // ── IMAGE UPLOAD ───────────────────────────────────────────────────────────

  /// Upload an image to the business Cloudinary folder.
  ///
  /// [folder] determines the Cloudinary destination:
  ///   'products' → azaman/business/products/  (product images)
  ///   'logos'    → azaman/business/logos/     (business logo)
  ///   'kyb'      → azaman/business/kyb/       (KYB documents)
  ///
  /// Returns the permanent Cloudinary secure_url.
  /// Throws on failure (via ApiClient._handleResponse / _ok).
  Future<String> uploadBusinessImage(
    File file, {
    String folder = 'products',
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse(
      '${ApiClient.baseUrl}/business/upload/image?folder=$folder',
    );
    // Determine mime type from extension
    final ext = file.path.toLowerCase().split('.').last;
    MediaType? contentType;
    if (ext == 'jpg' || ext == 'jpeg') {
      contentType = MediaType('image', 'jpeg');
    } else if (ext == 'png') {
      contentType = MediaType('image', 'png');
    } else if (ext == 'webp') {
      contentType = MediaType('image', 'webp');
    } else if (ext == 'gif') {
      contentType = MediaType('image', 'gif');
    } else if (ext == 'heic') {
      contentType = MediaType('image', 'heic');
    }

    final response = await _client.uploadFile(() async {
      final request = http.MultipartRequest('POST', uri);
      request.headers.addAll({...?headers, ...?_catalogueHeaders});

      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          file.path,
          contentType: contentType,
        ),
      );

      return request;
    });
    final body = _ok(response.body, response.statusCode, 'Image upload failed');
    final value = body['url'];
    final url = value is String ? value.trim() : '';
    final address = Uri.tryParse(url);
    if (body['success'] != true ||
        url.isEmpty ||
        (folder != 'kyb' &&
            (address == null ||
                address.scheme != 'https' ||
                address.host.isEmpty))) {
      throw BusinessServiceException(
        statusCode: response.statusCode,
        message: 'The upload was not confirmed. Try again.',
      );
    }
    return url;
  }

  // ── BUSINESS PROFILE ───────────────────────────────────────────────────────

  /// POST /business/register
  Future<BusinessProfile> registerBusiness(Map<String, dynamic> data) async {
    final res = await _client.post('/business/register', data);
    final body = _ok(res.body, res.statusCode, 'Registration failed');
    return BusinessProfile.fromJson(
      body['businessProfile'] as Map<String, dynamic>,
    );
  }

  /// GET /business/me — null when the user has no business of their own.
  ///
  /// The backend also answers for staff (their employer's business, with
  /// access.isOwner false) so the business portal works for them. In the app
  /// "my business" is the one the user owns: staff keep the worker hub, so an
  /// employer's business is not theirs here.
  Future<BusinessProfile?> getMyBusiness() async {
    try {
      final res = await _client.get('/business/me');
      if (res.statusCode == 404) return null;
      final body = jsonDecode(res.body);
      if (res.statusCode != 200 || body is! Map || body['success'] == false) {
        throw const FormatException('Could not check business ownership.');
      }
      final access = body['access'];
      if (access is Map && access['isOwner'] == false) return null;
      final biz = body['business'];
      if (biz is! Map<String, dynamic> ||
          (biz['id']?.toString().trim() ?? '').isEmpty) {
        throw const FormatException('Could not confirm your business.');
      }
      return BusinessProfile.fromJson(biz);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// GET /business/me, for someone who works at a business (not its owner):
  /// the employer's business and the permissions they hold there. Null for an
  /// owner, for someone with no business, and for an older backend that
  /// sends no access block.
  Future<StaffAccess?> getStaffAccess({String? workplaceId}) async {
    try {
      // A person with several jobs asks for the one they picked.
      final res = await _client.get(
        workplaceId == null
            ? '/business/me'
            : '/business/me?workplace=${Uri.encodeQueryComponent(workplaceId)}',
        headers: workplaceHeaders(workplaceId),
      );
      if (res.statusCode == 403 || res.statusCode == 404) return null;
      if (res.statusCode != 200) {
        throw const FormatException('Could not check work permissions.');
      }
      final body = jsonDecode(res.body);
      if (body is! Map || body['success'] == false) {
        throw const FormatException('Could not check work permissions.');
      }
      final access = body['access'];
      if (access is! Map || access['isOwner'] != false) return null;
      final biz = body['business'];
      if (biz is! Map<String, dynamic>) return null;
      final perms = access['permissions'];
      return StaffAccess(
        business: BusinessProfile.fromJson(biz),
        tillGranted: access.containsKey('canUseTill')
            ? access['canUseTill'] == true
            : null,
        permissions: perms is List
            ? perms.map((p) => p.toString()).toSet()
            : const <String>{},
      );
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 403) return null;
      rethrow;
    }
  }

  /// GET /business/:bizId (public) — null on 404.
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async {
    try {
      final res = await _client.get('/business/$bizId', requireAuth: false);
      final body = jsonDecode(res.body);
      final biz = body['business'];
      return biz is Map<String, dynamic> ? BusinessProfile.fromJson(biz) : null;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// GET /business/:bizId/experience (public, AZM-backend #448): which
  /// vertical experience the store opens into. Null on 404, a server that
  /// does not have the endpoint, a network error or a malformed answer —
  /// the caller then infers it from the category, as before.
  Future<StoreExperience?> getStoreExperience(String bizId) async {
    try {
      final res = await _client.get(
        '/business/$bizId/experience',
        requireAuth: false,
      );
      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic> || body['success'] != true) {
        return null;
      }
      return StoreExperience.fromJson(body);
    } catch (_) {
      return null;
    }
  }

  /// The Fuel page lists verified stations only. Azaman's own testing station
  /// is never verified, so the page asks for it too and shows it with its tag.
  /// Older servers ignore the word.
  static bool _alsoTesting(String? category, bool? verified) =>
      category == 'FUEL' && verified == true;

  /// GET /business/search (public).
  Future<BusinessPage> searchBusinesses({
    String? q,
    String? category,
    bool? verified,
    String? subcategory,
    int limit = 20,
    String? cursor,
  }) async {
    final query = _qs({
      if (q != null && q.isNotEmpty) 'q': q,
      if (category != null && category.isNotEmpty) 'category': category,
      if (verified != null) 'verified': '$verified',
      if (_alsoTesting(category, verified)) 'includeTesting': 'true',
      if (subcategory != null && subcategory.isNotEmpty)
        'subcategory': subcategory,
      'limit': '$limit',
      if (cursor != null) 'cursor': cursor,
    });
    final res = await _client.get('/business/search$query', requireAuth: false);
    final body = _ok(res.body, res.statusCode, 'Search failed');
    return (
      businesses: _list(body['businesses'], BusinessProfile.fromJson),
      hasMore: body['hasMore'] == true,
      nextCursor: body['nextCursor']?.toString(),
    );
  }

  /// PATCH /business/profile
  Future<BusinessProfile> updateProfile(Map<String, dynamic> updates) async {
    final res = await _client.patch('/business/profile', body: updates);
    final body = _ok(res.body, res.statusCode, 'Update failed');
    return BusinessProfile.fromJson(
      body['businessProfile'] as Map<String, dynamic>,
    );
  }

  // ── PRODUCTS ─────────────────────────────────────────────────────────────

  /// GET /business/:bizId/products (public).
  Future<ProductPage> getBusinessProducts(
    String bizId, {
    int limit = 20,
    String? cursor,
  }) async {
    final query = _qs({
      'limit': '$limit',
      if (cursor != null) 'cursor': cursor,
    });
    final res = await _client.get(
      '/business/$bizId/products$query',
      requireAuth: false,
    );
    final body = _ok(res.body, res.statusCode, 'Products failed');
    return _productPage(body);
  }

  /// GET /business/products/:productId (public) — null on 404.
  Future<BusinessProduct?> getProductById(String productId) async {
    try {
      final res = await _client.get(
        '/business/products/$productId',
        requireAuth: false,
      );
      final body = jsonDecode(res.body);
      final p = body['product'];
      return p is Map<String, dynamic> ? BusinessProduct.fromJson(p) : null;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// GET /business/products (owner's own products).
  Future<ProductPage> getMyProducts({int limit = 20, String? cursor}) async {
    final query = _qs({
      'limit': '$limit',
      if (cursor != null) 'cursor': cursor,
    });
    final res = await _client.get(
      '/business/products$query',
      headers: _catalogueHeaders,
    );
    final body = _ok(res.body, res.statusCode, 'Products failed');
    return _productPage(body);
  }

  /// POST /business/products
  Future<BusinessProduct> createProduct(Map<String, dynamic> data) async {
    final res = await _client.post('/business/products', data);
    final body = _ok(res.body, res.statusCode, 'Create product failed');
    return BusinessProduct.fromJson(body['product'] as Map<String, dynamic>);
  }

  /// PATCH /business/products/:id
  Future<BusinessProduct> updateProduct(
    String id,
    Map<String, dynamic> data,
  ) async {
    final res = await _client.patch(
      '/business/products/$id',
      body: data,
      headers: _catalogueHeaders,
    );
    final body = _ok(res.body, res.statusCode, 'Update product failed');
    return BusinessProduct.fromJson(body['product'] as Map<String, dynamic>);
  }

  /// PATCH /business/products/:id/photos — a product's pictures and nothing
  /// else. This is the call someone holding only the product-photos right is
  /// allowed to make. A backend from before that route existed answers 404;
  /// the full update is used then, which carries the same two fields.
  Future<BusinessProduct> updateProductPhotos(
    String id, {
    required List<String> imageUrls,
    Map<String, dynamic>? media,
  }) async {
    final data = <String, dynamic>{
      'imageUrls': imageUrls,
      if (media != null) 'media': media,
    };
    final res = await _client.patch(
      '/business/products/$id/photos',
      headers: _catalogueHeaders,
      body: data,
    );
    if (res.statusCode == 404) return updateProduct(id, data);
    final body = _ok(res.body, res.statusCode, 'Update product photo failed');
    return BusinessProduct.fromJson(body['product'] as Map<String, dynamic>);
  }

  /// DELETE /business/products/:id
  Future<void> deleteProduct(String id) async {
    final res = await _client.delete('/business/products/$id');
    _ok(res.body, res.statusCode, 'Delete product failed');
  }

  // ── LOCATIONS (public) ─────────────────────────────────────────────────────

  /// GET /business/search/nearby (public, offset pagination).
  Future<NearbyPage> searchNearby({
    required double lat,
    required double lng,
    double radiusKm = 10,
    String? category,
    String? q,
    bool? verified,
    int limit = 20,
    int page = 0,
  }) async {
    final query = _qs({
      'lat': '$lat',
      'lng': '$lng',
      'radiusKm': '$radiusKm',
      if (category != null && category.isNotEmpty) 'category': category,
      if (q != null && q.isNotEmpty) 'q': q,
      if (verified != null) 'verified': '$verified',
      if (_alsoTesting(category, verified)) 'includeTesting': 'true',
      'limit': '$limit',
      'page': '$page',
    });
    final res = await _client.get(
      '/business/search/nearby$query',
      requireAuth: false,
    );
    final body = _ok(res.body, res.statusCode, 'Nearby search failed');
    final nextPageRaw = body['nextPage'];
    return (
      locations: _list(body['locations'], BusinessLocation.fromJson),
      hasMore: body['hasMore'] == true,
      nextPage: nextPageRaw == null
          ? null
          : (nextPageRaw is int
                ? nextPageRaw
                : int.tryParse(nextPageRaw.toString())),
    );
  }

  /// GET /business/:bizId/locations (public).
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async {
    final res = await _client.get(
      '/business/$bizId/locations',
      requireAuth: false,
    );
    final body = _ok(res.body, res.statusCode, 'Locations failed');
    return _list(body['locations'], BusinessLocation.fromJson);
  }

  // ── REVIEWS (public) ─────────────────────────────────────────────────────

  /// GET /business/:bizId/reviews (public).
  Future<ReviewPage> getReviews(
    String bizId, {
    int limit = 20,
    String? cursor,
  }) async {
    final query = _qs({
      'limit': '$limit',
      if (cursor != null) 'cursor': cursor,
    });
    final res = await _client.get(
      '/business/$bizId/reviews$query',
      requireAuth: false,
    );
    final body = _ok(res.body, res.statusCode, 'Reviews failed');
    return (
      reviews: _list(body['reviews'], BusinessReview.fromJson),
      hasMore: body['hasMore'] == true,
      nextCursor: body['nextCursor']?.toString(),
    );
  }

  Future<List<ReviewPurchase>> reviewPurchases(String businessId) async {
    final res = await _client.get(
      '/business/reviews/eligible?businessProfileId=${Uri.encodeQueryComponent(businessId)}',
    );
    final body = _ok(res.body, res.statusCode, 'Could not check purchases');
    if (body['success'] != true || body['sources'] is! List) {
      throw const FormatException();
    }
    return (body['sources'] as List)
        .map((row) => ReviewPurchase.parse(row))
        .toList();
  }

  /// POST /business/reviews
  Future<BusinessReview> createReview(Map<String, dynamic> data) async {
    final res = await _client.post('/business/reviews', data);
    final body = _ok(res.body, res.statusCode, 'Create review failed');
    if (body['success'] != true || body['review'] is! Map<String, dynamic>) {
      throw const FormatException();
    }
    return BusinessReview.fromJson(body['review'] as Map<String, dynamic>);
  }

  // ── INVOICES (customer-facing) ─────────────────────────────────────────────

  /// GET /users/invoices (customer's invoices live on the USER routes).
  Future<InvoicePage> getMyInvoices({
    String? status,
    int limit = 20,
    String? cursor,
  }) async {
    final query = _qs({
      if (status != null && status.isNotEmpty) 'status': status,
      'limit': '$limit',
      if (cursor != null) 'cursor': cursor,
    });
    final res = await _client.get('/users/invoices$query');
    final body = _ok(res.body, res.statusCode, 'Invoices failed');
    return (
      invoices: _list(body['invoices'], BusinessInvoice.fromJson),
      hasMore: body['hasMore'] == true,
      nextCursor: body['nextCursor']?.toString(),
    );
  }

  /// GET /business/invoices/:invoiceId
  Future<BusinessInvoice> getInvoice(String invoiceId) async {
    final res = await _client.get('/business/invoices/$invoiceId');
    final body = _ok(res.body, res.statusCode, 'Invoice failed');
    return BusinessInvoice.fromJson(body['invoice'] as Map<String, dynamic>);
  }

  /// POST /business/invoices/:invoiceId/pay
  Future<BusinessInvoice> payInvoice({
    required String invoiceId,
    double tipUsdc = 0,
    String? customerNote,
    bool customerCoveredFee = false,
  }) async {
    final res = await _client.post('/business/invoices/$invoiceId/pay', {
      'tipUsdc': tipUsdc,
      if (customerNote != null && customerNote.isNotEmpty)
        'customerNote': customerNote,
      'customerCoveredFee': customerCoveredFee,
    });
    final body = _ok(res.body, res.statusCode, 'Payment failed');
    return BusinessInvoice.fromJson(body['invoice'] as Map<String, dynamic>);
  }

  // ── ORDERS (customer-facing) ─────────────────────────────────────────────

  /// GET /business/my-orders
  Future<OrderPage> getMyOrders({int limit = 20, String? cursor}) async {
    final query = _qs({
      'limit': '$limit',
      if (cursor != null) 'cursor': cursor,
    });
    final res = await _client.get('/business/my-orders$query');
    final body = _ok(res.body, res.statusCode, 'Orders failed');
    return (
      orders: _list(body['orders'], BusinessOrder.fromJson),
      hasMore: body['hasMore'] == true,
      nextCursor: body['nextCursor']?.toString(),
    );
  }

  // ── NOTIFICATIONS (owner only) ─────────────────────────────────────────────

  /// GET /business/notifications
  Future<BizNotificationFeed> getNotifications({
    bool unreadOnly = false,
    int limit = 20,
    String? cursor,
  }) async {
    final query = _qs({
      if (unreadOnly) 'unreadOnly': 'true',
      'limit': '$limit',
      if (cursor != null) 'cursor': cursor,
    });
    final res = await _client.get('/business/notifications$query');
    final body = _ok(res.body, res.statusCode, 'Notifications failed');
    return BizNotificationFeed(
      notifications: _list(body['notifications'], BizNotification.fromJson),
      hasMore: body['hasMore'] == true,
      nextCursor: body['nextCursor']?.toString(),
      unreadCount: body['unreadCount'] is int
          ? body['unreadCount'] as int
          : int.tryParse(body['unreadCount']?.toString() ?? '') ?? 0,
    );
  }

  /// GET /business/notifications/unread-count — backend returns `{ count }`.
  Future<int> getUnreadCount() async {
    final res = await _client.get('/business/notifications/unread-count');
    final body = _ok(res.body, res.statusCode, 'Unread count failed');
    final c = body['count'] ?? body['unreadCount'];
    return c is int ? c : int.tryParse(c?.toString() ?? '') ?? 0;
  }

  /// POST /business/notifications/read-all
  Future<void> markAllNotificationsRead() async {
    final res = await _client.post(
      '/business/notifications/read-all',
      const {},
    );
    _ok(res.body, res.statusCode, 'Mark-all failed');
  }

  /// POST /business/notifications/read/:id
  Future<void> markNotificationRead(String id) async {
    final res = await _client.post(
      '/business/notifications/read/$id',
      const {},
    );
    _ok(res.body, res.statusCode, 'Mark-read failed');
  }

  // ── KYB (owner only) ─────────────────────────────────────────────────────

  /// GET /business/kyb/status
  Future<({String kybStatus, List<Map<String, dynamic>> documents})>
  getKybStatus() async {
    final res = await _client.get('/business/kyb/status');
    final body = _ok(res.body, res.statusCode, 'KYB status failed');
    return (
      kybStatus: (body['kybStatus'] ?? 'UNVERIFIED').toString(),
      documents: (body['documents'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(),
    );
  }

  /// POST /business/kyb/submit { documents: [{documentType, documentUrl}] }
  Future<void> submitKybDocuments(List<Map<String, dynamic>> documents) async {
    final res = await _client.post('/business/kyb/submit', {
      'documents': documents,
    });
    _ok(res.body, res.statusCode, 'KYB submit failed');
  }

  // ── STATS (owner only) ─────────────────────────────────────────────────────

  /// GET /business/orders/stats
  Future<BusinessStats> getBusinessStats() async {
    final res = await _client.get(
      '/business/orders/stats',
      headers: _catalogueHeaders,
    );
    final body = _ok(res.body, res.statusCode, 'Stats failed');
    final stats = body['stats'];
    return BusinessStats.fromJson(stats is Map<String, dynamic> ? stats : body);
  }

  // ── Internal helpers ───────────────────────────────────────────────────────

  ProductPage _productPage(Map<String, dynamic> body) => (
    products: _list(body['products'], BusinessProduct.fromJson),
    hasMore: body['hasMore'] == true,
    nextCursor: body['nextCursor']?.toString(),
  );

  /// Build a `?a=b&c=d` query string from a map (URL-encoded). Empty → ''.
  String _qs(Map<String, String> params) {
    if (params.isEmpty) return '';
    final q = params.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    return '?$q';
  }

  List<T> _list<T>(dynamic raw, T Function(Map<String, dynamic>) fromJson) {
    return (raw as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(fromJson)
        .toList();
  }

  /// Decode + assert 2xx. Returns the decoded Map. Throws otherwise.
  Map<String, dynamic> _ok(String rawBody, int statusCode, String fallback) {
    dynamic decoded;
    try {
      decoded = jsonDecode(rawBody);
    } catch (_) {
      decoded = null;
    }
    if (statusCode < 200 || statusCode >= 300) {
      final message =
          (decoded is Map ? decoded['message']?.toString() : null) ?? fallback;
      throw BusinessServiceException(
        statusCode: statusCode,
        message: message,
        code: decoded is Map ? decoded['code']?.toString() : null,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw BusinessServiceException(
        statusCode: statusCode,
        message: 'Malformed response',
      );
    }
    return decoded;
  }
}

class ReviewPurchase {
  const ReviewPurchase.order(this.id, this.reference) : type = 'ORDER';
  const ReviewPurchase.invoice(this.id, this.reference) : type = 'INVOICE';
  final String type, id, reference;
  String get label =>
      type == 'ORDER' ? 'Order $reference' : 'Invoice $reference';
  Map<String, String> get fields => {
    'sourceType': type,
    if (type == 'ORDER') 'orderId': id else 'invoiceId': id,
  };
  factory ReviewPurchase.parse(dynamic row) {
    if (row is! Map ||
        row['id'] is! String ||
        (row['id'] as String).trim().isEmpty ||
        row['reference'] is! String ||
        (row['reference'] as String).trim().isEmpty) {
      throw const FormatException();
    }
    return switch (row['sourceType']) {
      'ORDER' => ReviewPurchase.order(row['id'], row['reference']),
      'INVOICE' => ReviewPurchase.invoice(row['id'], row['reference']),
      _ => throw const FormatException(),
    };
  }
}

class BusinessServiceException implements Exception {
  final int statusCode;
  final String message;
  final String? code;
  const BusinessServiceException({
    this.code,
    required this.statusCode,
    required this.message,
  });

  @override
  String toString() => message;
}

/// Riverpod handle for the marketplace service.
/// What a staff member may do at their employer's business.
class StaffAccess {
  const StaffAccess({
    required this.business,
    required this.permissions,
    this.tillGranted,
  });
  // An outlet grant opens only the retail till, never all orders or refunds.
  final bool? tillGranted;
  final BusinessProfile business;
  final Set<String> permissions;

  bool can(String key) =>
      permissions.contains('*') || permissions.contains(key);
  bool canAny(Iterable<String> keys) => keys.any(can);

  /// Checking guests in and boarding passengers (the check-in scanner).
  static const checkInRights = [
    'reservations.manage',
    'hotel.front_desk.manage',
    'transit.manifests.manage',
  ];
  bool get canCheckIn => canAny(checkInRights);

  /// Taking and editing product photos (the Photo Studio).
  static const productPhotoRights = [
    'products.photos.manage',
    'restaurant.menu.manage',
    'retail.manage',
  ];
  bool get canShootProducts => canAny(productPhotoRights);

  /// Seeing the store's orders after checkout (the store orders screen).
  static const orderReadRights = ['orders.view', 'orders.manage'];
  bool get canSeeOrders => canAny(orderReadRights);

  /// Moving them a step and handing them over.
  bool get canWorkOrders => can('orders.manage');

  /// Running the day's coach trips on the conductor's phone: the passenger
  /// lists (Manage boarding includes seeing them) and the status taps.
  static const crewRights = [
    'transit.manifests.manage',
    'transit.trips.manage',
  ];
  bool get canViewManifest => can('transit.manifests.view');
  bool get canRunTrips => canViewManifest && canAny(crewRights);

  /// A dispatcher choosing the vehicle for a trip.
  bool get canAssignVehicles =>
      can('transit.fleet.manage') && can('transit.drivers.manage');

  /// Fuel (PROPOSED keys, not yet in the backend): attending pumps, and
  /// closing a shift with meter readings.
  bool get canAttendPumps => can('fuel.pumps.attend');
  bool get canCloseFuelShift => can('fuel.shifts.manage');

  /// The hotel's front desk: arrivals, departures, check-in by ID check,
  /// checkout and room moves.
  bool get canRunFrontDesk => can('hotel.front_desk.manage');

  /// GET /hotel/front-desk allows viewing the day without operating the desk.
  bool get canViewFrontDesk => canRunFrontDesk || can('hotel.guests.view');

  /// A Stay event pass is separate from a booking or a marketing role.
  bool get canAdmitStayEvents =>
      business.category == 'HOSPITALITY' && can('hotel.events.admit');

  /// A housekeeper's own rooms, and reporting a problem with a room.
  bool get canKeepRooms => can('hotel.housekeeping.manage');

  /// The board and its inspection action have separate server gates.
  bool get canInspectRooms =>
      canKeepRooms &&
      can('hotel.housekeeping.inspect') &&
      const {'HOTEL', 'HOSPITALITY'}.contains(business.category.toUpperCase());

  /// Waiting tables: the floor on their phone (AZM-backend
  /// /api/dine-in/floor). restaurant.dinein.manage covered tabs before the
  /// waiter's own right existed, so either one opens the floor.
  static const waiterRights = [
    'restaurant.floor.serve',
    'restaurant.dinein.manage',
  ];
  bool get canWaitTables => canAny(waiterRights);

  /// Seeing the kitchen queue on a phone (the business portal's kitchen board);
  /// restaurant.kitchen.manage moves a ticket.
  bool get canViewKitchen =>
      can('restaurant.kitchen.view') || can('restaurant.dinein.manage');
  bool get canRunKitchen => can('restaurant.kitchen.manage');

  /// Working the phone till: a cash sale goes through POST /business-os/pos/order
  /// (orders.manage). A shop-specific till right is only proposed.
  bool get canUseTill => business.category == 'RETAIL'
      ? (tillGranted ?? can('orders.manage'))
      : can('orders.manage');

  /// Seeing stock (low-stock list, barcode lookup), and applying a count.
  bool get canViewStock => can('retail.view');
  bool get canCountStock => can('retail.manage');

  /// Pairing this phone with the business portal as its scanner: for staff
  /// whose job involves scanning at a counter (the till, stock, tables,
  /// check-in, cargo, product photos). Someone who may only see their shifts
  /// has nothing to scan, so no Work space. The server checks they work here;
  /// the portal user who showed the code decides what a scan does.
  static const pairWithPortalRights = [
    ...checkInRights,
    ...productPhotoRights,
    'orders.manage',
    'restaurant.dinein.manage',
    'restaurant.inventory.manage',
    'transit.cargo.manage',
  ];
  bool get canPairWithPortal => canAny(pairWithPortalRights);

  /// Shortcuts in the worker hub. A dedicated task can exist without any
  /// secondary shortcuts, for example a cook who only reads kitchen tickets.
  bool hasWorkShortcuts({
    bool hideRooms = false,
    bool hideFloor = false,
    bool hideDesk = false,
  }) =>
      canRunTrips ||
      (canRunFrontDesk && !hideDesk) ||
      (canKeepRooms && !hideRooms) ||
      (canWaitTables && !hideFloor) ||
      canCheckIn ||
      canShootProducts ||
      canSeeOrders ||
      canPairWithPortal;

  /// Whether any job with a screen in the app is theirs.
  bool get hasWorkInApp =>
      hasWorkShortcuts() ||
      canAdmitStayEvents ||
      canViewFrontDesk ||
      canViewKitchen ||
      canViewStock ||
      canViewManifest ||
      can('transit.counter.sell') ||
      (canAssignVehicles && can('transit.fleet.view'));
}

final businessServiceProvider = Provider<BusinessService>(
  (ref) => BusinessService(),
);
