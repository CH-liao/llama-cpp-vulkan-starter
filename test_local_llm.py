"""Example client that streams responses from a local llama-server via the OpenAI-compatible API."""

import ipaddress
import os
import re
import sys
from urllib.parse import urlparse

import httpx
from openai import APIConnectionError, APIStatusError, APITimeoutError, OpenAI

# Ensure UTF-8 output on legacy Windows terminals (e.g., CP950/CP1252) to avoid UnicodeEncodeError
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
if hasattr(sys.stderr, "reconfigure"):
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")

# Configurable via environment variables; defaults match ai.cmd and start_server.ps1
DEFAULT_BASE_URL = os.environ.get("LOCAL_LLM_BASE_URL") or "http://127.0.0.1:8080/v1"
DEFAULT_MODEL = os.environ.get("LOCAL_LLM_MODEL") or "Qwen2.5-7B-Instruct"
DEFAULT_API_KEY = os.environ.get("LOCAL_LLM_API_KEY") or "local-no-key-needed"
DEFAULT_PROMPT = (
    "Explain what a pointer is in C using an everyday analogy, "
    "and include a short code example."
)

# Strip ANSI/VT100 escape sequences (CSI, OSC clipboard/title sequences, 2-byte ESC) and raw control bytes
# Prevents terminal escape sequence injection (CWE-150) from untrusted or prompt-injected model outputs
_ANSI_ESCAPE_RE = re.compile(
    r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)"  # OSC sequences (e.g., OSC 52 clipboard write)
    r"|\x1b\[[0-9;?]*[ -/]*[@-~]"         # CSI sequences (cursor/screen manipulation)
    r"|\x1b[@-Z\\-_]"                     # 2-byte ESC sequences
)
_CTRL_CHARS_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")


def sanitize_terminal_text(text: str) -> str:
    """Remove ANSI escape sequences and non-whitespace control characters before printing to terminal."""
    cleaned = _ANSI_ESCAPE_RE.sub("", text)
    return _CTRL_CHARS_RE.sub("", cleaned)


def is_loopback_url(url: str) -> bool:
    """Return True if the URL targets localhost or any IPv4/IPv6 loopback address."""
    host = (urlparse(url).hostname or "").lower()
    if host == "localhost":
        return True
    try:
        return ipaddress.ip_address(host).is_loopback
    except ValueError:
        return False


def validate_base_url(url: str, api_key: str) -> None:
    """Validate URL scheme/host, reject embedded credentials, and enforce fail-closed HTTP key protection."""
    parsed = urlparse(url)
    if parsed.scheme not in {"http", "https"} or not parsed.netloc or not parsed.hostname:
        print(
            "[Config Error] Invalid LOCAL_LLM_BASE_URL. Expected an http:// or https:// URL.",
            file=sys.stderr,
        )
        sys.exit(1)

    if parsed.username is not None or parsed.password is not None:
        print(
            "[Security Error] Embedded credentials in LOCAL_LLM_BASE_URL are not allowed.\n"
            "Pass authentication via LOCAL_LLM_API_KEY instead.",
            file=sys.stderr,
        )
        sys.exit(1)

    if parsed.scheme == "http" and not is_loopback_url(url) and api_key != "local-no-key-needed":
        if os.environ.get("LOCAL_LLM_ALLOW_INSECURE_HTTP") != "1":
            print(
                "[Security Error] Refusing to send an API key over unencrypted HTTP to a non-loopback host.\n"
                "Use https:// instead, or explicitly set LOCAL_LLM_ALLOW_INSECURE_HTTP=1 to override.",
                file=sys.stderr,
            )
            sys.exit(1)
        print(
            "[Security Warning] Sending an API key over unencrypted HTTP (override enabled).",
            file=sys.stderr,
        )


def ask_local_model(
    prompt: str,
    base_url: str = DEFAULT_BASE_URL,
    model: str = DEFAULT_MODEL,
    api_key: str = DEFAULT_API_KEY,
    temperature: float = 0.7,
    timeout_sec: float = 120.0,
) -> None:
    """Send a prompt to the local llama-server and stream sanitized tokens to stdout."""
    validate_base_url(base_url, api_key)

    # Bypass system HTTP_PROXY/HTTPS_PROXY for loopback connections so campus/corporate proxies do not break localhost
    trust_env = not is_loopback_url(base_url)

    # Explicitly disable HTTP redirects so Authorization headers cannot be leaked to third-party hosts
    with httpx.Client(trust_env=trust_env, follow_redirects=False, timeout=timeout_sec) as http_client:
        client = OpenAI(
            base_url=base_url,
            api_key=api_key,
            http_client=http_client,
        )

        try:
            stream = client.chat.completions.create(
                model=model,
                messages=[
                    {
                        "role": "system",
                        "content": "You are a helpful and concise computer science teaching assistant.",
                    },
                    {"role": "user", "content": prompt},
                ],
                temperature=temperature,
                stream=True,
            )

            for chunk in stream:
                if not chunk.choices:
                    continue
                delta = chunk.choices[0].delta.content
                if delta:
                    print(sanitize_terminal_text(delta), end="", flush=True)
            print()
        except KeyboardInterrupt:
            print("\n[Interrupted] Generation cancelled by user.", file=sys.stderr)
            sys.exit(130)
        except APIConnectionError:
            print(
                f"[Connection Error] Could not reach the local server at {sanitize_terminal_text(base_url)}.\n"
                "Make sure you have started .\\ai (or start_server.ps1) in another terminal "
                "and waited for the model to finish loading.",
                file=sys.stderr,
            )
            sys.exit(1)
        except APITimeoutError:
            print(
                f"[Timeout] The server at {sanitize_terminal_text(base_url)} did not respond within {timeout_sec:.0f}s.\n"
                "The model may still be loading or processing a very long prompt.",
                file=sys.stderr,
            )
            sys.exit(1)
        except APIStatusError as exc:
            safe_msg = sanitize_terminal_text(str(exc.message))
            print(
                f"[Server Error] HTTP {exc.status_code}: {safe_msg}\n"
                "If status is 503, the model is still loading; if 401, set LOCAL_LLM_API_KEY.",
                file=sys.stderr,
            )
            sys.exit(1)


if __name__ == "__main__":
    user_prompt = " ".join(sys.argv[1:]).strip() if len(sys.argv) > 1 else DEFAULT_PROMPT
    print(f"Prompt: {sanitize_terminal_text(user_prompt)}\n" + "-" * 50)
    ask_local_model(user_prompt)
