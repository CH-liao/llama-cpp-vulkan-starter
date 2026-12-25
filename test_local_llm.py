"""透過 OpenAI 相容介面串流呼叫本機 llama-server 的範例程式。"""

import sys
from openai import APIConnectionError, OpenAI

# 預設連線設定（對應 start_server.ps1 的本機連接埠）
DEFAULT_BASE_URL = "http://127.0.0.1:8080/v1"
DEFAULT_MODEL = "Qwen2.5-7B-Instruct"
DEFAULT_PROMPT = "請用生活化的比喻解釋什麼是指標 (Pointer)，並給一個簡短的 C 語言範例。"


def ask_local_model(
    prompt: str,
    base_url: str = DEFAULT_BASE_URL,
    model: str = DEFAULT_MODEL,
    temperature: float = 0.7,
) -> None:
    """呼叫本機 llama-server 並以串流模式即時印出回覆。"""
    # 本機推論伺服器不驗證金鑰，api_key 填入任意非空字串即可
    client = OpenAI(
        base_url=base_url,
        api_key="local-no-key-needed",
    )

    try:
        # 啟用 stream=True，像打字機一樣即時逐字印出生成內容
        stream = client.chat.completions.create(
            model=model,
            messages=[
                {
                    "role": "system",
                    "content": "你是一位親切且專業的台灣資工系助教，請一律使用繁體中文回答。",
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
            f"[連線失敗] 無法連接到本機伺服器 ({base_url})。\n"
            "請確認你已先在另一個終端機執行 .\\start_server.ps1 並等待模型載入完成。",
            file=sys.stderr,
        )
        sys.exit(1)


if __name__ == "__main__":
    # 若命令列有傳入參數則作為提問內容，否則使用預設題目
    user_prompt = " ".join(sys.argv[1:]).strip() if len(sys.argv) > 1 else DEFAULT_PROMPT
    print(f"提問：{user_prompt}\n" + "-" * 50)
    ask_local_model(user_prompt)
