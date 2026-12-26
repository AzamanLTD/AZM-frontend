import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:azaman/models/story_sale.dart';

/// Where a story written on this phone stands with the server.
enum PendingStoryStage {
  /// The upload is running. Nothing is known yet.
  sending,

  /// It was refused, or no answer arrived. It needs the member's decision.
  notPosted,

  /// The server confirmed it; the feed has not shown it yet.
  posted,
}

/// A story the member pressed Publish on, until the feed carries it.
@immutable
class PendingStory {
  const PendingStory({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.video,
    required this.createdAt,
    this.caption,
    this.stage = PendingStoryStage.sending,
    this.mayBePosted = false,
    this.reason,
    this.storyId,
    this.bytes,
    this.path,
    this.sale,
    this.closeFriends = false,
  });

  /// This phone's own name for it, never a server id.
  final String id;
  final String name;
  final String mimeType;
  final bool video;
  final DateTime createdAt;
  final String? caption;
  final PendingStoryStage stage;

  /// An attempt ended without an answer, so the story may already be live.
  /// A later refusal does not settle that.
  final bool mayBePosted;

  /// Why it was not posted, in words for the member.
  final String? reason;

  /// The server's id, once confirmed.
  final String? storyId;

  /// The picture, while this app run still holds it.
  final Uint8List? bytes;

  /// A copy on the phone.
  final String? path;

  /// What a shop sells from it. Kept with the story, so that trying again
  /// after a restart posts the same thing for the same business.
  final StorySale? sale;

  /// Only the member's close friends see it.
  final bool closeFriends;

  /// The one word shown on the ring, or null once it is posted.
  String? get status => switch (stage) {
    PendingStoryStage.sending => 'Sending',
    PendingStoryStage.notPosted => mayBePosted ? 'Not confirmed' : 'Not posted',
    PendingStoryStage.posted => null,
  };

  /// The local picture. Null for a video.
  ImageProvider? get picture {
    if (video) return null;
    final held = bytes;
    if (held != null) return MemoryImage(held);
    final file = path;
    return file == null ? null : FileImage(File(file));
  }

  PendingStory copyWith({
    PendingStoryStage? stage,
    bool? mayBePosted,
    String? reason,
    String? storyId,
    String? path,
  }) => PendingStory(
    id: id,
    name: name,
    mimeType: mimeType,
    video: video,
    createdAt: createdAt,
    caption: caption,
    stage: stage ?? this.stage,
    mayBePosted: mayBePosted ?? this.mayBePosted,
    reason: reason ?? this.reason,
    storyId: storyId ?? this.storyId,
    bytes: bytes,
    path: path ?? this.path,
    sale: sale,
    closeFriends: closeFriends,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'mimeType': mimeType,
    'video': video,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'caption': caption,
    'stage': stage.name,
    'mayBePosted': mayBePosted,
    'reason': reason,
    if (sale != null) 'sale': sale!.toJson(),
    if (closeFriends) 'closeFriends': true,
  };

  /// Null when the record cannot be read. A story that was still sending when
  /// the app closed comes back as unconfirmed: its answer was never seen.
  static PendingStory? fromJson(Object? json, {required String path}) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final mimeType = json['mimeType'];
    final createdAt = DateTime.tryParse('${json['createdAt']}');
    if (id is! String ||
        name is! String ||
        mimeType is! String ||
        createdAt == null) {
      return null;
    }
    final answered = json['stage'] == PendingStoryStage.notPosted.name;
    return PendingStory(
      id: id,
      name: name,
      mimeType: mimeType,
      video: json['video'] == true,
      createdAt: createdAt.toLocal(),
      caption: json['caption'] as String?,
      stage: PendingStoryStage.notPosted,
      mayBePosted: !answered || json['mayBePosted'] == true,
      reason: answered ? json['reason'] as String? : null,
      path: path,
      sale: StorySale.fromJson(json['sale']),
      closeFriends: json['closeFriends'] == true,
    );
  }
}
