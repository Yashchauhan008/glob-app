import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const String kApiUrl =
    String.fromEnvironment('API_URL', defaultValue: 'https://api.glob.yashchauhan.pro');

class ApiError implements Exception {
  final String message;
  final int status;
  ApiError(this.message, this.status);
  @override
  String toString() => message;
}

class Api {
  static SharedPreferences? _p;
  static String? token;
  static String? teamId;
  /// True while the person is in their own personal space (reopen the app there).
  static bool personal = false;
  static Map<String, dynamic>? user;

  /// Called when the server says the session is no longer valid.
  static void Function()? onSignedOut;

  static Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    token = _p!.getString('token');
    teamId = _p!.getString('team');
    personal = _p!.getBool('personal') ?? false;
    final u = _p!.getString('user');
    if (u != null) {
      try {
        user = jsonDecode(u) as Map<String, dynamic>;
      } catch (_) {}
    }
  }

  static Future<void> signIn(String t, Map<String, dynamic> u) async {
    token = t;
    user = u;
    await _p!.setString('token', t);
    await _p!.setString('user', jsonEncode(u));
  }

  static Future<void> persistUser() async {
    if (user != null) await _p?.setString('user', jsonEncode(user));
  }

  /// Sends a picture, voice note, video or document for use in chat. Returns {url, name, mime, kind, ...}.
  static Future<Map<String, dynamic>> upload(String path, String filename) async {
    final req = http.MultipartRequest('POST', Uri.parse('$kApiUrl/chat/upload'));
    req.headers.addAll(_headers(false));
    req.files.add(await http.MultipartFile.fromPath('file', path, filename: filename));
    final streamed = await req.send().timeout(const Duration(minutes: 4));
    final r = await http.Response.fromStream(streamed);
    dynamic data;
    try {
      data = jsonDecode(r.body);
    } catch (_) {}
    if (r.statusCode >= 400) {
      throw ApiError(data is Map && data['message'] != null ? '${data['message']}' : 'Upload failed', r.statusCode);
    }
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<void> setPersonal(bool on) async {
    personal = on;
    if (on) {
      teamId = null;
      await _p!.remove('team');
      await _p!.setBool('personal', true);
    } else {
      await _p!.remove('personal');
    }
  }

  static Future<void> setTeam(String? id) async {
    if (id != null && personal) {
      personal = false;
      await _p!.remove('personal');
    }
    teamId = id;
    if (id == null) {
      await _p!.remove('team');
    } else {
      await _p!.setString('team', id);
    }
  }

  static Future<void> signOut() async {
    token = null;
    teamId = null;
    personal = false;
    user = null;
    await _p!.remove('token');
    await _p!.remove('team');
    await _p!.remove('personal');
    await _p!.remove('user');
  }

  static Map<String, String> _headers(bool body) => {
        if (body) 'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
        if (teamId != null) 'X-Team-Id': teamId!,
      };

  static Future<dynamic> _send(String method, String path, [Object? body]) async {
    final uri = Uri.parse(kApiUrl + path);
    final h = _headers(body != null);
    http.Response r;
    try {
      switch (method) {
        case 'POST':
          r = await http.post(uri, headers: h, body: jsonEncode(body ?? {}));
          break;
        case 'PATCH':
          r = await http.patch(uri, headers: h, body: jsonEncode(body ?? {}));
          break;
        case 'PUT':
          r = await http.put(uri, headers: h, body: jsonEncode(body ?? {}));
          break;
        case 'DELETE':
          r = await http.delete(uri, headers: h);
          break;
        default:
          r = await http.get(uri, headers: h);
      }
    } catch (_) {
      throw ApiError('Cannot reach the server. Check your internet.', 0);
    }
    if (r.statusCode == 401 && token != null && !path.startsWith('/auth')) {
      await signOut();
      onSignedOut?.call();
      throw ApiError('Please sign in again.', 401);
    }
    if (r.statusCode == 204 || r.body.isEmpty) return null;
    dynamic data;
    try {
      data = jsonDecode(r.body);
    } catch (_) {
      data = r.body;
    }
    if (r.statusCode >= 400) {
      final msg = data is Map && data['message'] != null ? '${data['message']}' : 'Request failed';
      throw ApiError(msg, r.statusCode);
    }
    return data;
  }

  static Future<dynamic> get(String p) => _send('GET', p);
  static Future<dynamic> post(String p, [Object? b]) => _send('POST', p, b ?? {});
  static Future<dynamic> patch(String p, Object b) => _send('PATCH', p, b);
  static Future<dynamic> put(String p, Object b) => _send('PUT', p, b);
  static Future<dynamic> del(String p) => _send('DELETE', p);
}

List<Map<String, dynamic>> items(dynamic res) {
  final l = (res is Map ? res['items'] : null);
  if (l is! List) return [];
  return l.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}
