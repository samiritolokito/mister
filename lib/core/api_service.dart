import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  String? baseUrl;
  String? token;
  ApiService({this.baseUrl, this.token});

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    baseUrl = p.getString('base_url');
    token = p.getString('token');
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    if (baseUrl != null) p.setString('base_url', baseUrl!);
    if (token != null) p.setString('token', token!);
  }

  Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('token');
    token = null;
  }

  Uri _u(String path) => Uri.parse('${baseUrl ?? ''}$path');

  Map<String, String> get _h => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<http.Response> get(String path) => http.get(_u(path), headers: _h);
  Future<http.Response> post(String path, [Object? body]) =>
      http.post(_u(path), headers: _h, body: body == null ? null : jsonEncode(body));
  Future<http.Response> put(String path, [Object? body]) =>
      http.put(_u(path), headers: _h, body: body == null ? null : jsonEncode(body));
}
