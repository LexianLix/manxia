import 'wifi_drop.dart';

Future<WifiDropServer> startWifiDropServer({
  required WifiDropUploadHandler onUpload,
  int port = 8088,
}) async {
  throw UnsupportedError('当前平台不支持局域网 Wi-Fi 传书服务，请使用本地文件导入。');
}
