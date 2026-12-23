# Arquitectura de seguridad de borde: Keycloak + Kong + gRPC

Esta guía explica cómo se aplica la regla **Edge Security** del
[Rust Standard](../../resources/document_standards/rust-standard.md) (Sección 5)
a una app móvil Flutter que llama a microservicios gRPC en Rust. La regla es
lo que el revisor `egm-rust-reviewer` exige en los diseños; esta guía muestra
cómo cumplirla, con archivos de ejemplo para adaptar:

| Archivo | Contenido |
| --- | --- |
| [docker-compose.yml](docker-compose.yml) | Kong, Keycloak con su Postgres y un microservicio, en tres redes. |
| [keycloak/realm-app.json](keycloak/realm-app.json) | Realm importable: cliente público con PKCE S256, tiempos de vida, mappers de `aud` y `roles`. |
| [kong/kong.yml](kong/kong.yml) | Configuración declarativa de Kong: rutas gRPC, `jwt`, rate limit por usuario, ruta pública de Keycloak. |
| [scripts/jwks-to-kong.sh](scripts/jwks-to-kong.sh) | Genera el bloque `jwt_secrets` de `kong.yml` desde el JWKS de Keycloak. |
| [scripts/apply-kong-config.sh](scripts/apply-kong-config.sh) | Valida `kong.yml` y lo carga en Kong sin reiniciar. |
| [rust/auth.rs](rust/auth.rs) | Verificación del JWT en el microservicio (interceptor de tonic). |
| [flutter/auth_session.dart](flutter/auth_session.dart) | Login con PKCE, refresh con rotación y logout. |
| [flutter/auth_interceptor.dart](flutter/auth_interceptor.dart) | Interceptor gRPC que adjunta el token y reintenta ante `UNAUTHENTICATED`. |

Los dominios (`example.com`), el realm (`app`), el cliente (`mobile-app`) y
el servicio (`users.v1.UserService`) son ejemplos: hay que reemplazarlos.

## 1. Decisiones y diferencias con el pedido original

El pedido original proponía Kong OSS con el plugin de terceros
`kong-plugin-jwt-keycloak` y que Kong inyectara la identidad en la metadata
hacia los servicios. Estas son las decisiones que se tomaron y por qué:

1. **Plugin `jwt` oficial de Kong, no `kong-plugin-jwt-keycloak`.** El plugin
   de terceros solo declara pruebas hasta Kong 1.4 y Keycloak 7, y su última
   versión publicada tiene años. El plugin `jwt` viene incluido en Kong, está
   mantenido y no necesita una imagen Docker propia. Lo que se pierde es la
   descarga automática del JWKS: las claves públicas de Keycloak se copian a
   `kong.yml` (sección 5) y una rotación es un cambio de configuración, que
   Kong aplica en caliente sin reiniciar.
2. **Kong Gateway OSS 3.9.x.** Kong no publica imágenes ni paquetes open
   source después de la 3.9 (las imágenes 3.10+ son Enterprise). Se usa
   `kong:3.9.5` y hay que seguir sus parches. Cambiar a Kong Enterprise o a
   otro gateway es una decisión de arquitectura que va en un diseño.
3. **DB-less, no Postgres.** `kong.yml` se versiona y se revisa en un PR como
   cualquier código, no hay una base de datos más que proteger ni respaldar,
   y cada nodo arranca solo con su archivo. Lo que no se puede hacer es
   modificar entidades sueltas con la Admin API (se recarga el archivo
   entero), y el rate limit cuenta por nodo (`policy: local`) salvo que se
   agregue Redis. Para este caso, eso no es una limitación.
4. **El servicio vuelve a validar el JWT; Kong no inyecta identidad.** Kong
   reenvía el header `authorization` sin cambios y cada microservicio valida
   firma, `iss`, `aud` y `exp`. Dos razones: el plugin `jwt` de Kong **no
   valida `iss` ni `aud`**, y unos headers `x-user-id` o `x-roles` serían
   confiables solo mientras nadie llegue al servicio sin pasar por Kong. Si
   eso falla (una regla de red mal hecha, un pod expuesto), cualquiera podría
   hacerse pasar por cualquier usuario. Validar el token en el servicio cuesta
   microsegundos y elimina ese riesgo (zero trust).
