// =============================================================================
// OPEN A BUSINESS — one page, three short steps.
//
//   1. What it is.   One tap, and the page moves on.
//   2. Its name and picture, on a card like the one customers will see.
//   3. Where it is and how to reach it.
//
// Only the kind and the name are needed. Everything else can wait, and says
// so. It ends in the owner's own space, where the first product is added.
//
// Only what the server keeps is asked for. The old form also asked for
// vehicle plates, cuisine, room types and opening hours, and never sent them.
//
// Someone who already owns a business is taken to it instead: the server
// answers a second registration with the first business.
// =============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:azaman/widgets/photo_frame.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_step_slides.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

const _countries = <String, String>{
  'GH': 'Ghana',
  'NG': 'Nigeria',
  'KE': 'Kenya',
  'ZA': 'South Africa',
  'TZ': 'Tanzania',
  'UG': 'Uganda',
  'RW': 'Rwanda',
  'CI': 'Côte d\'Ivoire',
  'SN': 'Senegal',
  'CM': 'Cameroon',
  'EG': 'Egypt',
  'US': 'United States',
  'GB': 'United Kingdom',
  'CA': 'Canada',
  'IN': 'India',
};

/// What a business can be: the five things the Marketplace shows.
@visibleForTesting
const businessKinds =
    <({String wire, String name, String says, IconData icon})>[
      (
        wire: 'FOOD_BEVERAGE',
        name: 'Food and drink',
        says: 'Restaurant, chop bar, bakery, café',
        icon: HugeIconsStroke.restaurant01,
      ),
      (
        wire: 'RETAIL',
        name: 'Shop',
        says: 'Clothes, groceries, phones, anything you sell',
        icon: HugeIconsStroke.shoppingBag01,
      ),
      (
        wire: 'HOSPITALITY',
        name: 'Rooms and stays',
        says: 'Hotel, guest house, short stays',
        icon: HugeIconsStroke.bed,
      ),
      (
        wire: 'LOGISTICS',
        name: 'Trips',
        says: 'Coaches, buses and seats between towns',
        icon: HugeIconsStroke.bus01,
      ),
      (
        wire: 'FUEL',
        name: 'Fuel station',
        says: 'Pumps, attendants and forecourt shop',
        icon: HugeIconsStroke.fuelStation,
      ),
    ];

/// Picks one picture; tests replace it.
@visibleForTesting
Future<File?> Function() pickBusinessPicture = _chooseLogo;
Future<File?> _chooseLogo() async {
  final picked = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    imageQuality: 85,
  );
  return picked == null ? null : File(picked.path);
}

class BusinessRegisterScreen extends ConsumerStatefulWidget {
  const BusinessRegisterScreen({super.key});

  @override
  ConsumerState<BusinessRegisterScreen> createState() =>
      _BusinessRegisterScreenState();
}

