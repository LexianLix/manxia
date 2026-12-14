import 'dart:typed_data';
import 'wifi_drop_stub.dart' if (dart.library.io) 'wifi_drop_io.dart' as impl;

typedef WifiDropUploadHandler =
    Future<String> Function(String fileName, Uint8List bytes);

abstract class WifiDropServer {
  String get url;
  bool get running;
  Future<void> stop();
}

Future<WifiDropServer> startWifiDropServer({
  required WifiDropUploadHandler onUpload,
  int port = 8088,
}) => impl.startWifiDropServer(onUpload: onUpload, port: port);
