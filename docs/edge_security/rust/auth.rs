// Verificación de JWT en un microservicio tonic (módulo `auth` del crate
// `infrastructure`). Ver docs/edge_security/README.md, sección 6.
//
// Cargo.toml (diciembre de 2026):
//   jsonwebtoken = { version = "12", features = ["rust_crypto"] }
//   reqwest = { version = "0.13", default-features = false, features = ["json", "rustls"] }
//   serde = { version = "1", features = ["derive"] }
//   thiserror = "2"
//   tokio = { version = "1", features = ["macros", "rt-multi-thread", "sync", "time"] }
//   tonic = "0.14"
//   tracing = "0.1"
//
//! JWT check for gRPC calls that come through Kong (Rust Standard, Section 5,
//! Edge Security). Lives in `infrastructure`; the tonic service reads the
//! `AuthenticatedCaller` from the request extensions and maps it to the
//! domain caller type it puts in the command.

use std::sync::{Arc, PoisonError, RwLock};
use std::time::Duration;

use jsonwebtoken::jwk::JwkSet;
use jsonwebtoken::{decode, decode_header, Algorithm, DecodingKey, Validation};
use serde::Deserialize;
use tokio::sync::Notify;
use tonic::{Request, Status};

const REFRESH_EVERY: Duration = Duration::from_secs(300);

pub struct OidcConfig {
    /// https://auth.example.com/realms/app (the `iss` Keycloak puts in tokens)
    pub issuer: String,
    /// grpc-api (added by the audience mapper)
    pub audience: String,
    /// http://keycloak:8080/realms/app/protocol/openid-connect/certs
    pub jwks_url: String,
}

#[derive(Debug, thiserror::Error)]
pub enum JwksError {
    #[error("could not fetch the JWKS")]
    Fetch(#[from] reqwest::Error),
}

/// Identity taken from a token this service validated itself.
#[derive(Clone, Debug, PartialEq)]
pub struct AuthenticatedCaller {
    pub subject: String,
    pub roles: Vec<String>,
}

#[derive(Deserialize)]
struct Claims {
    sub: String,
    #[serde(default)]
    roles: Vec<String>,
}

/// Cheap to clone: one per interceptor, one for the refresh task.
#[derive(Clone)]
pub struct JwtVerifier {
    keys: Arc<RwLock<JwkSet>>,
    validation: Arc<Validation>,
    refresh_now: Arc<Notify>,
}

impl JwtVerifier {
    pub fn new(config: &OidcConfig, keys: JwkSet) -> Self {
        let mut validation = Validation::new(Algorithm::RS256);
        validation.set_issuer(&[&config.issuer]);
        validation.set_audience(&[&config.audience]);
        validation.set_required_spec_claims(&["exp", "iss", "aud", "sub"]);
        validation.leeway = 30;
        Self {
            keys: Arc::new(RwLock::new(keys)),
            validation: Arc::new(validation),
            refresh_now: Arc::new(Notify::new()),
        }
    }

    /// Fetches the JWKS once, so the service fails at startup, not on the
    /// first call, when Keycloak is unreachable.
    pub async fn load(config: &OidcConfig, http: &reqwest::Client) -> Result<Self, JwksError> {
        let keys = fetch(http, &config.jwks_url).await?;
        Ok(Self::new(config, keys))
    }

    /// Background task: refreshes the keys every 5 minutes and when a token
    /// names an unknown `kid`. tonic interceptors are synchronous, so they
    /// never fetch the JWKS themselves.
    pub async fn keep_keys_fresh(self, http: reqwest::Client, jwks_url: String) {
        loop {
            tokio::select! {
                _ = tokio::time::sleep(REFRESH_EVERY) => {}
                _ = self.refresh_now.notified() => {}
            }
            match fetch(&http, &jwks_url).await {
                Ok(keys) => *self.keys.write().unwrap_or_else(PoisonError::into_inner) = keys,
                Err(error) => tracing::warn!(%error, "JWKS refresh failed; keeping current keys"),
            }
        }
    }

    /// tonic interceptor: `UserServiceServer::with_interceptor(svc, move |r| verifier.check(r))`.
    pub fn check(&self, mut request: Request<()>) -> Result<Request<()>, Status> {
        let token = request
            .metadata()
            .get("authorization")
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.strip_prefix("Bearer "))
            .ok_or_else(|| Status::unauthenticated("missing bearer token"))?;
        let caller = self.verify(token)?;
        request.extensions_mut().insert(caller);
        Ok(request)
    }

    pub fn verify(&self, token: &str) -> Result<AuthenticatedCaller, Status> {
        let invalid = || Status::unauthenticated("invalid token");
        let kid = decode_header(token).map_err(|_| invalid())?.kid.ok_or_else(invalid)?;
        let key = {
            let keys = self.keys.read().unwrap_or_else(PoisonError::into_inner);
            keys.find(&kid).map(DecodingKey::from_jwk)
        };
        let Some(key) = key else {
            self.refresh_now.notify_one();
            return Err(invalid());
        };
        let claims = decode::<Claims>(token, &key.map_err(|_| invalid())?, &self.validation)
            .map_err(|_| invalid())?
            .claims;
        Ok(AuthenticatedCaller { subject: claims.sub, roles: claims.roles })
    }
}

async fn fetch(http: &reqwest::Client, url: &str) -> Result<JwkSet, reqwest::Error> {
    http.get(url).send().await?.error_for_status()?.json().await
}

