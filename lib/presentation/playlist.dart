import 'dart:convert';
import 'dart:io';

import '../app/settings.dart';

/// What the reception screen shows: a list of files in an order, how long each
/// picture stays, the shape the screen arranges them in, and the hours it
/// plays. Everything here is written on the manager's machine and sent to the
/// screen over the office network.

enum MediaKind { image, video }

const List<String> imageExtensions = <String>[
  'jpg',
  'jpeg',
  'png',
  // Everything below is taken from the person as it is and turned into a JPEG
  // copy before it goes to the screen, so nobody has to convert a picture by
  // hand.
  'webp',
  'bmp',
  'gif',
  'tif',
  'tiff',
  'avif',
  // The iPhone's own format. Windows cannot draw it and an older phone cannot
  // either.
  'heic',
  'heif',
];
// The containers the screen takes, as its protocol lists them.
const List<String> videoExtensions = <String>[
  'mp4',
  'mov',
  'm4v',
  'mkv',
  'webm',
  'avi',
];

/// How many seconds a picture stays unless the person says otherwise.
const int defaultImageSeconds = 8;

MediaKind? kindOf(String name) {
  final int dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  final String ext = name.substring(dot + 1).toLowerCase();
  if (imageExtensions.contains(ext)) return MediaKind.image;
  if (videoExtensions.contains(ext)) return MediaKind.video;
  return null;
}

/// Characters that draw nothing but change how a string is laid out or
/// compared: the direction marks an Arabic phone or a chat app puts around a
/// Latin file name, and the zero-width joiners.
bool _drawsNothing(int rune) =>
    (rune >= 0x200B && rune <= 0x200F) ||
    (rune >= 0x202A && rune <= 0x202E) ||
    (rune >= 0x2066 && rune <= 0x2069) ||
    rune == 0x061C ||
    rune == 0xFEFF ||
    rune < 0x20 ||
    rune == 0x7F;

/// The file's name with the invisible characters taken out.
///
/// A name that carries a direction mark looks the same on screen and is a
/// different string to a screen that keeps the file under the name it was
/// given, which is how a show ends up pointing at a file nobody can find. The
/// name the person reads does not change: those characters draw nothing.
String cleanName(String name) {
  final StringBuffer out = StringBuffer();
  for (final int rune in name.runes) {
    if (_drawsNothing(rune)) continue;
    out.writeCharCode(rune);
  }
  final String cleaned = out.toString().trim();
  return cleaned.isEmpty ? 'file' : cleaned;
}

/// The extension a wire name may carry: letters and digits only, short enough
/// to be one. Anything else is dropped rather than passed to the screen.
String _wireExtension(String name) {
  final int dot = name.lastIndexOf('.');
  if (dot <= 0) return '';
  final String raw = name.substring(dot + 1).toLowerCase();
  final String cleaned = raw.replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (cleaned.isEmpty || cleaned.length > 5) return '';
  return cleaned;
}

class MediaItem {
  MediaItem({
    required String name,
    required this.path,
    required this.kind,
    this.seconds = defaultImageSeconds,
    this.aspect = 0,
  }) : name = cleanName(name);

  final String name;
  final String path;
  final MediaKind kind;

  /// Seconds on screen for a picture. A video plays to its end, so the number
  /// is only kept for pictures.
  int seconds;

