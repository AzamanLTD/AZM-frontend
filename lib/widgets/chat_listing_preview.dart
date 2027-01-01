part of 'chat_product_preview.dart';

/// Only the verified link decides where the preview can navigate. The card's
/// title, photo and other sender-supplied fields are never used for routing.
Future<bool> openChatListing(BuildContext context, Uri url) async {
  final location = marketplaceLocation(url);
  if (location == null) return false;
  final route = ModalRoute.of(context);
  if (route?.isCurrent == false) return true;
  // Held past the sheet: a new message can rebuild the list and drop the
  // tapped bubble while its preview is open. The conversation's route, not the
  // bubble, decides whether the store may still open.
  final router = GoRouter.maybeOf(context);
  if (collectionTarget(url) != null) {
    // The collection page is the live preview. A store preview would lose
    // the specific selection and add an unnecessary second step.
    router?.push(location);
    return true;
  }
  final product = chatProductRef(location);
  final open = product != null
      ? await showChatProductPreview(context, product)
      : await AzamanSheet.showPanel<bool>(
          context,
          initialFraction: .74,
          builder: (_, scroll) => _ListingSheet(Uri.parse(location), scroll),
        );
  if (open == true && (route?.isCurrent ?? context.mounted)) {
    router?.push(location);
  }
  return true;
}

/// Public https photos, or our own art ("art:goods:home:2"), which is drawn on
/// the phone and never fetched. Anything else is dropped.
List<String> _photos(Iterable<String?> urls) => urls
    .whereType<String>()
    .where((url) {
      if (isArtUrl(url)) return true;
      final u = Uri.tryParse(url);
      return u != null &&
          u.scheme == 'https' &&
          u.host.isNotEmpty &&
          u.userInfo.isEmpty;
    })
    .toSet()
    .toList();

class _Listing {
  const _Listing(
    this.title,
    this.subtitle,
    this.detail,
    this.images, {
    this.accent,
    this.logo,
    this.name,
  });
  final Color? accent;
  final String? logo, name;
  final String title, subtitle, detail;
  final List<String> images;
}

class _ListingSheet extends ConsumerStatefulWidget {
  const _ListingSheet(this.uri, this.scroll);
  final Uri uri;
  final ScrollController scroll;

  @override
  ConsumerState<_ListingSheet> createState() => _ListingState();
}

class _ListingState extends ConsumerState<_ListingSheet> {
  late Future<_Listing?> request;
  bool get ride => widget.uri.pathSegments.first == 'ride';
  String? get roomId => widget.uri.queryParameters['room'];
  String get kind => ride
      ? 'departure'
      : roomId != null
      ? 'room'
      : 'store';

  @override
  void initState() {
    super.initState();
    request = load();
  }

  Future<_Listing?> load() async {
    final id = widget.uri.pathSegments.last;
    if (ride) {
      final service = ref.read(marketplaceBookingServiceProvider);
      final trip = await service.getTrip(id);
      if (!mounted ||
          trip == null ||
          trip.id != id ||
          trip.status != TripStatus.scheduled) {
        return null;
      }
      final live = await service.getTripSeats(id);
      if (live.tripId != id ||
          (!trip.departureAt.isAfter(DateTime.now()) &&
              !const {'BOARDING', 'DELAYED'}.contains(live.tripStatus)) ||
          !const {
            'SCHEDULED',
            'ACTIVE',
            'BOARDING',
            'DELAYED',
          }.contains(live.tripStatus)) {
        return null;
      }
      final departure = trip.departureAt.toUtc();
      final time = DateFormat(
        'EEE, d MMM yyyy  HH:mm',
        'en_US',
      ).format(departure);
      return _Listing(
        '${trip.origin} \u2192 ${trip.destination}',
        trip.operatorName ?? 'Ride',
        'Scheduled for $time GMT\nCheck current seats and fares before booking.',
        _photos([trip.vehicleImageUrl]),
        accent: RideDeparture.parseOperatorAccent(trip.operatorAccentHex),
      );
    }
    if (roomId != null) {
      final hotel = await ref
          .read(hotelMarketplaceServiceProvider)
          .fetchHotel(id);
      final b = hotel.business;
      if (b.isSuspended || b.bizId != id || b.id.isEmpty) return null;
      final room = hotel.rooms
          .where((r) => r.id == roomId && r.businessProfileId == b.id)
          .firstOrNull;
      if (room == null) return null;
      return _Listing(
        room.displayType,
        b.businessName,
        [
          if (room.capacity > 0)
            'Up to ${room.capacity} ${room.capacity == 1 ? "guest" : "guests"}',
          if (room.bedConfig?.trim().isNotEmpty == true) room.bedConfig!,
          'Choose dates at the hotel to check the rate and availability.',
        ].join('\n'),
        _photos(room.imageUrls),
        accent: b.storefrontAccent,
        logo: b.logoUrl,
      );
    }
    final b = await ref.read(businessServiceProvider).getBusinessByBizId(id);
    if (b == null ||
        b.isSuspended ||
        b.bizId != id ||
        b.id.isEmpty ||
        b.businessName.trim().isEmpty) {
      return null;
    }
    return _Listing(
      b.businessName,
      b.categoryLabel,
      b.description?.trim() ?? '',
      _photos([b.coverImageUrl, b.logoUrl]),
      accent: b.storefrontAccent,
      name: b.businessName,
      logo: b.logoUrl,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return SingleChildScrollView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
      child: FutureBuilder<_Listing?>(
        future: request,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return _LoadingState(colors: colors);
          }
          final info = snapshot.data;
          final icon = ride
              ? HugeIconsStroke.bus01
              : roomId != null
              ? HugeIconsStroke.hotel01
              : HugeIconsStroke.store01;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (info != null && info.images.isNotEmpty)
                SizedBox(
                  height: (MediaQuery.sizeOf(context).height * .26).clamp(
                    120.0,
                    260.0,
                  ),
                  child: _PhotoSwiper(
                    colors: colors,
                    photos: info.images,
                    soldOut: false,
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Icon(icon, size: 44, color: colors.textSecondary),
                ),
              const SizedBox(height: 16),
              if (info != null)
                _MerchantLabel(
                  info.name ?? info.subtitle,
                  info.accent,
                  Text(
                    info.subtitle,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  logo: info.logo,
                ),
              const SizedBox(height: 6),
              Text(
                info?.title ??
                    (snapshot.hasError
                        ? 'Could not load this $kind'
                        : 'This $kind is unavailable'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (info != null && info.detail.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    info.detail,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.textSecondary, height: 1.4),
                  ),
                ),
              const SizedBox(height: 20),
              if (info != null)
                _PrimaryButton(
                  colors: colors,
                  label: ride
                      ? 'View departure'
                      : roomId != null
                      ? 'View room at hotel'
                      : 'Open store',
                  icon: icon,
                  onTap: () => Navigator.pop(context, true),
                ),
              if (snapshot.hasError)
                _SecondaryButton(
                  colors: colors,
                  label: 'Try again',
                  onTap: () => setState(() {
                    request = load();
                  }),
                ),
              _SecondaryButton(
                colors: colors,
                label: info == null ? 'Close' : 'Not now',
                onTap: () => Navigator.pop(context, false),
              ),
            ],
          );
        },
      ),
    );
  }
}
