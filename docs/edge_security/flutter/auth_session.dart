// Sesión OIDC de la app: login con Authorization Code + PKCE (S256, lo hace
// AppAuth), refresh con rotación y logout. Paquetes: flutter_appauth ^13.3.0,
// flutter_secure_storage ^11.2.0. Ver docs/edge_security/README.md.
//
// - El access token vive solo en memoria (dura 5 minutos).
// - El refresh token y el id token van al Keychain / Keystore.
// - Los refresh concurrentes comparten una sola petición: con rotación, un
//   refresh token sirve una vez y una segunda petición con el mismo token
//   haría que Keycloak cierre la sesión.

import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AuthConfig {
  const AuthConfig({
    required this.issuer,
    required this.clientId,
    required this.redirectUrl,
    required this.postLogoutRedirectUrl,
    this.scopes = const ['openid'],
  });

  /// https://auth.example.com/realms/app
  final String issuer;

  /// mobile-app
  final String clientId;

  /// com.example.app:/oauthredirect
  final String redirectUrl;

  /// com.example.app:/logout
  final String postLogoutRedirectUrl;

  final List<String> scopes;
}

/// No hay sesión válida: la app tiene que mostrar el login.
class NotAuthenticated implements Exception {
  const NotAuthenticated();
}

class AuthSession {
  AuthSession(
    this._config, {
    FlutterAppAuth appAuth = const FlutterAppAuth(),
    FlutterSecureStorage storage = const FlutterSecureStorage(
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    ),
  })  : _appAuth = appAuth,
        _storage = storage;

  static const _refreshTokenKey = 'auth.refresh_token';
  static const _idTokenKey = 'auth.id_token';
  static const _expiryMargin = Duration(seconds: 30);

  final AuthConfig _config;
  final FlutterAppAuth _appAuth;
  final FlutterSecureStorage _storage;

  String? _accessToken;
  DateTime? _expiresAt;
  Future<String>? _refreshing;

  /// Abre el navegador del sistema (nunca un WebView) con PKCE S256.
  Future<void> login() async {
    final response = await _appAuth.authorizeAndExchangeCode(
      AuthorizationTokenRequest(
        _config.clientId,
        _config.redirectUrl,
        issuer: _config.issuer,
        scopes: _config.scopes,
      ),
    );
    await _store(response);
  }

  /// Token vigente; lo renueva si vence en menos de 30 segundos o si
  /// [forceRefresh] es true. Lanza [NotAuthenticated] si no hay sesión.
  Future<String> accessToken({bool forceRefresh = false}) {
    final token = _accessToken;
    final expiresAt = _expiresAt;
    if (!forceRefresh &&
        token != null &&
        expiresAt != null &&
        DateTime.now().isBefore(expiresAt.subtract(_expiryMargin))) {
      return Future.value(token);
    }
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  /// Cierra la sesión local siempre, y la de Keycloak (end-session) si hay
  /// red. Cerrar la sesión de Keycloak invalida sus refresh tokens.
  Future<void> logout() async {
    final idToken = await _storage.read(key: _idTokenKey);
    await _clear();
    try {
      await _appAuth.endSession(
        EndSessionRequest(
          idTokenHint: idToken,
          postLogoutRedirectUrl: _config.postLogoutRedirectUrl,
          issuer: _config.issuer,
        ),
      );
    } on FlutterAppAuthPlatformException {
      // Sin red o navegador cerrado: la sesión de Keycloak vence por
      // inactividad (SSO Session Idle) y el dispositivo ya no tiene tokens.
    }
  }

  Future<String> _refresh() async {
    final refreshToken = await _storage.read(key: _refreshTokenKey);
    if (refreshToken == null) throw const NotAuthenticated();
    final TokenResponse response;
    try {
      response = await _appAuth.token(
        TokenRequest(
          _config.clientId,
          _config.redirectUrl,
          issuer: _config.issuer,
          refreshToken: refreshToken,
          scopes: _config.scopes,
        ),
      );
    } on FlutterAppAuthPlatformException catch (e) {
      // invalid_grant: sesión cerrada, vencida o token reutilizado. Otros
      // errores (red) no borran la sesión: se reintenta en la próxima llamada.
      if (e.platformErrorDetails.error == FlutterAppAuthOAuthError.invalidGrant) {
        await _clear();
        throw const NotAuthenticated();
      }
      rethrow;
    }
    return _store(response);
  }

  Future<String> _store(TokenResponse response) async {
    final accessToken = response.accessToken;
    final refreshToken = response.refreshToken;
    if (accessToken == null || refreshToken == null) {
      throw const NotAuthenticated();
    }
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
    final idToken = response.idToken;
    if (idToken != null) await _storage.write(key: _idTokenKey, value: idToken);
    _accessToken = accessToken;
    _expiresAt = response.accessTokenExpirationDateTime ??
        DateTime.now().add(const Duration(minutes: 1));
    return accessToken;
  }

  Future<void> _clear() async {
    _accessToken = null;
    _expiresAt = null;
    await _storage.delete(key: _refreshTokenKey);
    await _storage.delete(key: _idTokenKey);
  }
}