  /// The picture's own width over its height, read from the file when it is
  /// added. 0 means it was not read: the picture is then shown whole, because
  /// guessing would cut it.
  double aspect;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'path': path,
    'kind': kind.name,
    'seconds': seconds,
    'aspect': aspect,
  };

  static MediaItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String name = (raw['name'] as String?) ?? '';
    final String path = (raw['path'] as String?) ?? '';
    if (name.isEmpty || path.isEmpty) return null;
    final MediaKind kind = (raw['kind'] as String?) == 'video'
        ? MediaKind.video
        : MediaKind.image;
    return MediaItem(
      name: name,
      path: path,
      kind: kind,
      seconds: (raw['seconds'] as num?)?.toInt() ?? defaultImageSeconds,
      aspect: (raw['aspect'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// The shapes the screen knows. [auto] means the shape follows the count.
enum PlaylistLayout { auto, single, pair, grid, wall }

String layoutId(PlaylistLayout l) => l.name;

/// The shape for a number of items: one fills the screen, two split it, a few
/// make a grid, and more make the wall of small frames.
PlaylistLayout layoutForCount(int count) {
  if (count <= 1) return PlaylistLayout.single;
  if (count == 2) return PlaylistLayout.pair;
  if (count <= 6) return PlaylistLayout.grid;
  return PlaylistLayout.wall;
}

String layoutLabel(PlaylistLayout l) {
  switch (l) {
    case PlaylistLayout.auto:
      return 'حسب عدد العناصر';
    case PlaylistLayout.single:
      return 'عنصر واحد كبير';
    case PlaylistLayout.pair:
      return 'اتنين جانب بعض';
    case PlaylistLayout.grid:
      return 'شبكة';
    case PlaylistLayout.wall:
      return 'حيطة صور';
  }
}

/// What one part of the screen shows.
enum SlotKind { images, video }

/// What a part does when its list runs out: keep the first file, or move to
/// the next one and start again at the end.
enum SlotPlay { next, repeat }

/// How a file sits in its part.
enum SlotFit { cover, contain }

String slotKindWire(SlotKind k) => k == SlotKind.video ? 'video' : 'images';

String slotPlayWire(SlotPlay p) => p == SlotPlay.repeat ? 'repeat' : 'next';

String slotFitWire(SlotFit f) => f == SlotFit.contain ? 'contain' : 'cover';

SlotKind slotKindFromWire(Object? v) =>
    v == 'video' ? SlotKind.video : SlotKind.images;

SlotPlay slotPlayFromWire(Object? v) =>
    v == 'repeat' ? SlotPlay.repeat : SlotPlay.next;

SlotFit slotFitFromWire(Object? v) =>
    v == 'contain' ? SlotFit.contain : SlotFit.cover;

/// One part of the screen: its own files, its own timing, its own behaviour.
///
/// Files are kept here by path, because the program reads and uploads them;
/// what goes to the screen is the name only, the way the screen knows them.
class PlaylistSlot {
  PlaylistSlot({
    required this.id,
    this.kind = SlotKind.images,
    this.fit = SlotFit.cover,
    this.fitAuto = true,
    this.play = SlotPlay.next,
    this.intervalMs = 5000,
    List<String>? files,
  }) : files = files ?? <String>[];

  String id;
  SlotKind kind;

  /// The fit chosen by hand. Only used when [fitAuto] is false.
  SlotFit fit;

  /// True while the fit follows the pictures: a picture with the part's own
  /// shape fills it, anything else is shown whole on black. False once a person
  /// picks one of the two.
  bool fitAuto;

  SlotPlay play;
  int intervalMs;

  /// The paths of the files in this part, in the order they are shown.
  final List<String> files;

  static const int minIntervalMs = 1000;
  static const int maxIntervalMs = 600000;

  /// How long one pass of this part takes, in seconds.
  int get loopSeconds =>
      ((files.length * (intervalMs <= 0 ? 1000 : intervalMs)) / 1000).round();

  /// Which picture of this part is on the screen after [elapsedMs] of its own
  /// loop. After the last one it starts again from the first, which is what
  /// the screen does with a part that holds pictures.
  int imageIndexAt(int elapsedMs) {
    if (files.isEmpty) return 0;
    final int step = intervalMs <= 0 ? 1000 : intervalMs;
    final int at = elapsedMs < 0 ? 0 : elapsedMs;
    return (at ~/ step) % files.length;
  }

  String get intervalLabel {
    final int seconds = (intervalMs / 1000).round();
    return '$seconds ثانية';
  }

  /// The part as the screen gets it.
  ///
  /// A file is named by the show's own name for it, not by what it is called
  /// on this machine: the copy the program keeps has a number in front of it,
  /// and the screen was asked for the number and given the plain name, so the
  /// file it had and the file the part wanted were never the same one.
  Map<String, dynamic> toWire({
    SlotFit? fit,
    Map<String, String>? names,
    Map<String, String>? paths,
  }) => <String, dynamic>{
    'id': id,
    'kind': slotKindWire(kind),
    'fit': slotFitWire(fit ?? this.fit),
    'play': slotPlayWire(play),
    if (kind == SlotKind.images) 'intervalMs': intervalMs,
    'files': <String>[
      for (final String f in files)
        paths?[f] ?? names?[baseName(f)] ?? baseName(f),
    ],
  };

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'kind': kind.name,
    'fit': fit.name,
    'fitAuto': fitAuto,
    'play': play.name,
    'intervalMs': intervalMs,
    'files': files,
  };

  static PlaylistSlot? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String id = (raw['id'] as String?) ?? '';
    if (id.isEmpty) return null;
    final List<String> files = <String>[];
    final Object? f = raw['files'];
    if (f is List) {
      for (final Object? one in f) {
        if (one is String && one.isNotEmpty) files.add(one);
      }
    }
    return PlaylistSlot(
      id: id,
      kind: SlotKind.values.firstWhere(
        (SlotKind x) => x.name == raw['kind'],
        orElse: () => SlotKind.images,
      ),
      fit: SlotFit.values.firstWhere(
        (SlotFit x) => x.name == raw['fit'],
        orElse: () => SlotFit.cover,
      ),
      fitAuto: raw['fitAuto'] == null || raw['fitAuto'] == true,
      play: SlotPlay.values.firstWhere(
        (SlotPlay x) => x.name == raw['play'],
        orElse: () => SlotPlay.next,
      ),
      intervalMs: (raw['intervalMs'] as num?)?.toInt() ?? 5000,
      files: files,
    );
  }
}

/// The name of a file without the folder it came from: what the screen knows.
String baseName(String path) {
  final int cut = path.lastIndexOf(RegExp(r'[\\/]'));
  return cut < 0 ? path : path.substring(cut + 1);
}

/// The name a file goes to the screen under.
///
/// The name the person sees in the list is his own and stays exactly as it is,
/// spaces, brackets, Arabic and all. What travels to the screen is a plain
/// ASCII name worked out from the file itself, so nothing on the way can
/// mangle it into a name the screen never gets. The same file always gets the
/// same name, so a show that is sent twice does not fill the screen's stick
/// with copies.
String wireNameFor(MediaItem item) {
  final String ext = _wireExtension(item.name);
  final String seed = item.path.isEmpty ? item.name : item.path;
  int hash = 0x811c9dc5;
  for (final int unit in seed.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final String base =
      'kayan-${hash.toRadixString(16).padLeft(8, '0').substring(0, 8)}';
  return ext.isEmpty ? base : '$base.$ext';
}

/// What kind a file is by its extension, or null when the screen takes none of
/// it.
SlotKind? slotKindOfFile(String path) {
  final String name = baseName(path);
  final int dot = name.lastIndexOf('.');
  if (dot < 0) return null;
  final String ext = name.substring(dot + 1).toLowerCase();
  if (imageExtensions.contains(ext)) return SlotKind.images;
  if (videoExtensions.contains(ext)) return SlotKind.video;
  return null;
}

class Playlist {
  Playlist({
    List<MediaItem>? items,
    this.layout = PlaylistLayout.auto,
    List<PlaylistSlot>? slots,
    this.gap = 12,
    this.singleImage = false,
    this.background = defaultBackground,
    this.slotShadow = true,
    this.ringEnabled = true,
    this.ringVolume = 100,
    this.ringSeconds = 45,
  }) : items = items ?? <MediaItem>[],
       slots = slots ?? <PlaylistSlot>[];

  final List<MediaItem> items;
  PlaylistLayout layout;

  /// The parts of the screen, in order. Empty means the old way: the screen
  /// lays the files out by the shape alone.
  final List<PlaylistSlot> slots;

  /// The space between parts, in logical pixels, 0..64.
  int gap;

  /// The colour behind the parts and between them, as 0xAARRGGBB. Black is
  /// what the screen shows today, so a show nobody touched looks the same.
  static const int defaultBackground = 0xFF000000;
  int background;

  /// A soft shadow round every part, so the parts read as separate pictures on
  /// the screen instead of one flat wall. On unless someone turns it off.
  bool slotShadow;

  /// Whether the screen rings its bell when a manager calls, and how loud.
  ///
  /// A screen in a quiet room can be told not to ring at all, or to ring
  /// softly, without turning the call off: the call still shows, it just makes
  /// no noise. The seconds are how long the call stays on the screen.
  bool ringEnabled;
  int ringVolume;
  int ringSeconds;

  /// One picture on the whole screen, chosen on purpose. While this is on the
  /// program hides every part and layout choice, because none of them apply.
  bool singleImage;

  bool get usesSlots => slots.isNotEmpty;

  /// The item behind one path, or null when the show no longer holds it.
  MediaItem? itemAt(String path) {
    for (final MediaItem i in items) {
      if (i.path == path) return i;
    }
    return null;
  }

  /// How many parts sit side by side in this arrangement, in the screen's own
  /// rule: «أعمدة» is one equal column per part, «صفوف» one part per row, and
  /// «شبكة» two per row. The preview draws from this and the screen is told the
  /// same arrangement, so the two cannot disagree.
  int get slotColumns {
    final int count = slots.isEmpty ? 1 : slots.length;
    switch (layout) {
      case PlaylistLayout.pair:
        return count;
      case PlaylistLayout.wall:
        return 1;
      case PlaylistLayout.single:
        return 1;
      case PlaylistLayout.grid:
      case PlaylistLayout.auto:
        return count <= 1 ? 1 : 2;
    }
  }

  /// How many rows of parts the arrangement makes.
  int get slotRows {
    final int count = slots.isEmpty ? 1 : slots.length;
    return (count / slotColumns).ceil();
  }

  /// The shape of one part of the screen: the reception screen is 1920 by 1080,
  /// cut the way the arrangement cuts it. Two parts side by side are each half
  /// as wide as the screen, so they are taller than they are wide; a part in
  /// «صفوف» is a strip across the whole screen.
  double slotAspectAt(int index) {
    final int columns = slotColumns;
    final int rows = slotRows;
    return (16 * rows) / (9 * columns);
  }

  /// The first part id that is not taken. Ids are `slot-1`, `slot-2`, and the
  /// screen needs them unique, so a part added after one was removed takes the
  /// number that is free instead of the one at the end of the list.
  String nextSlotId() {
    final Set<String> used = <String>{for (final PlaylistSlot s in slots) s.id};
    int n = 1;
    while (used.contains('slot-$n')) {
      n++;
    }
    return 'slot-$n';
  }

  /// Gives every part a unique id, keeping the first one it sees and renaming
  /// the rest. The screen refuses a layout with an empty or repeated id, so a
  /// list read back from a screen or built by hand is put right before it is
  /// used instead of stopping the send with a warning.
  void normaliseSlotIds() {
    final Set<String> used = <String>{};
    for (final PlaylistSlot s in slots) {
      final String id = s.id.trim();
      if (id.isEmpty || used.contains(id)) {
        s.id = nextSlotId();
        used.add(s.id);
      } else {
        used.add(id);
      }
    }
  }

  /// Makes the parts a show needs before it goes to the screen.
  ///
  /// The screen's fit is a property of a part, not of the show: a show with no
  /// parts is sent the old fixed template, which carries no fit at all, and the
  /// screen then fills every pane its own way - a portrait photo comes out cut.
  /// So a show with files and no parts gets them here, one picture per part up
  /// to six and one part for the videos, and every part carries its fit.
  void ensureParts() {
    if (slots.isNotEmpty || items.isEmpty) return;
    final int pictures = items
        .where((MediaItem i) => i.kind == MediaKind.image)
        .length;
    chooseArrangement(
      layout == PlaylistLayout.auto ? layoutForCount(pictures) : layout,
    );
  }

  /// Picks an arrangement for the show.
  ///
  /// A show with no parts yet gets its parts from the files it already has, so
  /// the arrangement is what the screen is told instead of the old fixed
  /// template: the pictures are spread one per part up to the six the screen
  /// takes, and each video gets a part of its own so two videos can play at the
  /// same time. A show that already has parts keeps them and only changes how
  /// they sit.
  void chooseArrangement(PlaylistLayout want) {
    layout = want;
    if (slots.isNotEmpty || items.isEmpty) return;
    final List<MediaItem> images = items
        .where((MediaItem i) => i.kind == MediaKind.image)
        .toList();
    final List<MediaItem> videos = items
        .where((MediaItem i) => i.kind == MediaKind.video)
        .toList();
    singleImage = false;
    final bool videoPart = videos.isNotEmpty;
    if (images.isEmpty) {
      _addVideoParts(videos);
      return;
    }
    if (want == PlaylistLayout.single) {
      slots.add(
        PlaylistSlot(
          id: nextSlotId(),
          files: <String>[for (final MediaItem i in images) i.path],
        ),
      );
    } else {
      // One picture per part, up to the six the screen takes; the pictures
      // over that join the last part instead of being dropped.
      // Every video keeps a part for itself, so the pictures take what is
      // left of the six the screen takes.
      final int videoParts = videos.length.clamp(0, 5);
      final int room = 6 - videoParts;
      final int parts = images.length.clamp(1, room < 1 ? 1 : room);
      for (int p = 0; p < parts; p++) {
        slots.add(PlaylistSlot(id: nextSlotId()));
      }
      for (int i = 0; i < images.length; i++) {
        slots[i < parts ? i : parts - 1].files.add(images[i].path);
      }
    }
    if (videoPart) _addVideoParts(videos);
  }

  /// One part per video, so two videos can play at the same time.
  ///
  /// The screen takes six parts. The videos over that join the last video
  /// part instead of being dropped, so nothing disappears from the show.
  void _addVideoParts(List<MediaItem> videos) {
    for (final MediaItem v in videos) {
      if (slots.length < 6) {
        slots.add(
          PlaylistSlot(
            id: nextSlotId(),
            kind: SlotKind.video,
            files: <String>[v.path],
          ),
        );
        continue;
      }
      final int at = slots.lastIndexWhere(
        (PlaylistSlot s) => s.kind == SlotKind.video,
      );
      if (at >= 0 && !slots[at].files.contains(v.path)) {
        slots[at].files.add(v.path);
      }
    }
  }

  /// How one part is fitted on the screen.
  ///
  /// A picture with the part's own shape fills it and loses nothing. A picture
  /// of another shape is shown whole with black around it, so nothing is ever
  /// stretched or cut, which is what the office asked for. A fit picked by hand
  /// is kept as it is.
  SlotFit fitFor(int index) {
    if (index < 0 || index >= slots.length) return SlotFit.contain;
    final PlaylistSlot slot = slots[index];
    if (!slot.fitAuto) return slot.fit;
    // A video keeps its whole frame: cutting the edges of a moving picture is
    // worse than a black band.
    if (slot.kind == SlotKind.video) return SlotFit.contain;
    final double part = slotAspectAt(index);
    if (part <= 0) return SlotFit.contain;
    for (final String path in slot.files) {
      final double own = itemAt(path)?.aspect ?? 0;
      if (own <= 0) return SlotFit.contain;
      if ((own - part).abs() / part > 0.04) return SlotFit.contain;
    }
    return SlotFit.cover;
  }

  /// Takes a file out of the show and out of every part that held it, so a
  /// picture that was removed is not sent to the screen again.
  void removeItem(MediaItem item) {
    items.remove(item);
    for (final PlaylistSlot slot in slots) {
      slot.files.remove(item.path);
    }
  }

  /// Puts a file into the part that takes its kind, making one when the show
  /// has parts and none of them takes it. Returns the part it went into, or
  /// null when there was no room for another one.
  /// Turns a part into pictures or into video and takes out what no longer
  /// fits.
  ///
  /// A part shows one kind only, so a picture left in a part turned into video
  /// stopped the send with a message he could do nothing about. The files that
  /// leave the part leave the show too, unless another part still shows them,
  /// so nothing stays behind that the screen never plays. Returns how many
  /// files left the show.
  int setSlotKind(PlaylistSlot slot, SlotKind kind) {
    if (slot.kind == kind) return 0;
    slot.kind = kind;
    final List<String> gone = <String>[
      for (final String f in slot.files)
        if (!_fitsKind(f, kind)) f,
    ];
    if (gone.isEmpty) return 0;
    slot.files.removeWhere((String f) => gone.contains(f));
    final Set<String> stillShown = <String>{
      for (final PlaylistSlot s in slots) ...s.files,
    };
    int left = 0;
    items.removeWhere((MediaItem i) {
      final bool out = gone.contains(i.path) && !stillShown.contains(i.path);
      if (out) left++;
      return out;
    });
    return left;
  }

  /// Whether a file can sit in a part of this kind. A name the program does
  /// not know stays where it is, so nothing leaves without a reason.
  bool _fitsKind(String path, SlotKind kind) {
    final MediaKind? k = kindOf(path);
    if (k == null) return true;
    return (k == MediaKind.video) == (kind == SlotKind.video);
  }

  PlaylistSlot? attachToSlot(MediaItem item) {
    if (!usesSlots) return null;
    final SlotKind want = item.kind == MediaKind.video
        ? SlotKind.video
        : SlotKind.images;
    // Pictures join the part that shows pictures, the way they always have.
    if (want == SlotKind.images) {
      for (final PlaylistSlot slot in slots) {
        if (slot.kind == want) {
          if (!slot.files.contains(item.path)) slot.files.add(item.path);
          return slot;
        }
      }
    }
    // A video gets a part of its own, so two videos can play side by side
    // instead of queueing in one pane. When the six parts the screen takes
    // are used up, it joins the last video part.
    if (slots.length >= 6) {
      final int at = slots.lastIndexWhere((PlaylistSlot s) => s.kind == want);
      if (at < 0) return null;
      if (!slots[at].files.contains(item.path)) slots[at].files.add(item.path);
      return slots[at];
    }
    final PlaylistSlot made = PlaylistSlot(id: nextSlotId(), kind: want);
    made.files.add(item.path);
    slots.add(made);
    return made;
  }

  /// The arrangement the screen is asked for, in the protocol's own words.
  String get arrangement {
    switch (layout) {
      case PlaylistLayout.single:
        return 'single';
      case PlaylistLayout.pair:
        return 'columns';
      case PlaylistLayout.grid:
        return 'grid';
      case PlaylistLayout.wall:
        return 'rows';
      case PlaylistLayout.auto:
        return slots.length <= 1 ? 'single' : 'grid';
    }
  }

  PlaylistLayout get shape =>
      layout == PlaylistLayout.auto ? layoutForCount(items.length) : layout;

  /// How long one round of the show takes. A video's length is not known
  /// before the screen plays it, so it counts as its own length on the screen
  /// and not here.
  int get roundSeconds => items.fold<int>(
    0,
    (int sum, MediaItem i) => sum + (i.kind == MediaKind.image ? i.seconds : 0),
  );

  int get videoCount =>
      items.where((MediaItem i) => i.kind == MediaKind.video).length;

  /// The lines that stop a send, each saying what is wrong and what to do.
  List<String> get problems {
    final List<String> out = <String>[];
    if (items.isEmpty) {
      out.add('مفيش ملفات في العرض. ضيف صور أو فيديوهات الأول، وبعدها ابعت.');
    }
    for (final MediaItem i in items) {
      if (i.kind == MediaKind.image && (i.seconds < 2 || i.seconds > 600)) {
        out.add('مدة «${i.name}» مش مقبولة. خليها بين ٢ و٦٠٠ ثانية.');
      }
      if (!File(i.path).existsSync()) {
        out.add('الملف «${i.name}» مش موجود في مكانه. ضيفه تاني من مكانه.');
      }
    }
    out.addAll(slotProblems);
    return out;
  }

  /// The lines that stop a send because of the parts, in the screen's own
  /// rules: 1..6 parts, unique ids, and files that match the part's kind.
  List<String> get slotProblems {
    final List<String> out = <String>[];
    if (slots.isEmpty) return out;
    if (slots.length > 6) {
      out.add('الأجزاء من ١ لـ٦ بس. عندك ${slots.length}.');
    }
    if (layout == PlaylistLayout.single && slots.length > 1) {
      out.add(
        '«عنصر واحد كبير» بياخد جزء واحد. اختار تقسيمة تانية أو شيل الأجزاء الزيادة.',
      );
    }
    // A part with no id or a repeated one is the program's own mistake, not
    // his: the ids are made unique before the show is sent, so nothing here
    // stops the send for it.
    for (final PlaylistSlot slot in slots) {
      for (final String path in slot.files) {
        final SlotKind? kind = slotKindOfFile(path);
        if (kind == null) {
          out.add(
            '«${baseName(path)}» نوعه مش من الأنواع اللي الشاشة بتقراها.',
          );
        } else if (kind != slot.kind) {
          out.add(
            '«${baseName(path)}» مش من نوع الجزء (${slot.kind == SlotKind.video ? 'فيديو' : 'صور'}).',
          );
        }
      }
    }
    return out;
  }

  /// The layout id the screen knows: its templates are two, four or six
  /// pictures, with a video pane or without.
  String get screenLayoutId {
    final bool video = videoCount > 0;
    final int pictures = items.length - videoCount;
    final String base;
    switch (layout == PlaylistLayout.auto ? layoutForCount(pictures) : layout) {
      case PlaylistLayout.single:
      case PlaylistLayout.pair:
        base = 'images_2';
      case PlaylistLayout.grid:
        base = 'images_4';
      case PlaylistLayout.wall:
        base = 'images_6';
      case PlaylistLayout.auto:
        base = 'images_4';
    }
    if (!video) return pictures == 0 ? 'video' : base;
    if (pictures == 0) return 'video';
    return '${base}_video';
  }

  String get screenMode {
    final bool images = items.any((MediaItem i) => i.kind == MediaKind.image);
    final bool video = videoCount > 0;
    if (images && video) return 'both';
    if (video) return 'video';
    return 'images';
  }

  /// The parts as the screen must get them: `slot-1`, `slot-2`, ... with no
  /// empty or repeated id. The screen refuses a layout with two parts of the
  /// same name, and he cannot fix an id he never sees, so the program puts them
  /// right on the way out instead of stopping the send with a warning.
  List<PlaylistSlot> wireSlots() {
    final Set<String> used = <String>{};
    final List<PlaylistSlot> out = <PlaylistSlot>[];
    int n = 1;
    for (final PlaylistSlot slot in slots) {
      String id = slot.id.trim();
      if (id.isEmpty || used.contains(id)) {
        while (used.contains('slot-$n')) {
          n++;
        }
        id = 'slot-$n';
      }
      used.add(id);
      out.add(
        PlaylistSlot(
          id: id,
          kind: slot.kind,
          fit: slot.fit,
          fitAuto: slot.fitAuto,
          play: slot.play,
          intervalMs: slot.intervalMs,
          files: <String>[...slot.files],
        ),
      );
    }
    return out;
  }

  /// The manifest the screen applies: the files it must keep, in order, with
  /// how long each picture stays, the shape, and the hours it plays.
  Map<String, dynamic> toManifest({
    required String playlistId,
    required String sentBy,
    int revision = 1,
    List<ShowWindow> windows = const <ShowWindow>[],
    Ticker? ticker,
    Power? power,
    CompanyBrand? brand,
    bool hideHeader = false,
    bool muteVideo = false,
    Map<String, String>? fileNames,
  }) {
    // A file the screen could not keep under its own name is sent under a name
    // it did keep, so the show never points at something that is not there.
    Map<String, String> byPath = <String, String>{
      for (final MediaItem i in items)
        i.path: fileNames?[i.name] ?? wireNameFor(i),
    };
    Map<String, dynamic> item(MediaItem i) => <String, dynamic>{
      'file': fileNames?[i.name] ?? wireNameFor(i),
      'kind': i.kind == MediaKind.video ? 'video' : 'image',
      'title': i.name,
      'durationMs': i.kind == MediaKind.image ? i.seconds * 1000 : 0,
      'bytes': 0,
    };
    return <String, dynamic>{
      'playlistId': playlistId,
      'revision': revision,
      'mode': screenMode,
      'layout': usesSlots
          ? <String, dynamic>{
              'arrangement': arrangement,
              'gap': gap.clamp(0, 64),
              'background': Ticker.rgbHex(background),
              'shadow': slotShadow,
              'slots': <Map<String, dynamic>>[
                for (int i = 0; i < wireSlots().length; i++)
                  wireSlots()[i].toWire(
                    fit: fitFor(i),
                    names: fileNames,
                    paths: byPath,
                  ),
              ],
            }
          : <String, dynamic>{
              'id': screenLayoutId,
              'imageSlots': screenLayoutId.startsWith('video')
                  ? 0
                  : int.parse(screenLayoutId.split('_')[1]),
              'videoSlots': screenLayoutId.endsWith('video') ? 1 : 0,
              'background': Ticker.rgbHex(background),
              'shadow': slotShadow,
              'label': '',
            },
      'images': items
          .where((MediaItem i) => i.kind == MediaKind.image)
          .map(item)
          .toList(),
      'videos': items
          .where((MediaItem i) => i.kind == MediaKind.video)
          .map(item)
          .toList(),
      'ticker': (ticker ?? Ticker()).toWire(),
      'hideHeader': hideHeader,
      // Always explicit, so a screen that had it muted gets sound back.
      'muteVideo': muteVideo,
      'brand': <String, dynamic>{
        'name': (brand ?? CompanyBrand()).name,
        'logo': (brand ?? CompanyBrand()).logoFileName,
      },
      'schedule': <Map<String, dynamic>>[
        for (int i = 0; i < windows.length; i++)
          <String, dynamic>{
            'id': 'slot-$i',
            'label': 'موعد ${i + 1}',
            'enabled': true,
            'start': windows[i].start,
            'end': windows[i].end,
            'days': <String>['daily'],
          },
      ],
      'power': (power ?? Power()).toJson(),
      'ring': <String, dynamic>{
        'enabled': ringEnabled,
        'volume': ringVolume.clamp(0, 100),
        'seconds': ringSeconds,
      },
      'sentBy': sentBy,
      'sentAt': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'layout': layout.name,
    'items': items.map((MediaItem i) => i.toJson()).toList(),
    'gap': gap,
    'slots': slots.map((PlaylistSlot s) => s.toJson()).toList(),
    'singleImage': singleImage,
    'background': Ticker.argbHex(background),
    'slotShadow': slotShadow,
    'ringEnabled': ringEnabled,
    'ringVolume': ringVolume,
    'ringSeconds': ringSeconds,
  };

  /// The show as the screen last applied it, read back into the editor.
  ///
  /// A second manager program that connects to a screen starts from what the
  /// screen already shows, not from empty fields: opening the program must not
  /// wipe the office's show. Files come back by name; one that is already in
  /// this program's own list comes back with its path, so it can be sent
  /// again without picking it a second time.
  static Playlist? fromManifest(
    Object? raw, {
    List<MediaItem> local = const <MediaItem>[],
  }) {
    if (raw is! Map) return null;
    final Playlist show = Playlist();
    final Object? ring = raw['ring'];
    if (ring is Map) {
      show.ringEnabled = (ring['enabled'] as bool?) ?? true;
      show.ringVolume = (ring['volume'] as num?)?.toInt() ?? 100;
      show.ringSeconds = (ring['seconds'] as num?)?.toInt() ?? 45;
    }
    final Object? layout = raw['layout'];
    if (layout is Map) {
      final String arrangement = (layout['arrangement'] as String?) ?? '';
      show.layout = switch (arrangement) {
        'single' => PlaylistLayout.single,
        'columns' => PlaylistLayout.pair,
        'rows' => PlaylistLayout.wall,
        'grid' => PlaylistLayout.grid,
        _ => PlaylistLayout.auto,
      };
      show.gap = (layout['gap'] as num?)?.toInt() ?? 12;
      show.background = Ticker.parseArgb(
        layout['background'],
        defaultBackground,
      );
      show.slotShadow = (layout['shadow'] as bool?) ?? true;
      final Object? rawSlots = layout['slots'];
      if (rawSlots is List) {
        for (final Object? one in rawSlots) {
          if (one is! Map) continue;
          final String id = (one['id'] as String?) ?? '';
          if (id.isEmpty) continue;
          final List<String> files = <String>[];
          final Object? rawFiles = one['files'];
          if (rawFiles is List) {
            for (final Object? name in rawFiles) {
              if (name is! String) continue;
              final MediaItem? known = local
                  .where((MediaItem i) => baseName(i.path) == name)
                  .cast<MediaItem?>()
                  .firstWhere((MediaItem? _) => true, orElse: () => null);
              files.add(known?.path ?? name);
            }
          }
          show.slots.add(
            PlaylistSlot(
              id: id,
              kind: slotKindFromWire(one['kind']),
              fit: slotFitFromWire(one['fit']),
              play: slotPlayFromWire(one['play']),
              intervalMs: (one['intervalMs'] as num?)?.toInt() ?? 5000,
              files: files,
            ),
          );
        }
      }
    }
    // Ids read back from a screen are put right here: a layout the screen
    // applied from an old template can name two parts the same, and that must
    // not turn into a warning that stops the next send.
    show.normaliseSlotIds();
    return show;
  }

  /// The strip as the screen last applied it, or null when it sent none.
  static Ticker? tickerFromManifest(Object? raw) {
    if (raw is! Map) return null;
    final Object? ticker = raw['ticker'];
    return ticker is Map ? Ticker.fromJson(ticker) : null;
  }

  static Playlist fromJson(Object? raw) {
    if (raw is! Map) return Playlist();
    final List<MediaItem> items = <MediaItem>[];
    final Object? list = raw['items'];
    if (list is List) {
      for (final Object? one in list) {
        final MediaItem? i = MediaItem.fromJson(one);
        if (i != null) items.add(i);
      }
    }
    final String id = (raw['layout'] as String?) ?? 'auto';
    final PlaylistLayout l = PlaylistLayout.values.firstWhere(
      (PlaylistLayout x) => x.name == id,
      orElse: () => PlaylistLayout.auto,
    );
    final List<PlaylistSlot> slots = <PlaylistSlot>[];
    final Object? rawSlots = raw['slots'];
    if (rawSlots is List) {
      for (final Object? one in rawSlots) {
        final PlaylistSlot? slot = PlaylistSlot.fromJson(one);
        if (slot != null) slots.add(slot);
      }
    }
    return Playlist(
      items: items,
      layout: l,
      slots: slots,
      gap: (raw['gap'] as num?)?.toInt() ?? 12,
      singleImage: raw['singleImage'] == true,
      background: Ticker.parseArgb(raw['background'], defaultBackground),
      slotShadow: (raw['slotShadow'] as bool?) ?? true,
      ringEnabled: (raw['ringEnabled'] as bool?) ?? true,
      ringVolume: (raw['ringVolume'] as num?)?.toInt() ?? 100,
      ringSeconds: (raw['ringSeconds'] as num?)?.toInt() ?? 45,
    );
  }
}

/// Which way the words travel across the screen.
enum TickerDirection { rightToLeft, leftToRight }

/// The line of text that scrolls on the screen: its words, how fast they go,
/// which way, and how it looks and sits.
///
/// The place is kept as a fraction of the screen, never in pixels, so the same
/// strip lands in the same spot on a small screen and a big one.
class Ticker {
  Ticker({
    // The strip starts switched on: the screen hides it while there is no
    // text, and a strip that is off by default reads as a strip that does not
    // work when the words never appear.
    this.enabled = true,
    this.text = '',
    this.speed = 60,
    this.direction = TickerDirection.rightToLeft,
    this.background = defaultBackground,
    this.noBackground = false,
    this.textColor = defaultTextColor,
    this.fontFamily = defaultFont,
    this.bold = false,
    this.fontSize = defaultFontSize,
    this.x = 0.5,
    this.y = 0.9,
    this.width = 1.0,
  });

  /// The colours a strip starts with. The screen starts every strip dark grey
  /// with white words, so a strip nobody has styled looks like the one the
  /// screen already shows.
  static const int defaultBackground = 0xFF333333;
  static const int defaultTextColor = 0xFFFFFFFF;

  /// The size of the words, in the range the screen keeps: it clamps anything
  /// outside 24 to 120, so the slider stops at the same two numbers.
  static const int minFontSize = 24;
  static const int maxFontSize = 120;
  static const int defaultFontSize = 48;

  /// The fonts the screen has. Anything else is asked for as `system`.
  ///
  /// The screen carries the ten Arabic families the program now bundles, plus
  /// «خط الجهاز», which is whatever the screen's own machine has. A font the
  /// screen does not name here is asked for as `system`, so the words are
  /// never left without a face.
  static const String defaultFont = 'Tajawal';
  static const List<String> screenFonts = <String>[
    'Tajawal',
    'Almarai',
    'NotoSansArabic',
    'Cairo',
    'Changa',
    'ElMessiri',
    'ReemKufi',
    'Amiri',
    'NotoKufiArabic',
    'NotoNaskhArabic',
    'Rubik',
    'system',
  ];

  bool enabled;
  String text;
  int speed;
  TickerDirection direction;

  /// The colour behind the words, as 0xAARRGGBB.
  int background;

  /// True when the words sit straight on the picture with no strip behind
  /// them.
  bool noBackground;

  /// The colour of the words, as 0xAARRGGBB.
  int textColor;
  String fontFamily;

  /// Heavier letters, for a strip that has to read from across the room.
  bool bold;

  /// The colours this person picked for the strip lately, newest first, so a
  /// colour found once is one press away next time.
  final List<int> recentColors = <int>[];

  /// Remembers a colour as recently used, newest first, at most eight.
  void remember(int color) {
    recentColors.removeWhere((int c) => c == color);
    recentColors.insert(0, color);
    while (recentColors.length > 8) {
      recentColors.removeLast();
    }
  }

  int fontSize;

  /// Where the middle of the strip sits, as a fraction of the screen: 0 is the
  /// left or the top edge, 1 the right or the bottom.
  double x;
  double y;

  /// How much of the screen's width the strip covers, from 0.2 to 1.
  double width;

  bool get isRightToLeft => direction == TickerDirection.rightToLeft;

  /// What the screen calls the direction.
  String get wireDirection => isRightToLeft ? 'rtl' : 'ltr';

  /// The colour behind the words, as the screen reads it: `#RRGGBB`, or
  /// `transparent` when the words sit straight on the picture.
  String get wireBackground =>
      noBackground ? 'transparent' : rgbHex(background);

  /// The colour of the words, as `#RRGGBB`.
  String get wireColor => rgbHex(textColor);

  /// The font as the screen names it. A font it does not have is asked for as
  /// `system`, so the words are never left without one.
  String get wireFont =>
      screenFonts.contains(fontFamily) ? fontFamily : 'system';

  /// A colour as `#RRGGBB`: the screen has no use for the alpha.
  static String rgbHex(int value) =>
      '#${(value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'text': text,
    'speed': speed,
    'direction': isRightToLeft ? 'rightToLeft' : 'leftToRight',
    'background': argbHex(background),
    'noBackground': noBackground,
    'textColor': argbHex(textColor),
    'font': fontFamily,
    'bold': bold,
    'recentColors': <String>[for (final int c in recentColors) argbHex(c)],
    'fontSize': fontSize,
    'x': x,
    'y': y,
    'width': width,
  };

  /// The strip as the screen reads it: the saved fields plus `fontFamily`,
  /// which is the name the screen's own ticker endpoint uses. The show keeps
  /// `font` for the strip the program saves, so a show saved before this
  /// change still opens with the font it was saved with.
  Map<String, dynamic> toWire() => <String, dynamic>{
    ...toJson(),
    'fontFamily': wireFont,
    // Always a solid colour, never transparent: words over a white area are
    // unreadable otherwise. A strip with no background of its own gets the
    // default dark one here.
    'tickerBackgroundColor': noBackground
        ? rgbHex(defaultBackground)
        : rgbHex(background),
  };

  static Ticker fromJson(Object? raw) {
    if (raw is! Map) return Ticker();
    return Ticker(
        // A show saved before the strip had a switch, or saved without the
        // key, opens with the strip showing: nothing hides it unless somebody
        // switched it off.
        enabled: (raw['enabled'] as bool?) ?? true,
        text: (raw['text'] as String?) ?? '',
        speed: (raw['speed'] as num?)?.toInt() ?? 60,
        direction: <String>{'leftToRight', 'ltr'}.contains(raw['direction'])
            ? TickerDirection.leftToRight
            : TickerDirection.rightToLeft,
        background: parseArgb(raw['background'], defaultBackground),
        noBackground: (raw['noBackground'] as bool?) ?? false,
        textColor: parseArgb(raw['textColor'], defaultTextColor),
        fontFamily:
            (raw['fontFamily'] as String?) ??
            (raw['font'] as String?) ??
            defaultFont,
        bold: (raw['bold'] as bool?) ?? false,
        fontSize: ((raw['fontSize'] as num?)?.toInt() ?? defaultFontSize).clamp(
          minFontSize,
          maxFontSize,
        ),
        x: ((raw['x'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0),
        y: ((raw['y'] as num?)?.toDouble() ?? 0.9).clamp(0.0, 1.0),
        width: ((raw['width'] as num?)?.toDouble() ?? 1.0).clamp(0.2, 1.0),
      )
      ..recentColors.addAll(
        <int>[
          for (final Object? c in (raw['recentColors'] as List?) ?? <Object?>[])
            parseArgb(c, 0),
        ].where((int c) => c != 0),
      );
  }

  /// A colour as `#AARRGGBB`, which is readable in the saved show and in the
  /// manifest the screen reads.
  static String argbHex(int value) =>
      '#${value.toRadixString(16).padLeft(8, '0').toUpperCase()}';

  /// Reads `#AARRGGBB` or `#RRGGBB`, and falls back instead of failing: a show
  /// saved by an older version has no colours at all.
  static int parseArgb(Object? raw, int fallback) {
    if (raw is num) return raw.toInt();
    if (raw is! String) return fallback;
    String v = raw.trim().replaceFirst('#', '');
    if (v.length == 6) v = 'FF$v';
    final int? parsed = int.tryParse(v, radix: 16);
    return parsed ?? fallback;
  }
}

/// When the screen turns itself on and off, every day.
class Power {
  Power({this.enabled = false, this.onTime = '08:30', this.offTime = '23:00'});

  bool enabled;
  String onTime;
  String offTime;

  bool get valid => !enabled || ShowWindow(start: onTime, end: offTime).valid;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'onTime': onTime,
    'offTime': offTime,
    'days': <String>['daily'],
  };

  static Power fromJson(Object? raw) {
    if (raw is! Map) return Power();
    return Power(
      enabled: (raw['enabled'] as bool?) ?? false,
      onTime: (raw['onTime'] as String?) ?? '08:30',
      offTime: (raw['offTime'] as String?) ?? '23:00',
    );
  }
}

/// The hours the show plays, as local wall-clock times, every day.
class ShowWindow {
  ShowWindow({required this.start, required this.end});

  String start;
  String end;

  /// True when both times are readable and the end is after the start.
  bool get valid {
    final int a = _minutes(start);
    final int b = _minutes(end);
    return a >= 0 && b >= 0 && b > a;
  }

  static int _minutes(String hhmm) {
    final List<String> parts = hhmm.split(':');
    if (parts.length != 2) return -1;
    final int? h = int.tryParse(parts[0]);
    final int? m = int.tryParse(parts[1]);
    if (h == null || m == null) return -1;
    if (h < 0 || h > 23 || m < 0 || m > 59) return -1;
    return h * 60 + m;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'start': start,
    'end': end,
  };

  static ShowWindow? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String start = (raw['start'] as String?) ?? '';
    final String end = (raw['end'] as String?) ?? '';
    if (start.isEmpty || end.isEmpty) return null;
    return ShowWindow(start: start, end: end);
  }
}

/// One line in the send log: what went out, when, and to which screen.
class SendEntry {
  SendEntry({
    required this.at,
    required this.screen,
    required this.count,
    required this.layout,
  });

  final String at;
  final String screen;
  final int count;
  final String layout;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'at': at,
    'screen': screen,
    'count': count,
    'layout': layout,
  };

  static SendEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String at = (raw['at'] as String?) ?? '';
    if (at.isEmpty) return null;
    return SendEntry(
      at: at,
      screen: (raw['screen'] as String?) ?? '',
      count: (raw['count'] as num?)?.toInt() ?? 0,
      layout: (raw['layout'] as String?) ?? '',
    );
  }
}

