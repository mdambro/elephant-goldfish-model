// Adjunta el access token a cada llamada gRPC y reintenta una vez ante
// UNAUTHENTICATED (16). Paquete: grpc ^5.2.1. Ver docs/edge_security/README.md.
//
// Uso:
//   final channel = ClientChannel('api.example.com',
//       port: 443,
//       options: const ChannelOptions(credentials: ChannelCredentials.secure()));
//   final users = UserServiceClient(channel,
//       interceptors: [AuthInterceptor(session)]);
//   final user = await withAuthRetry(session, () => users.getUser(request));

import 'package:grpc/grpc.dart';

import 'auth_session.dart';

class AuthInterceptor extends ClientInterceptor {
  AuthInterceptor(this._session);

  final AuthSession _session;

  // MetadataProvider: corre antes de enviar cada llamada y puede esperar un
  // refresh. Si lanza algo que no es GrpcError, grpc lo reporta como
  // UNAVAILABLE, por eso NotAuthenticated se convierte en UNAUTHENTICATED.
  Future<void> _attachToken(Map<String, String> metadata, String uri) async {
    try {
      metadata['authorization'] = 'Bearer ${await _session.accessToken()}';
    } on NotAuthenticated {
      throw GrpcError.unauthenticated('login required');
    }
  }

  CallOptions _withToken(CallOptions options) =>
      options.mergedWith(CallOptions(providers: [_attachToken]));

  @override
  ResponseFuture<R> interceptUnary<Q, R>(
    ClientMethod<Q, R> method,
    Q request,
    CallOptions options,
    ClientUnaryInvoker<Q, R> invoker,
  ) =>
      invoker(method, request, _withToken(options));

  @override
  ResponseStream<R> interceptStreaming<Q, R>(
    ClientMethod<Q, R> method,
    Stream<Q> requests,
    CallOptions options,
    ClientStreamingInvoker<Q, R> invoker,
  ) =>
      invoker(method, requests, _withToken(options));
}

/// Ejecuta una llamada unaria y, si falla con UNAUTHENTICATED, fuerza un
/// refresh y la repite una sola vez. Es seguro repetirla: Kong o el chequeo
/// de JWT del servicio la rechazaron antes de ejecutar el caso de uso.
/// Si el refresh tampoco sirve, el error llega a la UI, que muestra el login.
Future<R> withAuthRetry<R>(
  AuthSession session,
  Future<R> Function() call,
) async {
  try {
    return await call();
  } on GrpcError catch (e) {
    if (e.code != StatusCode.unauthenticated) rethrow;
    await session.accessToken(forceRefresh: true); // NotAuthenticated → login
    return call();
  }
}
