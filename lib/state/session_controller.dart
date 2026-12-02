import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../services/lan_discovery.dart';

class SessionController extends ChangeNotifier {
  static const _keyServerUrl = 'dock_server_url';
  static const _keyAccessToken = 'dock_access_token';
  static const _keyUsername = 'dock_username';

  static const defaultServerUrl = 'http://localhost:8090';

  DockApiClient? _api;
  String _serverUrl = defaultServerUrl;
  String? _accessToken;
  User? _user;
  bool _isAdmin = false;
  List<int> _allowedLibraryIds = const [];
  List<Library> _libraries = const [];
  bool _initialized = false;
  bool _isRestoring = false;
  bool _hasSavedServerUrl = false;
  String? _sessionExpiredMessage;

  DockApiClient get api {
    _api ??= DockApiClient(
      baseUrl: _serverUrl,
      accessToken: _accessToken,
      onUnauthorized: _handleUnauthorized,
    );
    return _api!;
  }

  String get serverUrl => _serverUrl;
  String? get accessToken => _accessToken;
  User? get user => _user;
  bool get isAdmin => _isAdmin;
  List<int> get allowedLibraryIds => _allowedLibraryIds;
  List<Library> get libraries => _libraries;
  bool get isAuthenticated =>
      _accessToken != null && _accessToken!.isNotEmpty && _user != null;
  bool get initialized => _initialized;
  bool get isRestoring => _isRestoring;
  bool get hasSavedServerUrl => _hasSavedServerUrl;
  String? get sessionExpiredMessage => _sessionExpiredMessage;

  Future<List<DiscoveredServer>> discoverServers() => discoverLanServers();

  void clearSessionMessage() {
    if (_sessionExpiredMessage != null) {
      _sessionExpiredMessage = null;
      notifyListeners();
    }
  }

  Future<void> init() async {
    if (_initialized) return;
    _isRestoring = true;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString(_keyServerUrl);
      final savedToken = prefs.getString(_keyAccessToken);
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        _serverUrl = DockApiClient.normalizeBaseUrl(savedUrl);
        _hasSavedServerUrl = true;
      }
      _accessToken = savedToken;
      _rebuildClient();

      if (_accessToken != null && _accessToken!.isNotEmpty) {
        await refreshSession();
      }
    } catch (_) {
      // Clear stale token if server is unreachable or token is invalid on launch.
      _accessToken = null;
      _user = null;
    } finally {
      _initialized = true;
      _isRestoring = false;
      notifyListeners();
    }
  }

  void _rebuildClient() {
    _api = DockApiClient(
      baseUrl: _serverUrl,
      accessToken: _accessToken,
      onUnauthorized: _handleUnauthorized,
    );
  }

  void _handleUnauthorized() {
    if (!isAuthenticated) return;
    _sessionExpiredMessage = '登录凭据已过期，请重新登录';
    unawaited(logout(keepMessage: true));
  }

  Future<bool> checkServerAndNeedsSetup(String serverUrlInput) async {
    final normalized = DockApiClient.normalizeBaseUrl(serverUrlInput);
    final probeClient = DockApiClient(baseUrl: normalized);
    final ok = await probeClient.healthCheck();
    if (!ok) {
      throw const ApiException(0, '服务器健康检查未通过');
    }
    return probeClient.checkNeedsSetup();
  }

  Future<void> login({
    required String serverUrlInput,
    required String username,
    required String password,
    bool isSetup = false,
  }) async {
    final normalized = DockApiClient.normalizeBaseUrl(serverUrlInput);
    final client = DockApiClient(
      baseUrl: normalized,
      onUnauthorized: _handleUnauthorized,
    );

    final AuthSessionResponse session = isSetup
        ? await client.setupAdmin(username.trim(), password)
        : await client.login(username.trim(), password);

    _serverUrl = normalized;
    _accessToken = session.accessToken;
    _user = session.user;
    _sessionExpiredMessage = null;
    _rebuildClient();

    await _loadMeAndLibraries();
    await _persistSession();
    notifyListeners();
  }

  Future<void> refreshSession() async {
    if (_accessToken == null || _accessToken!.isEmpty) return;
    await _loadMeAndLibraries();
    notifyListeners();
  }

  Future<void> refreshLibraries() async {
    if (!isAuthenticated) return;
    _libraries = await api.getLibraries();
    notifyListeners();
  }

  Future<void> _loadMeAndLibraries() async {
    final me = await api.getMe();
    _user = me.user;
    _isAdmin = me.isAdmin;
    _allowedLibraryIds = me.allowedLibraryIds;
    _libraries = await api.getLibraries();
  }

  Future<void> _persistSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyServerUrl, _serverUrl);
    if (_accessToken != null && _accessToken!.isNotEmpty) {
      await prefs.setString(_keyAccessToken, _accessToken!);
    } else {
      await prefs.remove(_keyAccessToken);
    }
    if (_user != null) {
      await prefs.setString(_keyUsername, _user!.username);
    }
  }

  Future<String?> getLastSavedUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUsername);
  }

  Future<void> logout({bool keepMessage = false}) async {
    _accessToken = null;
    _user = null;
    _isAdmin = false;
    _allowedLibraryIds = const [];
    _libraries = const [];
    if (!keepMessage) {
      _sessionExpiredMessage = null;
    }
    _rebuildClient();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyAccessToken);
    notifyListeners();
  }
}