/// The company's own face on the reception screen: its name, and the picture
/// it signs with.
///
/// The picture is a file on the manager's machine. Empty means the logo the
/// program ships with, which is the mark the two programs already wear.
class CompanyBrand {
  CompanyBrand({this.name = '', this.logoPath = ''});

  /// The logo that travels with the program, used until the person picks one.
  static const String shippedLogo = 'assets/logo/kayan.png';

  String name;

  /// The picture file on this machine, or empty for [shippedLogo].
  String logoPath;

  bool get usesShippedLogo => logoPath.trim().isEmpty;

  /// The name the file is sent under: the screen keeps files by name, so a
  /// logo is never sent under a name another file already has.
  String get logoFileName {
    if (usesShippedLogo) return '';
    final int cut = logoPath.lastIndexOf(RegExp(r'[\\/]'));
    final String base = cut >= 0 ? logoPath.substring(cut + 1) : logoPath;
    return base.isEmpty ? 'logo.png' : base;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'logoPath': logoPath,
  };

  static CompanyBrand fromJson(Object? raw) {
    if (raw is! Map) return CompanyBrand();
    return CompanyBrand(
      name: (raw['name'] as String?) ?? '',
      logoPath: (raw['logoPath'] as String?) ?? '',
    );
  }
}

/// The show as it is kept on the manager's machine: the list, the shape, the
/// hours, and the log of what was sent.
class Presentation {
  Presentation({
    Playlist? playlist,
    List<ShowWindow>? windows,
    List<SendEntry>? log,
    Ticker? ticker,
    Power? power,
    CompanyBrand? brand,
    bool hideHeader = false,
    bool muteVideo = false,
  }) : playlist = playlist ?? Playlist(),
       windows = windows ?? <ShowWindow>[],
       log = log ?? <SendEntry>[],
       ticker = ticker ?? Ticker(),
       power = power ?? Power(),
       brand = brand ?? CompanyBrand(),
       hideHeader = hideHeader,
       muteVideo = muteVideo;