5. **Excepción P2P acotada.** Solo el tráfico peer-to-peer (WebRTC: medios o
   data channels) no pasa por Kong. El servidor de señalización sí: es un
   servicio más detrás de Kong (stream gRPC o WebSocket) con el mismo
   chequeo de JWT, y entrega credenciales TURN de vida corta.
6. **Rate limit por usuario real.** Kong OSS no limita por un claim del JWT.
   Se resuelve con `pre-function` + `rate-limiting` por header (sección 5.3).
7. **Reintento ante `UNAUTHENTICATED` fuera del interceptor.** Un interceptor
   gRPC de Dart devuelve la llamada de forma síncrona y no puede repetirla.
   El token se renueva antes de cada llamada si está por vencer, y el
   reintento único va en `withAuthRetry` (sección 8).

## 2. Componentes y redes

```mermaid
flowchart LR
  app[App Flutter] -- "gRPC/TLS (HTTP/2) :443" --> kong
  app -- "OIDC por navegador del sistema :443" --> kong
  app -. "WebRTC P2P (única excepción)" .- peer[Otro dispositivo]
  subgraph edge[red edge]
    kong[Kong 3.9 DB-less]
  end
  subgraph backend[red backend, interna]
    kc[Keycloak 26]
    svc[Microservicios gRPC]
    sig[Señalización]
  end
  subgraph identity[red identity, interna]
    db[(Postgres de Keycloak)]
  end
  kong -- "/realms/*" --> kc
  kong -- "gRPC mTLS" --> svc
  kong -- "gRPC/WebSocket mTLS" --> sig
  svc -- "JWKS (HTTP interno)" --> kc
  kc --> db
```

* Solo Kong publica un puerto (443). Los microservicios no tienen `ports` ni
  DNS público.
* Kong expone de Keycloak solo `/realms/` y `/resources/` (login, token,
  JWKS, logout). La consola y la API de administración (`/admin`) quedan
  fuera; se usan por VPN con `KC_HOSTNAME_ADMIN`.
* La Admin API de Kong escucha en el loopback del contenedor.

## 3. Flujo de seguridad de punta a punta

```mermaid
sequenceDiagram
  autonumber
  participant A as App Flutter
  participant B as Navegador del sistema
  participant K as Kong
  participant KC as Keycloak
  participant S as Microservicio gRPC
  A->>A: genera code_verifier y code_challenge (S256)
  A->>B: abre /auth?response_type=code&code_challenge=...
  B->>K: HTTPS
  K->>KC: /realms/app/protocol/openid-connect/auth
  KC-->>B: login (usuario, contraseña, MFA)
  B-->>A: redirect com.example.app:/oauthredirect?code=...
  A->>K: POST /token (code + code_verifier)
  K->>KC: proxy
  KC-->>A: access token (5 min), refresh token (rota), id token
  A->>A: refresh e id token al Keychain/Keystore, access token en memoria
  A->>K: gRPC + metadata authorization: Bearer <access token>
  K->>K: pre-function: sub → x-rate-subject
  K->>K: jwt: busca la clave por kid, valida firma RS256 y exp
  K->>K: rate-limiting por x-rate-subject
  K->>S: gRPC por mTLS, authorization sin cambios
  S->>S: valida firma (JWKS en caché), iss, aud, exp
  S->>S: AuthenticatedCaller → tipo de dominio → caso de uso (autorización)
  S-->>A: respuesta
  Note over A,K: token inválido o vencido → 401 → grpc-status 16 (UNAUTHENTICATED)
  A->>K: POST /token (grant_type=refresh_token)
  KC-->>A: tokens nuevos; el refresh token anterior queda inválido
```

## 4. Keycloak

El archivo [keycloak/realm-app.json](keycloak/realm-app.json) se importa al
arrancar (`start --import-realm`). Cada valor y su motivo:

**Realm**

