import 'package:web/web.dart' as web;

String? readDashboard(String key) => web.window.localStorage.getItem(key);
void writeDashboard(String key, String value) =>
    web.window.localStorage.setItem(key, value);