class _BusinessRegisterScreenState
    extends ConsumerState<BusinessRegisterScreen> {
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _about = TextEditingController();
  final _website = TextEditingController();
  final _email = TextEditingController();

  int _step = 0;
  String? _kind;
  String _country = 'GH';
  bool _more = false;

  File? _picture;
  bool _ownsFrame = false;

  void _releaseFrame() {
    final file = _picture;
    if (file == null || !_ownsFrame) return;
    _ownsFrame = false;
    // A pending retry may still need to read the file after token renewal.
    unawaited(
      (_sendingPicture ?? Future<String?>.value()).then(
        (_) => discardFrame(file),
      ),
    );
  }

  /// The picture on its way to the server: its address, or null when it did
  /// not arrive.
  Future<String?>? _sendingPicture;
  bool _pictureFailed = false;

  bool _opening = false;
  bool _left = false;

  /// What is wrong, beside the step it belongs to.
  String? _kindProblem;
  String? _nameProblem;
  String? _problem;

  @override
  void dispose() {
    _releaseFrame();
    for (final field in [_name, _address, _phone, _about, _website, _email]) {
      field.dispose();
    }
    super.dispose();
  }

  void _show(int step) {
    _step = step;
    final scroll = PrimaryScrollController.maybeOf(context);
    if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
  }

  void _go(int step) {
    FocusManager.instance.primaryFocus?.unfocus();
    AzamanHaptics.nav();
    setState(() => _show(step));
  }

  Future<void> _pick() async {
    final File? file;
    final frame = pickBusinessPicture == _chooseLogo;
    try {
      final picked = await pickBusinessPicture();
      if (!mounted || picked == null) return;
      file = frame ? await frameFile(context, picked, PhotoShape.logo) : picked;
    } catch (_) {
      if (mounted) setState(() => _pictureFailed = true);
      return;
    }
    if (file == null) return;
    if (!mounted) {
      if (frame) await discardFrame(file);
      return;
    }
    _releaseFrame();
    _ownsFrame = frame;
    _picture = file;
    _send(file);
  }

  void _send(File file) {
    final sending = ref
        .read(businessServiceProvider)
        .uploadBusinessImage(file, folder: 'logos')
        .then<String?>((url) => url, onError: (Object _) => null);
    setState(() {
      _pictureFailed = false;
      _sendingPicture = sending;
    });
    unawaited(
      sending.then((url) {
        // A newer picture may have taken its place meanwhile.
        if (url != null || !mounted || !identical(_sendingPicture, sending)) {
          return;
        }
        setState(() => _pictureFailed = true);
      }),
    );
  }

  void _named() {
    final name = _name.text.trim();
    if (name.length < 2) {
      setState(() => _nameProblem = 'Give it a name of at least 2 letters.');
      return;
    }
    _nameProblem = null;
    _go(2);
  }

  Future<void> _open() async {
    if (_opening) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _opening = true;
      _problem = null;
    });
    try {
      final picture = await _sendingPicture;
      if (!mounted) return;
      final said = {
        'address': _address.text.trim(),
        'phoneNumber': _phone.text.trim(),
        'description': _about.text.trim(),
        'website': _website.text.trim(),
        'contactEmail': _email.text.trim(),
      }..removeWhere((_, text) => text.isEmpty);
      final profile = await ref.read(businessServiceProvider).registerBusiness({
        'businessName': _name.text.trim(),
        'category': _kind,
        'country': _country,
        'logoUrl': ?picture,
        ...said,
      });
      if (!mounted) return;
      if (profile.isSuspended) {
        setState(() {
          _opening = false;
          _problem =
              'Your existing business is suspended. Contact support to review it. Changing the phone number will not reopen it.';
        });
        return;
      }
      AzamanHaptics.commit();
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          '${profile.businessName} is on Azaman.',
          kind: AzMessageKind.done,
        ),
      );
      // The page sees the business and leaves for it.
      ref.read(myBusinessProvider.notifier).setProfile(profile);
    } catch (error) {
      if (!mounted) return;
      final code = switch (error) {
        ApiException e => e.code ?? '',
        BusinessServiceException e => e.code ?? '',
        _ => '',
      };
      final said = plainError(error, fallback: 'Not opened yet. Try again.');
      setState(() {
        _opening = false;
        if (code == 'BANNED') {
          _problem =
              'This Azaman account is restricted. Contact support for a review. Your business phone number was not checked.';
        } else if (code.startsWith('NAME_')) {
          _nameProblem = said;
          _show(1);
        } else if (code == 'CATEGORY_NOT_AVAILABLE') {
          _kindProblem = said;
          _show(0);
        } else {
          _problem = said;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(myBusinessProvider).profile != null) {
      if (!_left) {
        _left = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.pushReplacement(AzRoutes.businessMarketDashboard);
          }
        });
      }
      return const Scaffold(body: AzLoadingRows());
    }
    return AzLeaveGuard(
      fields: [_name, _address, _phone, _about, _website, _email],
      changed: _picture != null,
      sending: _opening,
      child: AzBackLayer(
        active: _step > 0 && !_opening,
        onBack: () => _go(_step - 1),
        child: Scaffold(
          body: AzTwoToneFrame(
            title: 'Open a business',
            doodles: DoodlePage.marketplace,
            upper: (context, tone) => _question(tone),
            lower: (context, tone) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: AzStepSlides(
                step: _step,
                child: switch (_step) {
                  0 => _kinds(tone),
                  1 => _nameAndPicture(tone),
                  _ => _where(tone),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _question(AzTwoTone tone) {
    final (ask, says) = switch (_step) {
      0 => ('What do you do?', 'It decides the tools you get.'),
      1 => ('What is it called?', 'This is what customers look for.'),
      _ => (
        'Where are you?',
        'You can leave these empty and fill them in later.',
      ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AzStepBars(step: _step, steps: 3, ink: tone.upper.textPrimary),
          const SizedBox(height: 18),
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              ask,
              style: TextStyle(
                color: tone.upper.textPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            says,
            style: TextStyle(
              color: tone.upper.textSecondary,
              fontSize: 15,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  // ── 1. What it is ──────────────────────────────────────────────────────────

  Widget _kinds(AzTwoTone tone) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_kindProblem != null) _Problem(_kindProblem!, tone: tone),
      for (final kind in businessKinds) ...[
        AzFrameCard(
          key: ValueKey('kind-${kind.wire}'),
          semanticLabel: '${kind.name}. ${kind.says}',
          outline: _kind == kind.wire ? tone.lowerInk : null,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () {
            _kind = kind.wire;
            _kindProblem = null;
            _go(1);
          },
          child: ExcludeSemantics(
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: tone.lowerInk.withValues(alpha: 0.10),
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: Icon(kind.icon, size: 25, color: tone.lowerInk),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kind.name,
                        style: TextStyle(
                          color: tone.lowerInk,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        kind.says,
                        style: TextStyle(
                          color: tone.lowerSecondaryInk,
                          fontSize: 13,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  size: 18,
                  color: tone.lowerSecondaryInk,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
      ],
    ],
  );

  // ── 2. Its name and picture ────────────────────────────────────────────────

  Widget _nameAndPicture(AzTwoTone tone) {
    final kind = businessKinds.firstWhere(
      (kind) => kind.wire == _kind,
      orElse: () => businessKinds.first,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AzFrameCard(
          child: Row(
            children: [
              _pictureButton(tone, kind.icon),
              const SizedBox(width: 16),
              Expanded(
                child: ListenableBuilder(
                  listenable: _name,
                  builder: (_, _) {
                    final name = _name.text.trim();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'Your business' : name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: name.isEmpty
                                ? tone.lowerSecondaryInk
                                : tone.lowerInk,
                            fontSize: 20,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          kind.name,
                          style: TextStyle(
                            color: tone.lowerSecondaryInk,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        if (_pictureFailed) ...[
          const SizedBox(height: 10),
          _Problem(
            _picture == null
                ? 'The picture could not be opened. Choose another.'
                : 'The picture did not reach us.',
            tone: tone,
            action: _picture == null ? null : 'Send again',
            onAction: _picture == null ? null : () => _send(_picture!),
          ),
        ],
        const SizedBox(height: 14),
        _field(
          tone,
          _name,
          'Business name',
          key: const ValueKey('business-name'),
          problem: _nameProblem,
          capital: TextCapitalization.words,
          longest: 100,
          onChanged: (_) {
            if (_nameProblem != null) setState(() => _nameProblem = null);
          },
          onDone: _named,
        ),
        const SizedBox(height: 18),
        _button(tone, 'Continue', _named, key: const ValueKey('business-on')),
      ],
    );
  }

  Widget _pictureButton(AzTwoTone tone, IconData icon) {
    final picture = _picture;
    return Semantics(
      button: true,
      label: picture == null ? 'Add a picture or logo' : 'Change the picture',
      child: Material(
        key: const ValueKey('business-picture'),
        color: tone.lowerInk.withValues(alpha: 0.10),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(52),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _pick,
          child: SizedBox(
            width: 84,
            height: 84,
            child: picture == null
                ? ExcludeSemantics(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          HugeIconsStroke.imageAdd01,
                          size: 26,
                          color: tone.lowerInk,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Logo',
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            color: tone.lowerInk,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )
                : Image(
                    image: ResizeImage(
                      FileImage(picture),
                      width: pictureStep(
                        84 * MediaQuery.devicePixelRatioOf(context),
                      ),
                    ),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        Icon(icon, size: 30, color: tone.lowerInk),
                  ),
          ),
        ),
      ),
    );
  }

  // ── 3. Where it is ─────────────────────────────────────────────────────────

  Widget _where(AzTwoTone tone) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _field(
        tone,
        _address,
        'Address or landmark',
        key: const ValueKey('business-address'),
        hints: const [AutofillHints.fullStreetAddress],
        longest: 255,
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: _country,
        isExpanded: true,
        dropdownColor: Color.alphaBlend(tone.lowerCard, tone.lowerFill),
        // The dropdown does not inherit a font the way a Text does.
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: tone.lowerInk,
          fontSize: 16,
          fontWeight: FontWeight.w400,
        ),
        iconEnabledColor: tone.lowerInk,
        decoration: _decoration(tone, 'Country'),
        items: [
          for (final country in _countries.entries)
            DropdownMenuItem(value: country.key, child: Text(country.value)),
        ],
        onChanged: (value) => _country = value ?? _country,
      ),
      const SizedBox(height: 12),
      _field(
        tone,
        _phone,
        'Phone customers can call',
        key: const ValueKey('business-phone'),
        type: TextInputType.phone,
        hints: const [AutofillHints.telephoneNumber],
        longest: 20,
      ),
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('business-more'),
          style: TextButton.styleFrom(
            foregroundColor: tone.lowerInk,
            minimumSize: const Size(48, 48),
          ),
          onPressed: () => setState(() => _more = !_more),
          icon: Icon(
            _more ? HugeIconsStroke.arrowUp01 : HugeIconsStroke.arrowDown01,
            size: 18,
          ),
          label: const Text('A few words, website and email'),
        ),
      ),
      if (_more) ...[
        _field(
          tone,
          _about,
          'A few words about it',
          key: const ValueKey('business-about'),
          lines: 3,
          longest: 500,
          capital: TextCapitalization.sentences,
        ),
        const SizedBox(height: 12),
        _field(
          tone,
          _website,
          'Website',
          type: TextInputType.url,
          longest: 255,
        ),
        const SizedBox(height: 12),
        _field(
          tone,
          _email,
          'Email customers can write to',
          type: TextInputType.emailAddress,
          longest: 100,
        ),
        const SizedBox(height: 8),
      ],
      const SizedBox(height: 10),
      if (_problem != null) _Problem(_problem!, tone: tone),
      _button(
        tone,
        'Open my business',
        _open,
        key: const ValueKey('business-open'),
        busy: _opening,
      ),
      if (AppConfig.hasBusinessPortalUrl) ...[
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: tone.lowerSecondaryInk,
              minimumSize: const Size(48, 48),
            ),
            onPressed: () => launchUrl(
              Uri.parse(AppConfig.businessPortalUrl),
              mode: LaunchMode.externalApplication,
            ),
            child: const Text('Prefer a computer? Use the web dashboard'),
          ),
        ),
      ],
    ],
  );

  // ── Pieces ─────────────────────────────────────────────────────────────────

  InputDecoration _decoration(AzTwoTone tone, String label, [String? problem]) {
    OutlineInputBorder edge([Color? colour]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: colour == null
          ? BorderSide.none
          : BorderSide(color: colour, width: 1.5),
    );
    return InputDecoration(
      labelText: label,
      errorText: problem,
      errorMaxLines: 3,
      counterText: '',
      labelStyle: TextStyle(color: tone.lowerSecondaryInk, fontSize: 15),
      floatingLabelStyle: TextStyle(color: tone.lowerInk, fontSize: 15),
      errorStyle: TextStyle(color: tone.lowerInk, fontSize: 13, height: 1.35),
      filled: true,
      fillColor: tone.lowerCard,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: edge(),
      enabledBorder: edge(),
      disabledBorder: edge(),
      focusedBorder: edge(tone.lowerInk),
      errorBorder: edge(tone.lower.danger),
      focusedErrorBorder: edge(tone.lower.danger),
    );
  }

  Widget _field(
    AzTwoTone tone,
    TextEditingController controller,
    String label, {
    Key? key,
    String? problem,
    int lines = 1,
    int? longest,
    TextInputType? type,
    TextCapitalization capital = TextCapitalization.none,
    List<String>? hints,
    ValueChanged<String>? onChanged,
    VoidCallback? onDone,
  }) => TextField(
    key: key,
    controller: controller,
    enabled: !_opening,
    maxLines: lines,
    maxLength: longest,
    keyboardType: type,
    textCapitalization: capital,
    autofillHints: hints,
    textInputAction: onDone == null ? null : TextInputAction.next,
    onChanged: onChanged,
    onSubmitted: onDone == null ? null : (_) => onDone(),
    cursorColor: tone.lowerInk,
    style: TextStyle(color: tone.lowerInk, fontSize: 16),
    decoration: _decoration(tone, label, problem),
  );

  Widget _button(
    AzTwoTone tone,
    String label,
    VoidCallback onTap, {
    Key? key,
    bool busy = false,
  }) => ElevatedButton(
    key: key,
    onPressed: busy ? null : onTap,
    style: ElevatedButton.styleFrom(
      minimumSize: const Size.fromHeight(54),
      backgroundColor: tone.lowerInk,
      foregroundColor: tone.lowerFill,
      disabledBackgroundColor: tone.lowerInk,
      disabledForegroundColor: tone.lowerFill,
      elevation: 0,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(40)),
    ),
    child: busy
        ? AzTurning(color: tone.lowerFill, label: 'Opening your business')
        : Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
  );
}

class _Problem extends StatelessWidget {
  const _Problem(this.text, {required this.tone, this.action, this.onAction});

  final String text;
  final AzTwoTone tone;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      child: Row(
        children: [
          Icon(HugeIconsStroke.alert02, size: 20, color: tone.lowerInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: tone.lowerInk,
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (action != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: tone.lowerInk),
              onPressed: onAction,
              child: Text(action!),
            ),
        ],
      ),
    ),
  );
}