| Ajuste | Valor | Motivo |
| --- | --- | --- |
| `sslRequired` | `all` | Todo pasa por TLS (lo termina Kong). |
| `accessTokenLifespan` | 300 s | El access token no se puede revocar en Kong; 5 minutos acota el daño si se filtra. |
| `revokeRefreshToken` + `refreshTokenMaxReuse` | `true`, `0` | Rotación: cada refresh token sirve una vez. Si se usa dos veces (robo), Keycloak lo rechaza. |
| `ssoSessionIdleTimeout` | 7 días | En una app móvil equivale a "cerrar sesión tras 7 días sin abrirla". Ajustar al producto. |
| `ssoSessionMaxLifespan` | 30 días | Obliga a volver a autenticarse cada 30 días. |
| `bruteForceProtected` | `true` | Bloqueo temporal tras 5 intentos fallidos. |
| `registrationAllowed` | `false` | Habilitar solo si el producto tiene registro abierto. |

**Cliente `mobile-app`**

| Ajuste | Valor | Motivo |
| --- | --- | --- |
| `publicClient` | `true` | Una app no puede guardar un secreto: cualquiera puede extraerlo del binario. |
| `standardFlowEnabled` | `true` | Authorization Code. |
| `pkce.code.challenge.method` | `S256` | Keycloak rechaza peticiones sin PKCE S256. |
| `implicitFlowEnabled`, `directAccessGrantsEnabled` | `false` | Sin Implicit ni password grant. |
| Device flow, CIBA, service account | desactivados | El cliente solo hace login interactivo. |
| `redirectUris` | `com.example.app:/oauthredirect` | Esquema privado con el dominio invertido (RFC 8252), sin comodines. |
| `post.logout.redirect.uris` | `com.example.app:/logout` | Destino permitido tras el logout. |

**Mappers del cliente**

* `audience-grpc-api` (Audience): agrega `grpc-api` al `aud` del access
  token. Sin él, `aud` es `account` y los servicios rechazan el token.
* `roles-flat` (User Realm Role): copia los roles del realm a un claim
  `roles` plano (`["user"]`), más simple de leer que `realm_access.roles`.

El claim `sub` lo agrega el client scope por defecto `basic` de Keycloak 26.
En la app se pide solo el scope `openid`; no se pide `offline_access`.

## 5. Kong

### 5.1 Listener y mTLS hacia los servicios

En [docker-compose.yml](docker-compose.yml):

* `KONG_PROXY_LISTEN: "0.0.0.0:8443 http2 ssl"`: sin `http2`, gRPC no
  funciona. El certificado de `KONG_SSL_CERT` cubre `api.example.com` y
  `auth.example.com`.
* `KONG_CLIENT_SSL=on` con `KONG_CLIENT_SSL_CERT` y `KONG_CLIENT_SSL_CERT_KEY`:
  Kong presenta ese certificado a los servicios (mTLS). Cada servicio exige un
  certificado firmado por la CA interna (`TLS_CLIENT_CA`).
* En `kong.yml`, cada service usa `protocol: grpcs`, `tls_verify: true` y la
  CA interna en `ca_certificates`.
* `KONG_HEADERS: "off"` oculta la versión de Kong y las latencias.

### 5.2 Rutas gRPC

Una ruta gRPC usa el path completo del servicio protobuf
(`/users.v1.UserService/`), `protocols: [grpcs]` y `strip_path: false`: si
Kong recortara el path, el servicio no encontraría el método.

### 5.3 Plugins y su orden

Kong ejecuta los plugins por prioridad, de mayor a menor:

1. **`pre-function` (1000000)** borra cualquier `x-rate-subject` que mande el
   cliente y copia ahí el `sub` del token. Todavía no valida nada.
2. **`jwt` (1450)** busca la clave por el `kid` del header del token
   (`key_claim_name: kid`), valida la firma RS256 y `exp`, y limita la vida
   del token (`maximum_expiration: 600`). Los tokens por query string o
   cookie están desactivados (`uri_param_names: []`, `cookie_names: []`).
   Un token inválido termina con 401, que Kong traduce a `grpc-status: 16`.
3. **`rate-limiting` (910)** cuenta por `x-rate-subject`. Solo llegan tokens
   con firma válida, así que nadie puede inventarse un `sub` para esquivar el
   límite. El exceso termina con 429, que Kong traduce a `grpc-status: 8`.

