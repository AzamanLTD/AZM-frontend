// lib/business_place/place_screen.dart
// =============================================================================
// YOUR PLACE: what customers see of a business before they buy anything. Its
// picture and name on top, at most one line saying what is missing, its
// branches, and one switch to close for now. Everything else is one tap down.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/widgets/photo_frame.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_place/branch_screen.dart';
import 'package:azaman/business_place/hours_screen.dart';
import 'package:azaman/business_place/papers_screen.dart';
import 'package:azaman/business_place/place_data.dart';
import 'package:azaman/business_place/place_steps.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class PlaceScreen extends ConsumerStatefulWidget {
  const PlaceScreen({super.key, required this.businessId, this.choosePicture});

  final String businessId;

  /// Stands in for the phone's gallery in tests.
  final PicturePicker? choosePicture;

  @override
  ConsumerState<PlaceScreen> createState() => _PlaceScreenState();
}

class _PlaceScreenState extends ConsumerState<PlaceScreen> {
  bool _more = false;

  /// What is being saved: a field, "pause" or "picture".
  String? _saving;

  String get _id => widget.businessId;

  Future<void> _refresh() async {
    readPlaceAgain(ref, _id);
    try {
      await ref.read(placeProvider(_id).future);
    } catch (_) {
      // The page says it.
    }
  }

  void _go(Widget page) => pushWithHorizontalTransition<void>(context, page);

