#!/usr/bin/env python3
import argparse
import asyncio
import hmac
import json
import os
import re
import sys
from datetime import datetime, timezone

import aiohttp
from aiohttp import web

EXIT_CONFIG = 78
CHUNK_SIZE = 64 * 1024
LOOPBACK_PEERS = {"127.0.0.1", "::1", "::ffff:127.0.0.1"}
LABEL_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]*$")
HOP_BY_HOP = frozenset(
    {
        "connection",
        "keep-alive",
        "proxy-authenticate",
        "proxy-authorization",
        "te",
        "trailer",
        "transfer-encoding",
        "upgrade",
    }
)
SKIP_AUTO_HEADERS = frozenset({"Accept", "Accept-Encoding", "Content-Type", "User-Agent"})
INVALID_KEY_BODY = b'{"error":{"message":"Invalid API key","type":"authorization"}}'
NO_ENGINE_BODY = b'{"error":{"message":"No LLM engine is running","type":"unavailable"}}'


class ConfigError(Exception):
    pass


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--listen-host", required=True)
    parser.add_argument("--listen-port", type=int, required=True)
    parser.add_argument("--upstream-host", required=True)
    parser.add_argument("--upstream-port", type=int, required=True)
    return parser.parse_args()


def read_secret(path):
    try:
        with open(path, encoding="utf-8") as handle:
            value = handle.read().strip()
    except OSError as exc:
        raise ConfigError(f"cannot read credential {path}: {exc.strerror or exc}") from None
    except UnicodeDecodeError:
        raise ConfigError(f"credential {path} is not valid UTF-8") from None
    if not value:
        raise ConfigError(f"credential {path} is empty")
    if any(character.isspace() for character in value):
        raise ConfigError(f"credential {path} contains whitespace")
    return value


def load_credentials(directory):
    if not directory:
        raise ConfigError("CREDENTIALS_DIRECTORY is not set")
    engine_key = read_secret(os.path.join(directory, "engine-key"))
    try:
        names = sorted(os.listdir(directory))
    except OSError as exc:
        raise ConfigError(f"cannot list credentials directory: {exc.strerror or exc}") from None
    keys = []
    secrets = {engine_key}
    for name in names:
        if not name.startswith("keys_"):
            continue
        label = name[len("keys_") :]
        if label.startswith("."):
            continue
        if not LABEL_RE.fullmatch(label):
            raise ConfigError(f"invalid key label: {label!r}")
        secret = read_secret(os.path.join(directory, name))
        if secret in secrets:
            raise ConfigError(f"duplicate secret for key {label}")
        secrets.add(secret)
        keys.append((label, secret))
    if not keys:
        raise ConfigError("no user API keys found")
    return engine_key, keys


def utc_timestamp():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def emit(record):
    print(json.dumps(record, separators=(",", ":")), flush=True)


def resolve_client_ip(request, peer):
    if peer in LOOPBACK_PEERS:
        forwarded = request.headers.get("CF-Connecting-IP", "").strip()
        if forwarded:
            return forwarded
    return peer


def log_unauthenticated(request, status):
    peer = request.remote or "-"
    path, _, query = request.raw_path.partition("?")
    version = request.version
    record = {
        "ts": utc_timestamp(),
        "key": None,
        "ip": resolve_client_ip(request, peer),
        "peer": peer,
        "method": request.method,
        "path": path,
        "query": query,
        "http_version": f"{version.major}.{version.minor}" if version else "",
        "headers": [
            [name.decode("latin-1"), value.decode("latin-1")]
            for name, value in request.raw_headers
        ],
        "status": status,
    }
    emit(record)


def log_authenticated(label):
    emit({"ts": utc_timestamp(), "key": label})


def bearer_token(request):
    header = request.headers.get("Authorization")
    if not header:
        return None
    scheme, separator, token = header.partition(" ")
    if not separator or scheme.lower() != "bearer" or not token:
        return None
    return token