`pre-function` corre en el sandbox de Kong; por eso `docker-compose.yml`
habilita los módulos `ngx.base64` y `cjson.safe` en
`KONG_UNTRUSTED_LUA_SANDBOX_REQUIRES`. Con más de un nodo de Kong, cambiar
`policy: local` por `redis` para que el límite sea global.

La ruta de Keycloak tiene su propio límite por IP (60 por minuto). Ajustarlo
si muchos usuarios comparten IP (redes móviles con NAT).

### 5.4 Cargar la configuración

```sh
cd docs/edge_security
scripts/apply-kong-config.sh
```

El script valida el archivo con `kong config parse` y lo carga con
`POST /config`. Kong reemplaza la configuración entera en caliente, sin
reiniciar ni cortar conexiones.

## 6. Rotación de claves de firma

`kong.yml` tiene una entrada `jwt_secrets` por clave de firma de Keycloak. El
bloque se genera con:

```sh
scripts/jwks-to-kong.sh https://auth.example.com/realms/app
```

Para rotar sin rechazar tokens válidos:

1. En Keycloak (Realm settings → Keys → Providers), agregar un proveedor
   `rsa-generated` nuevo **pasivo** (enabled, no active). Keycloak lo publica
   en el JWKS pero todavía no firma con él.
2. Regenerar `jwt_secrets`, que ahora tiene las dos claves, y aplicar
   `kong.yml`.
3. Activar la clave nueva en Keycloak con la prioridad más alta.
4. Esperar al menos la vida del access token (5 minutos) y desactivar la
   clave vieja.
5. Regenerar `jwt_secrets` y aplicar `kong.yml` otra vez.

Los microservicios no necesitan nada: refrescan el JWKS cada 5 minutos y en
cuanto ven un `kid` desconocido.

## 7. Microservicio gRPC (Rust)

[rust/auth.rs](rust/auth.rs) es el módulo `auth` del crate
`infrastructure`. Se compiló con `jsonwebtoken` 12 y `tonic` 0.14, y se
probó con un token válido, uno de otra audiencia y uno con `kid`
desconocido.

* `JwtVerifier::load` descarga el JWKS al arrancar: si Keycloak no responde,
  el servicio no arranca.
* `keep_keys_fresh` corre en una tarea de Tokio y actualiza las claves. El
  interceptor de tonic es síncrono y solo lee la caché.
* `check` es el interceptor: valida el token y guarda un
  `AuthenticatedCaller` en las extensiones de la petición.

```rust
let verifier = JwtVerifier::load(&oidc, &http).await?;
tokio::spawn(verifier.clone().keep_keys_fresh(http, oidc.jwks_url.clone()));
let users = UserServiceServer::with_interceptor(service, move |request| verifier.check(request));
```

Según la arquitectura del estándar (Sección 5):

* El servicio tonic lee `AuthenticatedCaller` de `request.extensions()`, lo
  convierte a un tipo de dominio (por ejemplo, un `Caller` con un newtype
  `UserId` y un enum `Role`) y lo pone en el comando.
* La autorización ("solo admin", "solo el dueño del recurso") es una regla
  del caso de uso en `application`, con su código. Su `Violation` se mapea a
  `PermissionDenied`; un token ausente o inválido, a `Unauthenticated`.
* El servidor tonic usa TLS con `client_ca_root` (la CA interna) para exigir
  el certificado cliente de Kong.

## 8. Flutter

Paquetes: `flutter_appauth` 13, `flutter_secure_storage` 11 y `grpc` 5.

* **Login** ([auth_session.dart](flutter/auth_session.dart)):
  `authorizeAndExchangeCode` abre el navegador del sistema; AppAuth genera el
  `code_verifier` y manda el challenge S256. Nunca un WebView: la app podría
  leer la contraseña que escribe el usuario.
* **Almacenamiento**: el refresh token y el id token van al Keychain (iOS,
  `first_unlock_this_device`, no migra a otro dispositivo) o al Keystore
  (Android, AES-GCM por defecto en la versión 11). El access token queda solo
  en memoria. Nada de esto se loguea.