  Future<void> _act(
    String what,
    Future<void> Function(PlaceApi api) act,
    String done,
  ) async {
    if (_saving != null) return;
    setState(() => _saving = what);
    try {
      await act(ref.read(placeApiProvider(_id)));
      if (mounted) {
        AzamanHaptics.confirm();
        say(context, done);
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return;
    await _refresh();
    if (mounted) setState(() => _saving = null);
  }

  Future<void> _open(Place p, bool open) async {
    if (!open) {
      final yes = await AzamanConfirmSheet.show(
        context,
        title: 'Close for now?',
        message:
            'New customers cannot find you, order or book until you open '
            'again. Orders and bookings you already have go on.',
        confirmLabel: 'Close for now',
        cancelLabel: 'Stay open',
      );
      if (yes != true || !mounted) return;
    }
    await _act(
      'pause',
      (api) => api.close(!open),
      open ? 'You are open again.' : 'Closed for now.',
    );
  }

  /// The logo or the wide picture: which one is asked, then it is chosen.
  Future<void> _picture() async {
    final workplace = widget.businessId;
    bool allowed() =>
        mounted &&
        widget.businessId == workplace &&
        ref.read(placeProvider(workplace)).valueOrNull?.mayChange == true;
    if (_saving != null) return;
    final field = await AzamanSheet.showWhisper<String>(
      context,
      builder: (sheet) => Consumer(
        builder: (sheet, ref, _) {
          final look = SettingsLook.of(AzTwoTone.of(ref.watch(themeProvider)));
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsRow(
                  key: const ValueKey('picture-logo'),
                  look: look,
                  icon: HugeIconsStroke.store01,
                  title: 'Your logo',
                  subtitle: 'The small picture beside your name',
                  onTap: () => Navigator.of(sheet).pop('logoUrl'),
                ),
                SettingsRow(
                  key: const ValueKey('picture-cover'),
                  look: look,
                  icon: HugeIconsStroke.image01,
                  title: 'The wide picture',
                  subtitle: 'The one across the top of your page',
                  onTap: () => Navigator.of(sheet).pop('coverPhotoUrl'),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (field == null || !mounted) return;
    final picked = await (widget.choosePicture ?? pickPicture)();
    if (picked == null || !mounted) return;
    final file = await frameFile(
      context,
      picked,
      field == 'logoUrl' ? PhotoShape.logo : PhotoShape.banner,
    );
    if (file == null) return;
    try {
      if (!allowed()) return;
      await _act('picture', (api) async {
        final url = await api.picture(file, folder: 'logos');
        if (!allowed()) throw StateError('Workplace access changed.');
        await api.change({field: url});
      }, 'The picture is on.');
    } finally {
      await discardFrame(file);
    }
  }

  void _fact(
    String title,
    String asks,
    String label,
    String field,
    String? now, {
    int least = 0,
    int lines = 1,
    TextInputType? keyboard,
    TextCapitalization capitals = TextCapitalization.sentences,
    String? under,
  }) => _go(
    FactStep(
      businessId: _id,
      title: title,
      asks: asks,
      label: label,
      under: under,
      now: now,
      least: least,
      lines: lines,
      keyboard: keyboard,
      capitals: capitals,
      send: (api, typed) => api.change({field: typed}),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(placeProvider(_id));
    final p = read.valueOrNull;
    if (p == null) {
      return SettingsPage(
        title: 'Your place',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: read.hasError
              ? SettingsProblem(
                  tone: tone,
                  text: plainError(read.error),
                  onRetry: _refresh,
                )
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: AzTurning(size: 26)),
                ),
        ),
      );
    }
    final seesBranches = p.mayBranches || p.mayTables;
    final branches = seesBranches ? ref.watch(branchesProvider(_id)) : null;
    return SettingsPage(
      title: p.name,
      scrollKey: const PageStorageKey('business-place'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _Face(
        place: p,
        look: look,
        busy: _saving == 'picture',
        onTap: p.mayChange ? _picture : null,
      ),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          ?_missing(p, branches?.valueOrNull, look),
          if (branches != null) _branches(tone, look, p, branches),
          if (p.mayChange) ...[
            const SizedBox(height: 14),
            SettingsCard(
              tone: tone,
              children: [
                SettingsSwitchRow(
                  key: const ValueKey('place-open'),
                  look: look,
                  tone: tone,
                  icon: HugeIconsStroke.store01,
                  title: 'Open for customers',
                  subtitle: p.paused
                      ? 'Closed for now: nobody can find you, order or book'
                      : null,
                  value: !p.paused,
                  saving: _saving == 'pause',
                  onChanged: (on) => _open(p, on),
                ),
                if (p.serves) ...[
                  SettingsSwitchRow(
                    key: const ValueKey('place-codes'),
                    look: look,
                    tone: tone,
                    icon: HugeIconsStroke.qrCode,
                    title: 'Guests order from their table',
                    subtitle: 'With the code on it',
                    value: p.tableCodes,
                    saving: _saving == 'codes',
                    onChanged: (on) => _act(
                      'codes',
                      (api) => api.change({'selfServiceDineIn': on}),
                      on ? 'Table codes are on.' : 'Table codes are off.',
                    ),
                  ),
                  SettingsSwitchRow(
                    key: const ValueKey('place-bookings'),
                    look: look,
                    tone: tone,
                    icon: HugeIconsStroke.calendar03,
                    title: 'Guests book a table ahead',
                    value: p.tableBookings,
                    saving: _saving == 'bookings',
                    onChanged: (on) => _act(
                      'bookings',
                      (api) => api.change({'acceptsReservations': on}),
                      on ? 'Guests can book.' : 'No more bookings.',
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            _facts(tone, look, p),
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  /// The first thing that keeps customers away, and only that one.
  Widget? _missing(Place p, List<Branch>? all, SettingsLook look) {
    final running = [
      for (final b in all ?? const <Branch>[])
        if (b.running) b,
    ];
    final noPin = running.where((b) => !b.onMap).firstOrNull;
    final noHours = running.where((b) => b.week.isEmpty).firstOrNull;
    final (IconData, String, String, VoidCallback)? one =
        p.mayBranches && all != null && running.isEmpty
        ? (
            HugeIconsStroke.location01,
            'Say where you are',
            'People near you cannot find you yet',
            () => _go(
              WhereSteps.add(
                businessId: _id,
                word: p.branchWord,
                first: all.isEmpty,
              ),
            ),
          )
        : p.mayBranches && noPin != null
        ? (
            HugeIconsStroke.location01,
            'Put ${noPin.name} on the map',
            'People near it cannot find it yet',
            () => _go(
              WhereSteps.correct(
                businessId: _id,
                word: p.branchWord,
                branch: noPin,
              ),
            ),
          )
        : p.mayBranches && noHours != null
        ? (
            HugeIconsStroke.clock01,
            'Say when you are open',
            'Customers cannot see it yet',
            () => _go(
              DayStep(businessId: _id, branch: noHours, day: weekDays.first),
            ),
          )
        : p.mayChange && p.logo == null
        ? (
            HugeIconsStroke.image01,
            'Add your logo',
            'So people know you at once',
            _picture,
          )
        : p.isOwner && p.checked == Checked.refused
        ? (
            HugeIconsStroke.alert02,
            'Send a paper again',
            'Something was wrong with one of them',
            () => _go(PapersScreen(businessId: _id)),
          )
        : null;
    if (one == null) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SettingsReminder(
        key: const ValueKey('place-missing'),
        look: look,
        icon: one.$1,
        title: one.$2,
        subtitle: one.$3,
        onTap: one.$4,
      ),
    );
  }

  Widget _branches(
    AzTwoTone tone,
    SettingsLook look,
    Place p,
    AsyncValue<List<Branch>> read,
  ) => read.when(
    skipLoadingOnRefresh: true,
    skipError: true,
    loading: () => const Padding(
      padding: EdgeInsets.symmetric(vertical: 30),
      child: Center(child: AzTurning(size: 24)),
    ),
    error: (e, _) =>
        SettingsProblem(tone: tone, text: plainError(e), onRetry: _refresh),
    data: (all) => SettingsCard(
      tone: tone,
      children: [
        for (final b in all)
          SettingsRow(
            key: ValueKey('branch-${b.id}'),
            look: look,
            icon: HugeIconsStroke.location01,
            title: b.name,
            subtitle: b.address,
            value: !b.running
                ? 'Closed'
                : switch (b.open) {
                    true => 'Open now',
                    false => 'Closed now',
                    null => 'No hours',
                  },
            danger: b.running && b.open == null,
            onTap: () => _go(BranchScreen(businessId: _id, branchId: b.id)),
          ),
        if (p.mayBranches && all.isNotEmpty)
          SettingsRow(
            key: const ValueKey('branch-add'),
            look: look,
            icon: HugeIconsStroke.add01,
            title: 'Add a ${p.branchWord}',
            onTap: () =>
                _go(WhereSteps.add(businessId: _id, word: p.branchWord)),
          ),
      ],
    ),
  );

  Widget _facts(AzTwoTone tone, SettingsLook look, Place p) => SettingsCard(
    tone: tone,
    children: [
      if (p.isOwner)
        SettingsRow(
          key: const ValueKey('place-papers'),
          look: look,
          icon: HugeIconsStroke.shield01,
          title: 'Verification',
          value: PapersScreen.words(p.checked),
          danger: p.checked == Checked.refused,
          onTap: () => _go(PapersScreen(businessId: _id)),
        ),
      SettingsRow(
        key: const ValueKey('place-more'),
        look: look,
        icon: HugeIconsStroke.settings02,
        title: 'Name, words and contact',
        trailing: Icon(
          _more ? HugeIconsStroke.arrowUp01 : HugeIconsStroke.arrowDown01,
          size: 16,
          color: look.quietInk,
        ),
        onTap: () => setState(() => _more = !_more),
      ),
      if (_more) ...[
        SettingsRow(
          key: const ValueKey('place-name'),
          look: look,
          icon: HugeIconsStroke.text,
          title: 'Name',
          value: p.name,
          onTap: () => _fact(
            'Name',
            'What is your business called?',
            'Name',
            'businessName',
            p.name,
            least: 2,
            capitals: TextCapitalization.words,
          ),
        ),
        SettingsRow(
          key: const ValueKey('place-about'),
          look: look,
          icon: HugeIconsStroke.note01,
          title: 'About you',
          subtitle: p.about,
          value: p.about == null ? 'Nothing yet' : null,
          onTap: () => _fact(
            'About you',
            'What should customers know?',
            'In a sentence or two',
            'description',
            p.about,
            lines: 6,
          ),
        ),
        SettingsRow(
          key: const ValueKey('place-phone'),
          look: look,
          icon: HugeIconsStroke.call,
          title: 'Phone',
          value: p.phone ?? 'None',
          onTap: () => _fact(
            'Phone',
            'Which number do customers call?',
            'Phone number',
            'phoneNumber',
            p.phone,
            keyboard: TextInputType.phone,
          ),
        ),
        SettingsRow(
          key: const ValueKey('place-email'),
          look: look,
          icon: HugeIconsStroke.mail01,
          title: 'Email',
          value: p.email ?? 'None',
          onTap: () => _fact(
            'Email',
            'Where may customers write?',
            'Email address',
            'contactEmail',
            p.email,
            keyboard: TextInputType.emailAddress,
            capitals: TextCapitalization.none,
          ),
        ),
      ],
    ],
  );
}

/// The top of the page as customers see it: the wide picture with the logo on
/// its corner.
class _Face extends StatelessWidget {
  const _Face({
    required this.place,
    required this.look,
    required this.busy,
    this.onTap,
  });

  final Place place;
  final SettingsLook look;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label: onTap == null ? null : 'Change the pictures',
    child: GestureDetector(
      key: const ValueKey('place-pictures'),
      onTap: onTap,
      child: SizedBox(
        height: 164,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              bottom: 24,
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(34),
                child: ColoredBox(
                  color: look.iconTint,
                  child: place.cover == null
                      ? null
                      : AzamanNetworkImage(
                          imageUrl: place.cover,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => const SizedBox(),
                        ),
                ),
              ),
            ),
            PositionedDirectional(
              start: 16,
              bottom: 0,
              child: OnePicture(
                url: place.logo,
                look: look,
                side: 72,
                icon: HugeIconsStroke.store01,
              ),
            ),
            if (busy)
              const Positioned.fill(child: Center(child: AzTurning(size: 26)))
            else if (onTap != null)
              PositionedDirectional(
                end: 12,
                bottom: 36,
                child: Icon(
                  HugeIconsStroke.camera01,
                  size: 20,
                  color: look.ink,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
