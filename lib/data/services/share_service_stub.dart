import 'dart:typed_data';

/// Non-web stub for browser file download.
bool downloadBytesOnWeb({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) => false;

/// Non-web stub for browser file picker.
Future<Uint8List?> pickFileBytesOnWeb({required String accept}) async => null;

/// Non-web stub for opening a page in a new tab.
bool openUrlOnWeb(String url) => false;

/// Non-web stub for opening the phone app.
bool openDialerOnWeb(String phone) => false;
