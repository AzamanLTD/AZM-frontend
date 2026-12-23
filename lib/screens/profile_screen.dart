// =============================================================================
// PROFILE — the one place a person opens "me"
//
// Every way in (the Home avatar, the side drawer's photo and "Profile" row,
// Settings, search, deep links to /profile and /profile/edit) lands here.
//
// Two tones, like Home and Settings:
//   upper  a large squircle photo with its camera badge (the whole photo is
//          the tap target), name and handle, the Azaman ID with copy and a QR
//          that opens the ID card, real figures, and the actions that matter
//          (Edit profile, Share);
//   lower  Highlights, then your activity (orders, bookings, saved, rewards),
//          account, preferences and a door to every setting.
//
// Rules held here:
//   * every figure is the server's; unknown reads "—", never 0;
//   * nothing shows as saved before the server confirms (the photo and the
//     edit sheet update only after the answer);
//   * no balance, spend or USDC appears on the page;
//   * squircle avatar, no glow, Hugeicons, 48dp targets, text that wraps, and
//     the page ends above the floating nav band (the frame's clearance).
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/azaman_id/azaman_id_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/saved_businesses_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/kyc_verification_screen.dart';
import 'package:azaman/screens/settings_screen.dart';
import 'package:azaman/screens/story_highlights_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, this.client, this.pickPhoto});

  /// Test seams. Production leaves both null: the shared client and the
  /// phone's gallery.
  final ApiClient? client;
  final Future<XFile?> Function()? pickPhoto;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _loaded = false;
  String? _error;

  String _displayName = '';
  String _username = '';
  String _email = '';
  String _bio = '';
  String _phone = '';
  String? _avatarUrl;
  String _azamanId = '';

  /// Null until the friends list has really loaded (never a guessed 0).
  int? _friendCount;

  bool _isUploadingAvatar = false;
  final ImagePicker _picker = ImagePicker();
  ApiClient get _api => widget.client ?? apiClient;

  /// Bumped by every confirmed upload, so a profile read that started before
  /// it cannot put the old photo back.
  int _photoRevision = 0;

  @override
  void initState() {
    super.initState();
    _fetchProfile();
    _fetchFriends();
  }

  Future<void> _fetchProfile() async {
    final auth = ref.read(authProvider);
    final owner = auth.user?.id;
    final photoRevision = _photoRevision;
    try {
      final response = await _api.get('/users/profile');
      if (!mounted || auth.user?.id != owner) return;
      final data = jsonDecode(response.body);
      final user = data['data'] ?? data['user'] ?? data;
      setState(() {
        _displayName = (user['displayName'] ?? user['username'] ?? '')
            .toString();
        _username = (user['username'] ?? '').toString();
        _email = (user['email'] ?? '').toString();
        _azamanId = (user['azamanId'] ?? '').toString();
        _bio = (user['bio'] ?? '').toString();
        _phone = (user['phoneNumber'] ?? user['phone'] ?? '').toString();
        if (photoRevision == _photoRevision) {
          // The server's field is `profilePictureUrl`.
          _avatarUrl = (user['profilePictureUrl'] ?? user['avatarUrl'])
              ?.toString();
        }
        _loaded = true;
        _error = null;
      });
      // Home and the drawer show the same photo as this page.
      final photo = _avatarUrl;
      if (owner != null && photo != null) {
        auth.updateProfilePicture(owner, photo);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load your profile. Pull to retry.');
      }
    }
  }

  /// The friends figure is the server's own list length. A failed, refused or
  /// malformed answer leaves it unknown ("—"); it is never a guessed 0.
  Future<void> _fetchFriends() async {
    try {
      final response = await _api.get('/friends');
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body);
      final list = data is Map ? data['friends'] : null;
      if (list is! List || !mounted) return;
      setState(() => _friendCount = list.length);
    } catch (_) {
      // Stays unknown.
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(azamanIdProvider);
    ref.invalidate(storyHighlightProvider);
    await Future.wait([_fetchProfile(), _fetchFriends()]);
  }

  Future<void> _submitProfileEdit({
    required String displayName,
    required String bio,
    required String phone,
  }) async {
    final owner = ref.read(authProvider).user?.id;
    if (!_loaded || owner == null) return;
    final changes = {
      if (displayName != _displayName) 'displayName': displayName,
      if (bio != _bio) 'bio': bio,
      if (phone != _phone) 'phoneNumber': phone,
    };
    if (changes.isEmpty) return;
    try {
      await _api.put('/users/profile', changes);
      if (!mounted || ref.read(authProvider).user?.id != owner) return;
      if (changes.containsKey('displayName')) {
        ref.read(authProvider).updateDisplayName(owner, displayName);
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Profile updated')));
      _fetchProfile();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Nothing was changed.')),
        );
      }
    }
  }

  Future<void> _pickAndUploadAvatar() async {
    if (_isUploadingAvatar) return;
    final colors = ref.read(themeProvider).colors;
    // Held past the awaits: the page may be closed before the upload ends, and
    // Home must still get the new photo.
    final auth = ref.read(authProvider);
    final owner = auth.user?.id;
    try {
      final pick = widget.pickPhoto;
      final XFile? picked = pick != null
          ? await pick()
          : await _picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 85,
              maxWidth: 1024,
            );
      if (picked == null || !mounted || auth.user?.id != owner) return;

      HapticFeedback.lightImpact();
      setState(() => _isUploadingAvatar = true);

      final uri = Uri.parse('${ApiClient.baseUrl}/users/profile/avatar');
      final request = http.MultipartRequest('POST', uri);
      // The server takes a photo only when both its name and its declared type
      // are an image's. Without a type the part goes out as
      // application/octet-stream and is refused.
      final path = picked.path.toLowerCase();
      final (ext, subtype) = path.endsWith('.png')
          ? ('png', 'png')
          : path.endsWith('.webp')
          ? ('webp', 'webp')
          : ('jpg', 'jpeg');
      request.files.add(
        http.MultipartFile.fromBytes(
          'avatar',
          await picked.readAsBytes(),
          filename: 'avatar.$ext',
          contentType: MediaType('image', subtype),
        ),
      );
      final response = await _api.multipart('/users/profile/avatar', request);

      Map<String, dynamic> data;
      try {
        data = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        throw Exception(
          'Server returned unexpected response (${response.statusCode})',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          data['message']?.toString() ??
              'Upload failed (${response.statusCode})',
        );
      }
      final newUrl =
          (data['data']?['profilePictureUrl'] ?? data['profilePictureUrl'])
              ?.toString();
      if (newUrl == null || newUrl.isEmpty) {
        throw Exception('The server did not confirm the photo.');
      }

      // Propagate to Home, the drawer and Settings, even when this page has
      // been closed. Another account's session is left alone.
      if (owner != null) auth.updateProfilePicture(owner, newUrl);
      if (!mounted) return;
      if (auth.user?.id != owner) {
        setState(() => _isUploadingAvatar = false);
        return;
      }
      setState(() {
        _photoRevision++;
        _avatarUrl = newUrl;
        _isUploadingAvatar = false;
      });
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Photo updated')));
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not update photo: ${e.toString().replaceFirst("Exception: ", "")}',
            ),
            backgroundColor: colors.danger,
          ),
        );
      }
    }
  }

  void _showEditSheet() {
    if (!_loaded) return;
    final colors = ref.read(themeProvider).colors;
    final nameCtrl = TextEditingController(text: _displayName);
    final bioCtrl = TextEditingController(text: _bio);
    final phoneCtrl = TextEditingController(text: _phone);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          16,
          24,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Edit profile',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 18),
            _field(
              colors,
              nameCtrl,
              'Display name',
              HugeIconsStroke.user,
              maxLength: 50,
            ),
            const SizedBox(height: 12),
            _field(
              colors,
              bioCtrl,
              'Bio',
              HugeIconsStroke.pencilEdit02,
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            _field(colors, phoneCtrl, 'Phone', HugeIconsStroke.call),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                key: const ValueKey('profile-edit-save'),
                onPressed: () {
                  Navigator.pop(ctx);
                  _submitProfileEdit(
                    displayName: nameCtrl.text.trim(),
                    bio: bioCtrl.text.trim(),
                    phone: phoneCtrl.text.trim(),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: colors.textPrimary,
                  foregroundColor: colors.isDark ? Colors.black : Colors.white,
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'Save changes',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    AzamanColors colors,
    TextEditingController controller,
    String hint,
    IconData icon, {
    int maxLines = 1,
    int? maxLength,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      maxLength: maxLength,
      style: TextStyle(color: colors.textPrimary, fontSize: 15),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: colors.textTertiary),
        prefixIcon: Icon(icon, color: colors.textSecondary, size: 20),
        filled: true,
        fillColor: colors.card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  void _openShare() {
    final number = normalizeAzamanNumber(_azamanId);
    if (number == null) return;
    AzamanSheet.showWhisper<void>(
      context,
      builder: (_) => AzamanIdShareSheet(number: number),
    );
  }

  void _openIdCard() {
    AzamanHaptics.nav();
    pushWithVerticalTransition(context, const AzamanIdScreen());
  }

  @override
  Widget build(BuildContext context) {
    final seal = ref.watch(azamanIdProvider).asData?.value.seal;
    final memberSince = ref.watch(azamanIdProvider).asData?.value.memberSince;
    return AzTwoToneFrame(
      title: 'Profile',
      scrollKey: const ValueKey('profile-scroll'),
      doodles: DoodlePage.home,
      onRefresh: _refresh,
      actions: [
        AzFrameIconButton(
          key: const ValueKey('profile-settings'),
          icon: HugeIconsStroke.settings02,
          label: 'Settings',
          onTap: () => context.push(AzRoutes.settings),
        ),
      ],
      upper: (context, tone) => _Upper(
        tone: tone,
        loaded: _loaded,
        error: _error,
        name: _displayName.isNotEmpty ? _displayName : _username,
        username: _username,
        bio: _bio,
        avatarUrl: _avatarUrl,
        azamanId: _azamanId,
        seal: seal,
        friendCount: _friendCount,
        memberSince: memberSince,
        uploading: _isUploadingAvatar,
        onPhoto: _pickAndUploadAvatar,
        onEdit: _showEditSheet,
        onShare: _openShare,
        onIdCard: _openIdCard,
        onVerify: () =>
            pushWithVerticalTransition(context, const KycVerificationScreen()),
        onRetry: _refresh,
      ),
      lower: (context, tone) => _Lower(
        tone: tone,
        email: _email,
        phone: _phone,
        seal: seal,
        onEdit: _showEditSheet,
      ),
    );
  }
}

// ── Upper tone ───────────────────────────────────────────────────────────────

class _Upper extends StatelessWidget {
  const _Upper({
    required this.tone,
    required this.loaded,
    required this.error,
    required this.name,
    required this.username,
    required this.bio,
    required this.avatarUrl,
    required this.azamanId,
    required this.seal,
    required this.friendCount,
    required this.memberSince,
    required this.uploading,
    required this.onPhoto,
    required this.onEdit,
    required this.onShare,
    required this.onIdCard,
    required this.onVerify,
    required this.onRetry,
  });

  final AzTwoTone tone;
  final bool loaded;
  final String? error;
  final String name;
  final String username;
  final String bio;
  final String? avatarUrl;
  final String azamanId;
  final AzamanIdSeal? seal;
  final int? friendCount;
  final DateTime? memberSince;
  final bool uploading;
  final VoidCallback onPhoto;
  final VoidCallback onEdit;
  final VoidCallback onShare;
  final VoidCallback onIdCard;
  final VoidCallback onVerify;
  final Future<void> Function() onRetry;

  static const double _photo = 96;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final shownName = name.isEmpty ? '—' : name;
    final handle = username.isEmpty ? '—' : '@$username';
    final verified = seal == AzamanIdSeal.verified;
    final number = normalizeAzamanNumber(azamanId);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null && !loaded) ...[
            _ErrorStrip(tone: tone, message: error!, onRetry: onRetry),
            const SizedBox(height: 14),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Semantics(
                button: true,
                label: 'Change profile photo',
                excludeSemantics: true,
                child: ScaleTap(
                  key: const ValueKey('profile-photo'),
                  onTap: uploading ? null : onPhoto,
                  child: SizedBox(
                    width: _photo + 6,
                    height: _photo + 6,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          child: AzamanIdAvatar(
                            url: avatarUrl,
                            name: name.isEmpty ? null : name,
                            size: _photo,
                            ink: c.textPrimary,
                          ),
                        ),
                        if (uploading)
                          Positioned.fill(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                right: 6,
                                bottom: 6,
                              ),
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  shape: ContinuousRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      _photo * 0.36,
                                    ),
                                  ),
                                ),
                                child: const Center(
                                  child: SizedBox(
                                    width: 26,
                                    height: 26,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: ShapeDecoration(
                              color: c.textPrimary,
                              shape: ContinuousRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: tone.upperFill,
                                  width: 3,
                                ),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              HugeIconsSolid.camera01,
                              size: 18,
                              color: tone.upperFill,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            shownName,
                            key: const ValueKey('profile-name'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 24,
                              height: 1.12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        if (verified) ...[
                          const SizedBox(width: 6),
                          Icon(
                            HugeIconsSolid.checkmarkBadge02,
                            size: 20,
                            color: c.success,
                            semanticLabel: 'Verified',
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      handle,
                      key: const ValueKey('profile-handle'),
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _IdChip(
                      tone: tone,
                      number: number ?? (azamanId.isEmpty ? null : azamanId),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _Bio(tone: tone, bio: bio, loaded: loaded, onEdit: onEdit),
          const SizedBox(height: 18),
          _Stats(
            tone: tone,
            friends: friendCount,
            memberSince: memberSince,
            seal: seal,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _PillAction(
                  key: const ValueKey('profile-edit'),
                  icon: HugeIconsStroke.pencilEdit02,
                  label: 'Edit profile',
                  fill: c.textPrimary,
                  ink: tone.upperFill,
                  onTap: onEdit,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PillAction(
                  key: const ValueKey('profile-share'),
                  icon: HugeIconsStroke.share01,
                  label: 'Share',
                  fill: tone.chipFill,
                  ink: c.textPrimary,
                  onTap: number == null ? null : onShare,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _IdCardTile(
            tone: tone,
            number: number,
            seal: seal,
            onOpen: onIdCard,
            onVerify: onVerify,
          ),
        ],
      ),
    );
  }
}

class _IdChip extends StatelessWidget {
  const _IdChip({required this.tone, required this.number});
  final AzTwoTone tone;
  final String? number;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final text = number ?? '—';
    return Semantics(
      button: number != null,
      label: number == null ? 'Azaman ID unknown' : 'Copy Azaman ID $number',
      excludeSemantics: true,
      child: Material(
        color: tone.chipFill,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('profile-id-chip'),
          onTap: number == null
              ? null
              : () {
                  Clipboard.setData(ClipboardData(text: number!));
                  HapticFeedback.selectionClick();
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Text('Copied $number'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                if (number != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    HugeIconsStroke.copy01,
                    size: 14,
                    color: c.textSecondary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Bio extends StatelessWidget {
  const _Bio({
    required this.tone,
    required this.bio,
    required this.loaded,
    required this.onEdit,
  });
  final AzTwoTone tone;
  final String bio;
  final bool loaded;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    if (bio.trim().isNotEmpty) {
      return Text(
        bio.trim(),
        key: const ValueKey('profile-bio'),
        style: TextStyle(color: c.textPrimary, fontSize: 15, height: 1.4),
      );
    }
    if (!loaded) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        key: const ValueKey('profile-add-bio'),
        behavior: HitTestBehavior.opaque,
        onTap: onEdit,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(HugeIconsStroke.plusSign, size: 16, color: c.textSecondary),
              const SizedBox(width: 6),
              Text(
                'Add a short bio',
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({
    required this.tone,
    required this.friends,
    required this.memberSince,
    required this.seal,
  });
  final AzTwoTone tone;
  final int? friends;
  final DateTime? memberSince;
  final AzamanIdSeal? seal;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final sealWord = switch (seal) {
      AzamanIdSeal.verified => 'Verified',
      AzamanIdSeal.pending => 'In review',
      AzamanIdSeal.rejected => 'Retry',
      AzamanIdSeal.unverified => 'Not yet',
      null => '—',
    };
    Widget cell(String value, String label, {Key? key}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          key: key,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    Widget divider() => Container(
      width: 1,
      height: 30,
      color: c.textPrimary.withValues(alpha: 0.10),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tone.chipFill,
        shape: const ContinuousRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
      ),
      child: Row(
        children: [
          cell(
            friends == null ? '—' : '$friends',
            'Friends',
            key: const ValueKey('profile-stat-friends'),
          ),
          divider(),
          cell(
            azamanIdMemberSince(memberSince),
            'Member since',
            key: const ValueKey('profile-stat-since'),
          ),
          divider(),
          cell(sealWord, 'Identity', key: const ValueKey('profile-stat-seal')),
        ],
      ),
    );
  }
}

class _PillAction extends StatelessWidget {
  const _PillAction({
    super.key,
    required this.icon,
    required this.label,
    required this.fill,
    required this.ink,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color fill;
  final Color ink;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Material(
          color: fill,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    AzamanHaptics.nav();
                    onTap!();
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: ink),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Azaman ID as a tile: a real QR on its own white plate, the number and
/// the identity-check line, one tap to the full card. When the check is not
/// done, the line is the way to finish it.
class _IdCardTile extends StatelessWidget {
  const _IdCardTile({
    required this.tone,
    required this.number,
    required this.seal,
    required this.onOpen,
    required this.onVerify,
  });
  final AzTwoTone tone;
  final String? number;
  final AzamanIdSeal? seal;
  final VoidCallback onOpen;
  final VoidCallback onVerify;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final needsCheck =
        seal == AzamanIdSeal.unverified || seal == AzamanIdSeal.rejected;
    final line = switch (seal) {
      AzamanIdSeal.verified => 'Identity verified',
      AzamanIdSeal.pending => 'Identity check in review',
      AzamanIdSeal.rejected => 'Identity check needs another try',
      AzamanIdSeal.unverified => 'Verify your identity to unlock limits',
      null => 'Identity check status unknown',
    };
    return Material(
      color: tone.chipFill,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            key: const ValueKey('profile-id-card'),
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: ShapeDecoration(
                      color: Colors.white,
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    child: number == null
                        ? SizedBox(
                            width: 64,
                            height: 64,
                            child: Center(
                              child: Text(
                                '—',
                                style: TextStyle(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  fontSize: 22,
                                ),
                              ),
                            ),
                          )
                        : AzamanIdQr(number: number, size: 64),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Azaman ID card',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Show or scan to connect',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    size: 18,
                    color: c.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.5,
            color: c.textPrimary.withValues(alpha: 0.10),
          ),
          InkWell(
            key: const ValueKey('profile-identity-line'),
            onTap: needsCheck ? onVerify : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      seal == AzamanIdSeal.verified
                          ? HugeIconsSolid.checkmarkBadge02
                          : HugeIconsStroke.shield01,
                      size: 20,
                      color: switch (seal) {
                        AzamanIdSeal.verified => c.success,
                        AzamanIdSeal.pending => c.warning,
                        AzamanIdSeal.rejected => c.danger,
                        _ => c.textSecondary,
                      },
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        line,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (needsCheck)
                      Text(
                        'Verify',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorStrip extends StatelessWidget {
  const _ErrorStrip({
    required this.tone,
    required this.message,
    required this.onRetry,
  });
  final AzTwoTone tone;
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    return Material(
      color: tone.chipFill,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onRetry,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(
                  HugeIconsStroke.wifiDisconnected01,
                  size: 18,
                  color: c.danger,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(color: c.textPrimary, fontSize: 13),
                  ),
                ),
                Text(
                  'Retry',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Lower tone ───────────────────────────────────────────────────────────────

class _Lower extends ConsumerWidget {
  const _Lower({
    required this.tone,
    required this.email,
    required this.phone,
    required this.seal,
    required this.onEdit,
  });
  final AzTwoTone tone;
  final String email;
  final String phone;
  final AzamanIdSeal? seal;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedBusinessesProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzRowGroupTitle('Highlights', tone: tone),
          _Highlights(tone: tone),
          AzRowGroupTitle('Your activity', tone: tone),
          AzRowGroup(
            tone: tone,
            children: [
              AzRow(
                key: const ValueKey('profile-row-orders'),
                tone: tone,
                icon: HugeIconsStroke.shoppingBag01,
                title: 'Orders',
                subtitle: 'Food, shop and fuel orders',
                onTap: () => context.push(AzRoutes.ordersBookingsTab('orders')),
              ),
              AzRow(
                key: const ValueKey('profile-row-bookings'),
                tone: tone,
                icon: HugeIconsStroke.calendar03,
                title: 'Bookings',
                subtitle: 'Stays, tables and rides',
                onTap: () =>
                    context.push(AzRoutes.ordersBookingsTab('reservations')),
              ),
              AzRow(
                key: const ValueKey('profile-row-saved'),
                tone: tone,
                icon: HugeIconsStroke.bookmark01,
                title: 'Saved places',
                subtitle: 'Stores and spots you saved',
                trailingText: saved.isEmpty ? null : '${saved.length}',
                onTap: () => context.push(AzRoutes.savedBusinesses),
              ),
              AzRow(
                key: const ValueKey('profile-row-rewards'),
                tone: tone,
                icon: HugeIconsStroke.gift,
                title: 'Refer & Earn',
                subtitle: 'Invite friends, earn rewards',
                onTap: () => SettingsDestination.refer.open(context),
              ),
            ],
          ),
          AzRowGroupTitle('Account', tone: tone),
          AzRowGroup(
            tone: tone,
            children: [
              AzRow(
                key: const ValueKey('profile-row-email'),
                tone: tone,
                icon: HugeIconsStroke.mail01,
                title: 'Email',
                subtitle: email.isEmpty ? '—' : email,
              ),
              AzRow(
                key: const ValueKey('profile-row-phone'),
                tone: tone,
                icon: HugeIconsStroke.call,
                title: 'Phone',
                subtitle: phone.isEmpty ? 'Add a number' : phone,
                onTap: onEdit,
              ),
              AzRow(
                tone: tone,
                icon: SettingsDestination.accounts.icon,
                title: SettingsDestination.accounts.title,
                subtitle: SettingsDestination.accounts.subtitle,
                onTap: () => SettingsDestination.accounts.open(context),
              ),
              AzRow(
                tone: tone,
                icon: SettingsDestination.security.icon,
                title: SettingsDestination.security.title,
                subtitle: SettingsDestination.security.subtitle,
                onTap: () => SettingsDestination.security.open(context),
              ),
            ],
          ),
          AzRowGroupTitle('Preferences', tone: tone),
          AzRowGroup(
            tone: tone,
            children: [
              AzRow(
                tone: tone,
                icon: SettingsDestination.theme.icon,
                title: 'Appearance',
                subtitle: 'Theme and card colour',
                onTap: () => SettingsDestination.theme.open(context),
              ),
              AzRow(
                key: const ValueKey('profile-row-notifications'),
                tone: tone,
                icon: HugeIconsStroke.notification01,
                title: 'Notifications',
                subtitle: 'What reaches your phone',
                onTap: () => context.push(AzRoutes.notificationPreferences),
              ),
              AzRow(
                key: const ValueKey('profile-row-all-settings'),
                tone: tone,
                icon: HugeIconsStroke.settings02,
                title: 'All settings',
                subtitle: 'Privacy, security, help and more',
                onTap: () => context.push(AzRoutes.settings),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Highlights: a "New" tile first, then each collection as a squircle cover.
class _Highlights extends ConsumerWidget {
  const _Highlights({required this.tone});
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = tone.lower;
    final async = ref.watch(storyHighlightProvider);
    final list = async.asData?.value ?? const <Map<String, dynamic>>[];

    Widget tile({
      required String label,
      required Widget child,
      required VoidCallback onTap,
      Key? key,
    }) {
      return Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: ScaleTap(
          key: key,
          onTap: onTap,
          child: SizedBox(
            width: 76,
            child: Column(
              children: [
                child,
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget squircle(Widget inner) => ClipPath(
      clipper: const ShapeBorderClipper(
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(26)),
        ),
      ),
      child: SizedBox(width: 68, height: 68, child: inner),
    );

    void open() {
      AzamanHaptics.nav();
      context.push(AzRoutes.storyHighlights);
    }

    return SizedBox(
      height: 104,
      child: ListView(
        key: const ValueKey('profile-highlights'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        children: [
          tile(
            key: const ValueKey('profile-highlight-new'),
            label: 'New',
            onTap: open,
            child: squircle(
              ColoredBox(
                color: tone.lowerCard,
                child: Icon(
                  HugeIconsStroke.add01,
                  color: c.textPrimary,
                  size: 26,
                ),
              ),
            ),
          ),
          if (list.isEmpty && async.hasValue)
            Padding(
              padding: const EdgeInsets.only(left: 14, right: 8, bottom: 28),
              child: SizedBox(
                width: 200,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Keep your best stories on your profile.',
                    style: TextStyle(
                      color: tone.lowerSecondaryInk,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ),
          for (final h in list) ...[
            const SizedBox(width: 12),
            tile(
              label: h['title']?.toString() ?? '',
              onTap: open,
              child: squircle(() {
                final items = (h['items'] as List? ?? const []);
                final url = items.isNotEmpty
                    ? ((items.first as Map?) ?? const {})['mediaUrl']
                          ?.toString()
                    : h['coverUrl']?.toString();
                final fallback = ColoredBox(
                  color: tone.lowerCard,
                  child: Icon(
                    HugeIconsStroke.image02,
                    color: tone.lowerSecondaryInk,
                    size: 24,
                  ),
                );
                if (url == null || url.isEmpty) return fallback;
                return AzamanNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => fallback,
                );
              }()),
            ),
          ],
        ],
      ),
    );
  }
}
