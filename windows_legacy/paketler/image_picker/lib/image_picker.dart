// BamBumPOS Windows Legacy yedeği: görsel seçici yok. Ana kod `gorselSeciciVar`
// yerine çağırırsa UnsupportedError alır ve "bu cihazda desteklenmiyor" der.
import 'dart:typed_data';

enum ImageSource { camera, gallery }

class XFile {
  XFile(this.path, {this.name = ''});
  final String path;
  final String name;
  Future<Uint8List> readAsBytes() async => Uint8List(0);
}

class ImagePicker {
  /// Windows Legacy: desteklenmez.
  static const bool bbDesteklenmez = true;

  Future<XFile?> pickImage({required ImageSource source, double? maxWidth, double? maxHeight, int? imageQuality}) async =>
      throw UnsupportedError('Görsel seçimi Windows 7 derlemesinde yok.');
}
