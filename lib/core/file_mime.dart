/// The type of a file from its name.
///
/// The receiving side shows a picture as a picture and a document as a
/// document from this, so a wrong type makes a photo arrive as a nameless
/// box. `application/pdf` and the Office types are written out because the
/// short form `application/pdf` is only right when the extension is known.
library;

const Map<String, String> _known = <String, String>{
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
  'heic': 'image/heic',
  'heif': 'image/heif',
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx':
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'txt': 'text/plain',
  'csv': 'text/csv',
  'rtf': 'application/rtf',
  'mp4': 'video/mp4',
  'mov': 'video/quicktime',
  'mkv': 'video/x-matroska',
  'avi': 'video/x-msvideo',
  'mp3': 'audio/mpeg',
  'wav': 'audio/wav',
  'm4a': 'audio/mp4',
  'zip': 'application/zip',
  'rar': 'application/vnd.rar',
  '7z': 'application/x-7z-compressed',
  'apk': 'application/vnd.android.package-archive',
};

/// The type of the file whose name is [name], from its extension.
///
/// A name with no extension is a plain binary file, which is what every
/// program understands as "a file with no particular kind".
String mimeForName(String name) {
  final int dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return 'application/octet-stream';
  final String ext = name.substring(dot + 1).toLowerCase();
  return _known[ext] ?? 'application/$ext';
}