* **Renovación**: `accessToken()` renueva el token si vence en menos de 30
  segundos. Los refresh concurrentes comparten una sola petición: con la
  rotación activa, dos peticiones con el mismo refresh token harían que
  Keycloak rechace la segunda. Si Keycloak responde `invalid_grant`, la
  sesión terminó y la app muestra el login; un error de red no borra la
  sesión.
* **Llamadas gRPC** ([auth_interceptor.dart](flutter/auth_interceptor.dart)):
  `AuthInterceptor` agrega `authorization` en un `MetadataProvider`, que
  puede esperar el refresh. `withAuthRetry` repite una vez la llamada que
  falló con `UNAUTHENTICATED`, después de forzar un refresh.
* **Logout**: borra los tokens del dispositivo y llama a `endSession` de
  Keycloak, que cierra la sesión e invalida sus refresh tokens.

Configuración de plataforma de `flutter_appauth`: en Android,
`manifestPlaceholders["appAuthRedirectScheme"] = "com.example.app"`; en iOS,
el esquema en `CFBundleURLTypes` de `Info.plist`.

## 9. Checklist de endurecimiento

- [ ] TLS 1.2+ en el listener público de Kong, con certificado válido para
      `api` y `auth`.
- [ ] mTLS de Kong a cada microservicio (`KONG_CLIENT_SSL` + `TLS_CLIENT_CA`)
      y `tls_verify: true` en cada service de `kong.yml`.
- [ ] Ningún microservicio con puerto publicado, `LoadBalancer`, `NodePort`
      o DNS público. En Kubernetes, una `NetworkPolicy` que solo admita
      tráfico desde Kong.
- [ ] Admin API de Kong solo en loopback; consola y API de administración de
      Keycloak solo por VPN.
- [ ] Cada microservicio valida firma, `iss`, `aud` y `exp`, y no lee
      identidad de headers.
- [ ] Cliente público con PKCE S256; Implicit, password grant y device flow
      desactivados; redirect URIs exactas.
- [ ] Access token ≤ 5 minutos; rotación de refresh tokens con reuso 0.
- [ ] Rate limit por usuario en las rutas gRPC y por IP en Keycloak;
      protección contra fuerza bruta de Keycloak activa.
- [ ] Logout con `endSession`. Para revocación inmediata (cuenta
      comprometida): deshabilitar el usuario en Keycloak y cerrar sus
      sesiones. El access token vigente dura como máximo 5 minutos más; las
      operaciones críticas que no toleran esa ventana usan introspección.
- [ ] Rotación de claves de Keycloak según la sección 6.
- [ ] Kong en el último parche de 3.9 y Keycloak en el último de 26.x.
- [ ] `kong.yml`, el realm exportado y los certificados de prueba en Git;
      claves privadas y contraseñas fuera de Git.
- [ ] La señalización P2P detrás de Kong; credenciales TURN de vida corta.

## 10. Qué se verificó y qué no

Verificado en diciembre de 2026:

* Versiones: Keycloak 26.8.4, imagen `kong:3.9.5`, `jsonwebtoken` 12,
  `flutter_appauth` 13.3, `flutter_secure_storage` 11.2, `grpc` (Dart) 5.2.
* En el código fuente de Kong 3.9.1: el plugin `jwt` busca `key_claim_name`
  en el payload y en el header del token; `jwt` y `rate-limiting` admiten
  `grpc`/`grpcs`; las prioridades de la sección 5.3; la traducción de 401 a
  `grpc-status` 16 y de 429 a 8; `client_ssl` aplica también a gRPC.
* Las firmas de las APIs de Dart usadas, leídas del código de cada paquete.
* `rust/auth.rs` compila y pasa sus tests.
* La conversión x5c → clave pública de `jwks-to-kong.sh`.

No verificado (no había Docker ni Flutter en la máquina donde se escribió):

* Levantar el `docker-compose.yml` completo y el flujo de login real.
* El `pre-function` del rate limit dentro del sandbox de Kong.
* Que `kong.yml` pase `kong config parse` una vez completados los
  certificados y las claves.
* Compilar los archivos Dart dentro de una app.

Antes de usar esto en producción, probarlo en un entorno de staging.
