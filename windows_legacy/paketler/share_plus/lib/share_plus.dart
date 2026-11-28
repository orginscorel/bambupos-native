/// Windows Legacy: paylaşım sayfası yok. Ana kod bu API'yi yalnız Android/iOS'ta çağırır.
library share_plus;

class XFile {
  XFile(this.path, {this.mimeType, this.name});
  final String path;
  final String? mimeType;
  final String? name;
}

class ShareParams {
  const ShareParams({this.text, this.subject, this.title, this.files, this.uri});
  final String? text;
  final String? subject;
  final String? title;
  final List<XFile>? files;
  final Uri? uri;
}

enum ShareResultStatus { success, dismissed, unavailable }

class ShareResult {
  const ShareResult(this.raw, this.status);
  final String raw;
  final ShareResultStatus status;
}

class SharePlus {
  SharePlus._();
  static final SharePlus instance = SharePlus._();

  Future<ShareResult> share(ShareParams params) async =>
      throw UnsupportedError('Paylaşım Windows Legacy sürümünde yok.');
}
