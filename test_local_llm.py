"""Example client that streams responses from a local llama-server via the OpenAI-compatible API."""

import sys
from openai import APIConnectionError, OpenAI

# Default connection settings matching start_server.ps1
DEFAULT_BASE_URL = "http://127.0.0.1:8080/v1"
DEFAULT_MODEL = "Qwen2.5-7B-Instruct"
DEFAULT_PROMPT = (
    "Explain what a pointer is in C using an everyday analogy, "
    "and include a short code example."
)


def ask_local_model(
    prompt: str,
    base_url: str = DEFAULT_BASE_URL,
    model: str = DEFAULT_MODEL,
    temperature: float = 0.7,
) -> None:
    """Send a prompt to the local llama-server and stream tokens to stdout."""
    # Local llama-server does not require a real API key; any non-empty string works
    client = OpenAI(
        base_url=base_url,
        api_key="local-no-key-needed",
    )

    try:
        # Enable stream=True to print generated tokens in real time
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
            delta = chunk.choices[0].delta.content
            if delta:
                print(delta, end="", flush=True)
        print()
    except APIConnectionError:
        print(
            f"[Connection Error] Could not reach the local server at {base_url}.\n"
            "Make sure you have started .\\start_server.ps1 in another terminal "
            "and waited for the model to finish loading.",
            file=sys.stderr,
        )
        sys.exit(1)


if __name__ == "__main__":
    # Use CLI arguments as the prompt if provided; otherwise fall back to DEFAULT_PROMPT
    user_prompt = " ".join(sys.argv[1:]).strip() if len(sys.argv) > 1 else DEFAULT_PROMPT
    print(f"Prompt: {user_prompt}\n" + "-" * 50)
    ask_local_model(user_prompt)
