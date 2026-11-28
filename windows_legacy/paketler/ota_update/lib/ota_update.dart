/// Windows Legacy: APK güncellemesi yok. Ana kod yalnız Android'de çağırır.
library ota_update;

// ignore_for_file: constant_identifier_names
enum OtaStatus {
  DOWNLOADING,
  INSTALLING,
  INSTALLATION_DONE,
  ALREADY_RUNNING_ERROR,
  PERMISSION_NOT_GRANTED_ERROR,
  INTERNAL_ERROR,
  DOWNLOAD_ERROR,
  CHECKSUM_ERROR,
  INSTALLATION_ERROR,
  CANCELED,
}

class OtaEvent {
  OtaEvent(this.status, this.value);
  final OtaStatus status;
  final String? value;
}

class OtaUpdate {
  Stream<OtaEvent> execute(String url, {Map<String, String> headers = const {}, String? destinationFilename, String? sha256checksum, String? androidProviderAuthority}) =>
      Stream<OtaEvent>.value(OtaEvent(OtaStatus.INTERNAL_ERROR, 'Windows Legacy sürümünde APK güncellemesi yok'));

  Future<void> cancel() async {}
}
