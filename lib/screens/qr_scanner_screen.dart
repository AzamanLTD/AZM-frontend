// =============================================================================
// AZAMAN — QR SCANNER SCREEN
//
// Camera-based QR code scanner for adding friends. Scans azaman://user/{username}
// deep links from other users' Share Profile QR codes.
//
// Flow:
//   1. Opens camera with QR scanner overlay
//   2. Detects QR → parses azaman://user/{username}
//   3. Searches user via GET /friends/search?q={username}
//   4. Shows confirmation bottom sheet with user details
//   5. Sends friend request on confirm
//
// Accessible from:
//   - ShareProfileScreen (future "Scan" tab)
//   - Settings drawer QR button (long-press or second tap)
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:azaman/router/pending_deep_link.dart' show marketplaceLocation;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/azaman_id/azaman_id_scan_result.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/recipient_discovery_service.dart'
    show personalQrUsername;
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_table_join.dart';

String? storeQrLocation(String payload) {
  final uri = Uri.tryParse(payload.trim());
  if (uri == null || uri.hasQuery || uri.hasFragment) return null;
  final path = marketplaceLocation(uri);
  return path != null && path.startsWith('/business/') ? path : null;
}

class QrScannerScreen extends ConsumerStatefulWidget {
  /// Default mode: the audited add-friend flow (search → confirm sheet →
  /// friend request), unchanged.
  const QrScannerScreen({super.key})
    : pickUsername = false,
      pickTable = false,
      pickStore = false;

  /// pickUsername mode: the SAME audited person-identity payload contract
  /// (`azaman://user/{username}` / `@username`), but the scanner pops with
  /// the parsed username instead of running the add-friend flow. Used by
  /// the Send composer's recipient selector, which then resolves the
  /// username through /friends/search and requires EXPLICIT selection —
  /// no friend request is created as a side effect. Reservation check-in
  /// codes and dine-in table codes are rejected exactly as in add-friend
  /// mode: they are not a person-identity payload.
  const QrScannerScreen.pickUsername({super.key})
    : pickStore = false,
      pickUsername = true,
      pickTable = false;

  /// pickTable mode: a restaurant table's code (`https://azaman.app/t/…`).
  /// Pops with the table's token; any other code is refused.
  const QrScannerScreen.pickTable({super.key})
    : pickStore = false,
      pickUsername = false,
      pickTable = true;

  const QrScannerScreen.pickStore({super.key})
    : pickStore = true,
      pickUsername = false,
      pickTable = false;

  final bool pickStore;
  final bool pickUsername;
  final bool pickTable;