  Playlist playlist;
  final List<ShowWindow> windows;
  final List<SendEntry> log;
  Ticker ticker;
  Power power;
  CompanyBrand brand;

  /// True when the screen hides its own top bar, so the show covers the whole
  /// screen and the logo and the screen's name do not sit over it.
  bool hideHeader;

  /// True when the video's sound is off on the reception screen. Saved with
  /// the show and sent in every manifest, so it survives a screen restart.
  bool muteVideo;

  static const int logLimit = 50;

  void record(SendEntry entry) {
    log.insert(0, entry);
    if (log.length > logLimit) log.removeRange(logLimit, log.length);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'playlist': playlist.toJson(),
    'windows': windows.map((ShowWindow w) => w.toJson()).toList(),
    'log': log.map((SendEntry e) => e.toJson()).toList(),
    'ticker': ticker.toJson(),
    'power': power.toJson(),
    'brand': brand.toJson(),
    'hideHeader': hideHeader,
    'muteVideo': muteVideo,
  };

  static Presentation fromJson(Object? raw) {
    if (raw is! Map) return Presentation();
    final List<ShowWindow> windows = <ShowWindow>[];
    final Object? w = raw['windows'];
    if (w is List) {
      for (final Object? one in w) {
        final ShowWindow? x = ShowWindow.fromJson(one);
        if (x != null) windows.add(x);
      }
    }
    final List<SendEntry> log = <SendEntry>[];
    final Object? l = raw['log'];
    if (l is List) {
      for (final Object? one in l) {
        final SendEntry? x = SendEntry.fromJson(one);
        if (x != null) log.add(x);
      }
    }
    return Presentation(
      playlist: Playlist.fromJson(raw['playlist']),
      windows: windows,
      log: log,
      ticker: Ticker.fromJson(raw['ticker']),
      power: Power.fromJson(raw['power']),
      brand: CompanyBrand.fromJson(raw['brand']),
      hideHeader: (raw['hideHeader'] as bool?) ?? false,
      muteVideo: (raw['muteVideo'] as bool?) ?? false,
    );
  }
}

/// Reads and writes the show beside the program's own settings.
class PresentationStore {
  PresentationStore(this.file, this.presentation);

  final File file;
  final Presentation presentation;

  static Future<PresentationStore> load() async {
    final Directory dir = await AppSettings.dataDir();
    final File f = File(
      '${dir.path}${Platform.pathSeparator}presentation.json',
    );
    Presentation p = Presentation();
    if (await f.exists()) {
      try {
        p = Presentation.fromJson(jsonDecode(await f.readAsString()));
      } catch (_) {
        // A file this version cannot read is replaced by an empty show; the
        // person adds the files again instead of the program refusing to open.
      }
    }
    return PresentationStore(f, p);
  }

  Future<void> save() async {
    await file.writeAsString(jsonEncode(presentation.toJson()), flush: true);
  }
}
