import 'parasite.dart';

/// Resolve by ID after collection; text-only notices retain the original file identity.
CaptureFile? findNotifiedCapture(
  Map<String, dynamic> notice,
  Iterable<CaptureFile> captures,
) {
  final id = notice['capture_id']?.toString() ?? '';
  final matches = captures.where((file) => id.isNotEmpty
      ? file.captureId == id
      : file.name == notice['name'] &&
          file.package == notice['package'] &&
          file.origin == notice['origin'] &&
          (!notice.containsKey('size') || file.size == notice['size']) &&
          (!notice.containsKey('mtime') || file.mtime == notice['mtime']));
  return matches.length == 1 ? matches.single : null;
}
