import 'package:azaman/services/e2ee/e2ee_service.dart';
import 'package:azaman/services/e2ee/friend_transport.dart';

/// This is a signed device snapshot for one specific account and friend.
/// Checking a fingerprint never consumes a one-time prekey.
final class FriendIdentity {
  const FriendIdentity._(
    this.device,
    this.identity,
    this.signing,
    this.fingerprint,
  );
  final String device;
  final String identity;
  final String signing;
  final String fingerprint;

  static Future<FriendIdentity> verify(Packet packet) async {
    final id = packet['deviceId'];
    final identity = packet['identityPublicKey'];
    final signing = packet['signingPublicKey'];
    final signature = packet['identityBindingSignature'];
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9._:-]{8,128}$').hasMatch(id) ||
        identity is! String ||
        signing is! String ||
        signature is! String ||
        !await verifyDeviceBinding(
          signingPublicKeyB64: signing,
          identityPublicKeyB64: identity,
          bindingSignatureB64: signature,
        )) {
      throw E2eeException('IDENTITY_UNCONFIRMED');
    }
    return FriendIdentity._(
      id,
      identity,
      signing,
      await identityFingerprint(identity),
    );
  }

  bool matches(Packet key) =>
      key['deviceId'] == device &&
      key['identityPublicKey'] == identity &&
      key['signingPublicKey'] == signing;
}

/// Local comparison for the review sheet. The server cannot set this value.
enum PhoneChange { none, afterApproval, afterSession }

/// The two full fingerprints must be reviewed before submitting this exact
/// snapshot. A successful request from one person is not mutual confirmation.
final class FriendReview {
  const FriendReview._(
    this.account,
    this.peer,
    this.friendship,
    this.mine,
    this.theirs,
    this.consented,
    this.peerConsented,
    this.required,
    this.ready, {
    this.change = PhoneChange.none,
  });
  final int account, peer;
  final String friendship;
  final FriendIdentity mine, theirs;
  final bool consented, peerConsented, required, ready;
  final PhoneChange change;

  FriendReview withChange(PhoneChange value) => FriendReview._(
    account,
    peer,
    friendship,
    mine,
    theirs,
    consented,
    peerConsented,
    required,
    ready,
    change: value,
  );

  static Future<FriendReview> read(
    Packet data,
    int account,
    int peer,
    String friendship,
    Packet local,
  ) async {
    if (data['accountId'] != account ||
        data['peerId'] != peer ||
        data['friendshipId'] != friendship ||
        data['enabled'] != true ||
        data['device'] is! Packet ||
        data['peerDevice'] is! Packet ||
        [
          'required',
          'ready',
          'consented',
          'peerConsented',
        ].any((key) => data[key] is! bool)) {
      throw E2eeException('CHAT_UNAVAILABLE');
    }
    final mine = await FriendIdentity.verify(data['device']);
    final theirs = await FriendIdentity.verify(data['peerDevice']);
    if (!mine.matches(local) ||
        mine.identity == theirs.identity ||
        mine.signing == theirs.signing) {
      throw E2eeException('DEVICE_CHANGED');
    }
    final confirmed =
        data['required'] == true &&
        data['consented'] == true &&
        data['peerConsented'] == true;
    if (data['ready'] != confirmed) throw E2eeException('CHAT_UNCONFIRMED');
    return FriendReview._(
      account,
      peer,
      friendship,
      mine,
      theirs,
      data['consented'],
      data['peerConsented'],
      data['required'],
      data['ready'],
    );
  }

  Packet get submission => {
    'deviceId': mine.device,
    'identityPublicKey': mine.identity,
    'signingPublicKey': mine.signing,
    'peerDeviceId': theirs.device,
    'peerIdentityPublicKey': theirs.identity,
    'peerSigningPublicKey': theirs.signing,
  };
}