def match_key(token, keys):
    if token is None:
        return None
    token_bytes = token.encode("utf-8", "surrogateescape")
    matched = None
    for label, secret in keys:
        if hmac.compare_digest(token_bytes, secret):
            matched = label
    return matched


def json_error(status, body):
    return web.Response(status=status, body=body, headers={"Content-Type": "application/json"})


async def stream_request_body(request):
    while True:
        chunk = await request.content.read(CHUNK_SIZE)
        if not chunk:
            return
        yield chunk


async def proxy_request(request, session, engine_key, upstream_base, on_status):
    upstream_headers = []
    for raw_name, raw_value in request.raw_headers:
        name = raw_name.decode("latin-1")
        lower_name = name.lower()
        if lower_name in HOP_BY_HOP or lower_name in {"host", "authorization"}:
            continue
        upstream_headers.append((name, raw_value.decode("latin-1")))
    upstream_headers.append(("Authorization", f"Bearer {engine_key}"))

    has_body = "Content-Length" in request.headers or "Transfer-Encoding" in request.headers
    data = stream_request_body(request) if has_body else None
    try:
        upstream = await session.request(
            request.method,
            f"{upstream_base}{request.raw_path}",
            data=data,
            headers=upstream_headers,
            allow_redirects=False,
            skip_auto_headers=SKIP_AUTO_HEADERS,
        )
    except (aiohttp.ClientError, asyncio.TimeoutError, OSError):
        if on_status is not None:
            on_status(502)
        return json_error(502, NO_ENGINE_BODY)

    completed = False
    try:
        if on_status is not None:
            on_status(upstream.status)
        response = web.StreamResponse(status=upstream.status, reason=upstream.reason)
        for name, value in upstream.headers.items():
            if name.lower() not in HOP_BY_HOP:
                response.headers.add(name, value)
        await response.prepare(request)
        async for chunk in upstream.content.iter_chunked(CHUNK_SIZE):
            await response.write(chunk)
        await response.write_eof()
        completed = True
        return response
    finally:
        if completed:
            upstream.release()
        else:
            upstream.close()


def make_handler(session, engine_key, keys, upstream_base):
    key_pairs = [(label, secret.encode("utf-8")) for label, secret in keys]

    async def handle_request(request):
        if request.method == "OPTIONS":
            def log_option_status(status):
                log_unauthenticated(request, status)

            return await proxy_request(
                request, session, engine_key, upstream_base, log_option_status
            )

        token = bearer_token(request)
        label = match_key(token, key_pairs)
        if label is None:
            log_unauthenticated(request, 401)
            return json_error(401, INVALID_KEY_BODY)
        log_authenticated(label)
        return await proxy_request(request, session, engine_key, upstream_base, None)

    return handle_request


async def serve(args, engine_key, keys):
    upstream_base = f"http://{args.upstream_host}:{args.upstream_port}"
    timeout = aiohttp.ClientTimeout(total=None, sock_connect=10)
    async with aiohttp.ClientSession(timeout=timeout, auto_decompress=False) as session:
        app = web.Application()
        app.router.add_route(
            "*", "/{tail:.*}", make_handler(session, engine_key, keys, upstream_base)
        )
        runner = web.AppRunner(app, access_log=None)
        await runner.setup()
        try:
            site = web.TCPSite(runner, args.listen_host, args.listen_port)
            await site.start()
            await asyncio.Event().wait()
        finally:
            await runner.cleanup()


def main():
    args = parse_args()
    try:
        engine_key, keys = load_credentials(os.environ.get("CREDENTIALS_DIRECTORY"))
    except ConfigError as exc:
        print(f"llm-gateway: {exc}", file=sys.stderr, flush=True)
        return EXIT_CONFIG
    print(f"loaded {len(keys)} API keys", flush=True)
    try:
        asyncio.run(serve(args, engine_key, keys))
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
