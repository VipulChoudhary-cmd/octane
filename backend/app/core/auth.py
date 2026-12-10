"""Validate Supabase user access tokens; no development authentication bypass."""

import asyncio
import time
import uuid
from urllib.parse import urlparse

import httpx
from fastapi import HTTPException
from jose import JWTError, jwt

from app.core.config import settings


def invalid_credentials() -> HTTPException:
    return HTTPException(
        status_code=401, detail="Invalid or expired access token",
        headers={"WWW-Authenticate": "Bearer"},
    )


class SigningKeys:
    """Small bounded JWKS cache; only the configured project URL is contacted."""

    def __init__(self):
        self.keys: list[dict] = []
        self.fetched_at = 0.0
        self.url = ""
        self.lock = asyncio.Lock()

    async def get(self, issuer: str, kid: str, algorithm: str) -> dict:
        async with self.lock:
            now = time.monotonic()
            match = self._match(kid, algorithm)
            # Unknown key IDs can trigger a refresh for rotations, at most once
            # per 30 seconds. Normal cache lifetime is 10 minutes.
            if (self.url != issuer or now - self.fetched_at >= 600
                    or (match is None and now - self.fetched_at >= 30)):
                try:
                    async with httpx.AsyncClient(timeout=10) as client:
                        response = await client.get(f"{issuer}/.well-known/jwks.json")
                        response.raise_for_status()
                        keys = response.json()["keys"]
                        if not isinstance(keys, list) or not all(isinstance(k, dict) for k in keys):
                            raise ValueError("Invalid signing keys")
                except (httpx.HTTPError, ValueError, KeyError) as error:
                    raise HTTPException(status_code=503, detail="Authentication service unavailable") from error
                self.keys, self.fetched_at, self.url = keys, now, issuer
                match = self._match(kid, algorithm)
            if match is None:
                raise invalid_credentials()
            return match

    def _match(self, kid: str, algorithm: str) -> dict | None:
        key_type = "EC" if algorithm == "ES256" else "RSA"
        return next((key for key in self.keys if key.get("kid") == kid
                     and key.get("alg") == algorithm and key.get("kty") == key_type
                     and key.get("use", "sig") == "sig"), None)


signing_keys = SigningKeys()


async def validate_access_token(token: str) -> dict:
    project_url = settings.SUPABASE_URL.rstrip("/")
    parsed = urlparse(project_url)
    if parsed.scheme != "https" or not parsed.hostname or "your-project" in project_url:
        raise HTTPException(status_code=503, detail="Supabase Auth is not configured")
    issuer = f"{project_url}/auth/v1"
    algorithm = settings.SUPABASE_JWT_ALGORITHM
    try:
        header = jwt.get_unverified_header(token)
        # The server selects the algorithm. Never accept an algorithm from the
        # token or use an asymmetric public key as an HMAC secret.
        if header.get("alg") != algorithm:
            raise invalid_credentials()
        if algorithm == "HS256":
            key = settings.SUPABASE_JWT_SECRET
            if len(key) < 32 or key.startswith("your-"):
                raise HTTPException(status_code=503, detail="Legacy JWT secret is not configured")
        else:
            kid = header.get("kid")
            if not isinstance(kid, str) or not kid or len(kid) > 256:
                raise invalid_credentials()
            key = await signing_keys.get(issuer, kid, algorithm)
        claims = jwt.decode(
            token, key, algorithms=[algorithm], audience=settings.SUPABASE_JWT_AUDIENCE,
            issuer=issuer,
            options={"require_exp": True, "require_sub": True,
                     "require_aud": True, "require_iss": True},
        )
        uuid.UUID(claims["sub"])
        if claims.get("role") != "authenticated" or claims.get("is_anonymous") is True:
            raise invalid_credentials()
        email = claims.get("email")
        if not isinstance(email, str) or not email.strip() or len(email) > 255:
            raise invalid_credentials()
        return claims
    except (JWTError, ValueError, TypeError, KeyError, AttributeError) as error:
        raise invalid_credentials() from error