  @override
  ConsumerState<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends ConsumerState<QrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );

  bool _isProcessing = false;
  String? _lastScanned;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isProcessing) return;

    final barcode = capture.barcodes.firstOrNull;
    if (barcode == null || barcode.rawValue == null) return;

    final rawValue = barcode.rawValue!;

    // Prevent duplicate processing of same code
    if (rawValue == _lastScanned) return;
    _lastScanned = rawValue;

    if (widget.pickStore) {
      final location = storeQrLocation(rawValue);
      if (location == null) {
        _showSnack('Scan an Azaman store code.');
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) _lastScanned = null;
        });
        return;
      }
      _isProcessing = true;
      Navigator.of(context).pop(location);
      return;
    }

    if (widget.pickTable) {
      final token = eatTableToken(rawValue);
      if (token == null) {
        _showSnack('That is not an Azaman table code.');
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) _lastScanned = null;
        });
        return;
      }
      Navigator.of(context).pop(token);
      return;
    }

    // An Azaman ID code (azaman://id/{number} or a share link) holds the
    // person's Azaman number, which survives a handle rename.
    final number = (widget.pickUsername || widget.pickTable)
        ? null
        : azamanNumberFromPayload(rawValue);
    if (number != null) {
      setState(() => _isProcessing = true);
      _controller.stop();
      _showAzamanIdResult(number);
      return;
    }

    // Parse azaman://user/{username}
    final username = _parseAzamanUri(rawValue);
    if (username == null) {
      _showSnack('Invalid QR code. Expected an Azaman profile QR.');
      // Reset after 2s to allow re-scanning
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) _lastScanned = null;
      });
      return;
    }

    // Check not scanning own QR
    final myUsername = ref.read(authProvider).user?.username;
    if (username == myUsername) {
      _showSnack("That's your own QR code!");
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) _lastScanned = null;
      });
      return;
    }

    if (widget.pickUsername) {
      // Sender-flow: hand the parsed username to the caller's explicit
      // resolve-and-select step. No automatic search, no friend request.
      Navigator.of(context).pop(username);
      return;
    }

    setState(() => _isProcessing = true);
    _controller.stop();
    _searchAndConfirm(username);
  }

  Future<void> _showAzamanIdResult(String number) async {
    final mine = normalizeAzamanNumber(ref.read(authProvider).user?.azamanId);
    if (mine != null && mine == number) {
      _showSnack(azamanIdScanFailureText(AzamanIdScanFailure.self));
      _resetScanner();
      return;
    }
    try {
      final person = await ref.read(azamanIdRepositoryProvider).lookup(number);
      if (!mounted) return;
      await AzamanSheet.showWhisper<void>(
        context,
        builder: (_) => AzamanIdScanResult(person: person),
      );
    } on AzamanIdScanError catch (e) {
      _showSnack(azamanIdScanFailureText(e.reason));
    }
    _resetScanner();
  }

  /// The audited person-identity contract lives in ONE place:
  /// recipient_discovery_service.personalQrUsername. This screen must
  /// never grow its own variant.
  String? _parseAzamanUri(String raw) => personalQrUsername(raw);

  Future<void> _searchAndConfirm(String username) async {
    final colors = ref.read(themeProvider).colors;

    try {
      final response = await apiClient.get('/friends/search?q=$username');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final users = List<Map<String, dynamic>>.from(data['users'] ?? []);

        // Find exact match
        final match = users.firstWhere(
          (u) =>
              (u['username'] as String?)?.toLowerCase() ==
              username.toLowerCase(),
          orElse: () => <String, dynamic>{},
        );

        if (match.isEmpty) {
          _showSnack('User @$username not found.');
          _resetScanner();
          return;
        }

        if (!mounted) return;

        // Show confirmation bottom sheet
        final confirmed = await _showConfirmSheet(match, colors);
        if (confirmed == true) {
          await _sendFriendRequest(match, colors);
        } else {
          _resetScanner();
        }
      } else {
        _showSnack('Failed to search user. Try again.');
        _resetScanner();
      }
    } catch (e) {
      _showSnack('Network error. Please try again.');
      _resetScanner();
    }
  }

  Future<bool?> _showConfirmSheet(
    Map<String, dynamic> user,
    AzamanColors colors,
  ) {
    final username = user['username'] ?? 'Unknown';
    final tradesCompleted = user['tradesCompleted'] ?? 0;

    // Migration note: Whisper weight — a single confirm/cancel decision on a
    // fixed-height avatar card, no scroll. AzSheetSurface supplies the surface,
    // the 28px sheetTop radius and the bottom safe-area; the old local
    // backgroundColor + 20px shape + Padding are deleted (I.8.1).
    return AzamanSheet.showWhisper<bool>(
      context,
      builder: (ctx) => AzStaggeredColumn(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                username[0].toUpperCase(),
                style: TextStyle(
                  color: colors.accent,
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '@$username',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$tradesCompleted trades completed',
            style: TextStyle(color: colors.textTertiary, fontSize: 12),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.isDark ? Colors.black : Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              child: const Text(
                'Send Friend Request',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: TextStyle(color: colors.textTertiary)),
          ),
        ],
      ),
    );
  }

  Future<void> _sendFriendRequest(
    Map<String, dynamic> user,
    AzamanColors colors,
  ) async {
    final userId = user['id'];
    if (userId == null) {
      _showSnack('Invalid user data.');
      _resetScanner();
      return;
    }

    try {
      final response = await apiClient.post('/friends/request', {
        'addresseeId': userId is int
            ? userId
            : int.tryParse(userId.toString()) ?? 0,
        'message': 'Added via QR scan',
      });

      if (response.statusCode == 200 || response.statusCode == 201) {
        HapticFeedback.heavyImpact();
        _showSnack(
          'Friend request sent to @${user['username']}!',
          isSuccess: true,
        );
        // Close scanner after success
        await Future.delayed(const Duration(seconds: 1));
        if (mounted) Navigator.pop(context);
      } else {
        final body = jsonDecode(response.body);
        _showSnack(body['message'] ?? 'Failed to send request.');
        _resetScanner();
      }
    } catch (e) {
      _showSnack('Network error sending request.');
      _resetScanner();
    }
  }

  void _resetScanner() {
    if (mounted) {
      setState(() {
        _isProcessing = false;
        _lastScanned = null;
      });
      _controller.start();
    }
  }

  void _showSnack(String msg, {bool isSuccess = false}) {
    if (!mounted) return;
    final colors = ref.read(themeProvider).colors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isSuccess ? colors.success : colors.danger,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        title: Text(
          widget.pickStore ? 'Scan a store code' : 'Scan QR Code',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.bolt_outlined, color: Colors.white70),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          // Camera feed
          MobileScanner(controller: _controller, onDetect: _onDetect),

          // Overlay with cutout
          _ScannerOverlay(colors: colors),

          // Bottom hint
          Positioned(
            bottom: 60,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _isProcessing
                      ? 'Processing...'
                      : widget.pickStore
                      ? 'Point the camera at the store QR code'
                      : 'Point camera at an Azaman QR code',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Scanner overlay with transparent cutout in the center
class _ScannerOverlay extends StatelessWidget {
  final AzamanColors colors;
  const _ScannerOverlay({required this.colors});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scanAreaSize = constraints.maxWidth * 0.7;
        final top = (constraints.maxHeight - scanAreaSize) / 2 - 40;
        final left = (constraints.maxWidth - scanAreaSize) / 2;

        return Stack(
          children: [
            // Dark overlay
            ColorFiltered(
              colorFilter: const ColorFilter.mode(
                Colors.black54,
                BlendMode.srcOut,
              ),
              child: Stack(
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.black,
                      backgroundBlendMode: BlendMode.dstOut,
                    ),
                  ),
                  Positioned(
                    top: top,
                    left: left,
                    child: Container(
                      width: scanAreaSize,
                      height: scanAreaSize,
                      decoration: BoxDecoration(
                        color: Colors.red, // Any color — will be cut out
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Corner accents
            Positioned(
              top: top,
              left: left,
              child: _CornerAccent(
                color: colors.accent,
                position: _Corner.topLeft,
              ),
            ),
            Positioned(
              top: top,
              right: left,
              child: _CornerAccent(
                color: colors.accent,
                position: _Corner.topRight,
              ),
            ),
            Positioned(
              bottom: constraints.maxHeight - top - scanAreaSize,
              left: left,
              child: _CornerAccent(
                color: colors.accent,
                position: _Corner.bottomLeft,
              ),
            ),
            Positioned(
              bottom: constraints.maxHeight - top - scanAreaSize,
              right: left,
              child: _CornerAccent(
                color: colors.accent,
                position: _Corner.bottomRight,
              ),
            ),
          ],
        );
      },
    );
  }
}

enum _Corner { topLeft, topRight, bottomLeft, bottomRight }

class _CornerAccent extends StatelessWidget {
  final Color color;
  final _Corner position;
  const _CornerAccent({required this.color, required this.position});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 30,
      height: 30,
      child: CustomPaint(
        painter: _CornerPainter(color: color, position: position),
      ),
    );
  }
}

class _CornerPainter extends CustomPainter {
  final Color color;
  final _Corner position;
  _CornerPainter({required this.color, required this.position});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();
    switch (position) {
      case _Corner.topLeft:
        path.moveTo(0, size.height * 0.6);
        path.lineTo(0, 4);
        path.quadraticBezierTo(0, 0, 4, 0);
        path.lineTo(size.width * 0.6, 0);
        break;
      case _Corner.topRight:
        path.moveTo(size.width * 0.4, 0);
        path.lineTo(size.width - 4, 0);
        path.quadraticBezierTo(size.width, 0, size.width, 4);
        path.lineTo(size.width, size.height * 0.6);
        break;
      case _Corner.bottomLeft:
        path.moveTo(0, size.height * 0.4);
        path.lineTo(0, size.height - 4);
        path.quadraticBezierTo(0, size.height, 4, size.height);
        path.lineTo(size.width * 0.6, size.height);
        break;
      case _Corner.bottomRight:
        path.moveTo(size.width * 0.4, size.height);
        path.lineTo(size.width - 4, size.height);
        path.quadraticBezierTo(
          size.width,
          size.height,
          size.width,
          size.height - 4,
        );
        path.lineTo(size.width, size.height * 0.4);
        break;
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
