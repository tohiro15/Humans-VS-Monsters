"""Send readable change summaries to Discord; standard library only."""
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlencode, urlsplit, urlunsplit
from urllib.request import Request, urlopen


def webhook_url(value):
    """Accept a copied Discord URL, including an old /github integration URL."""
    url = urlsplit(value.strip())
    path = url.path.rstrip("/").removesuffix("/github")
    if (url.scheme != "https" or url.netloc not in {"discord.com", "discordapp.com"}
            or not re.fullmatch(r"/api(?:/v\d+)?/webhooks/\d+/[A-Za-z0-9_-]+", path)):
        raise ValueError("Укажите обычный Discord Webhook URL в секрете DISCORD_WEBHOOK_URL.")
    query = {"wait": "true"}
    thread = parse_qs(url.query).get("thread_id", [None])[0]
    if thread and thread.isdigit():
        query["thread_id"] = thread
    return urlunsplit(("https", "discord.com", path, urlencode(query), ""))


def chunks(text, limit=3800):
    """Keep every character, counting supplementary Unicode as two UTF-16 units."""
    result, current, units = [], [], 0
    for character in text:
        size = 2 if ord(character) > 0xFFFF else 1
        if units + size > limit:
            result.append("".join(current))
            current, units = [], 0
        current.append(character)
        units += size
    if current:
        result.append("".join(current))
    return result or [""]


def commits_from_event(event, environment):
    if event.get("deleted"):
        return []
    commits = event.get("commits") or []
    if not commits and event.get("head_commit"):
        commits = [event["head_commit"]]
    if not commits:  # Manual "Run workflow": send the current checked-out commit.
        sha = environment.get("GITHUB_SHA", "")
        if not re.fullmatch(r"[0-9a-fA-F]{40,64}", sha):
            raise ValueError("Не найден SHA коммита для тестового уведомления.")
        message = subprocess.check_output(
            ["git", "show", "--no-patch", "--format=%B", sha], text=True, encoding="utf-8"
        ).rstrip("\n")
        commits = [{"id": sha, "message": message}]
    return commits


def commit_summary(message):
    """Keep the title and human changes, omitting legacy verification sections."""
    lines = message.strip().splitlines()
    title = lines[0].strip() if lines else "Без описания"
    entries, plain = [], []
    for raw in lines[1:]:
        line = raw.strip()
        if re.match(r"(?i)^(проверка|проверки|тесты|tests?|testing|validation)\s*:", line):
            break
        if not line or re.fullmatch(r"(?i)(изменения(?:\s*\(diff\))?|changes|diff)\s*:", line):
            continue
        match = re.match(r"^([+~-])\s+(.+)$", line)
        if match:
            entries.append((match[1], match[2]))
        else:
            plain.append(("~", line))
    return title, entries or plain


def display_parts(entries, limit=3800):
    """Unmarked diff lines stay neutral; preserve colors when splitting a line."""
    parts, current, units = [], [], 0
    for kind, text in entries:
        prefix = "+ " if kind == "+" else "- " if kind == "-" else "  "
        # A commit can contain Markdown. Keep it inside this single diff fence.
        text = text.replace("```", "'''")
        for segment in chunks(text, limit - 2):
            line = prefix + segment
            size = len(line.encode("utf-16-le")) // 2
            if current and units + 1 + size > limit:
                parts.append("\n".join(current))
                current, units = [], 0
            units += size + (1 if current else 0)
            current.append(line)
    if current:
        parts.append("\n".join(current))
    return parts or [""]


def payloads(event, environment):
    repository = environment["GITHUB_REPOSITORY"]
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository):
        raise ValueError("Некорректное имя репозитория.")
    branch = environment.get("GITHUB_REF_NAME", "main")
    for commit in commits_from_event(event, environment):
        sha = commit["id"]
        if not re.fullmatch(r"[0-9a-fA-F]{40,64}", sha):
            raise ValueError("Некорректный SHA в событии GitHub.")
        title, entries = commit_summary(commit.get("message", "") or "Без описания")
        parts = display_parts(entries)
        for index, part in enumerate(parts, 1):
            embed = {
                "title": chunks(title, 220)[0] + (f" · {index}/{len(parts)}" if len(parts) > 1 else ""),
                "url": f"https://github.com/{repository}/commit/{sha}",
                "color": 0x4691EB,
                "footer": {"text": chunks(f"{sha[:7]} · {repository} · {branch}", 1500)[0]},
            }
            if part:
                embed["description"] = "```diff\n" + part + "\n```"
            yield {
                "allowed_mentions": {"parse": []},
                "embeds": [embed],
            }


def send(url, payload):
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    for attempt in range(4):
        request = Request(url, data=body, headers={
            "Content-Type": "application/json", "User-Agent": "HumanVsMonsters-Commit-Notifier"
        }, method="POST")
        try:
            with urlopen(request, timeout=30) as response:
                result = json.loads(response.read())
                if not result.get("id"):
                    raise ValueError("Discord не подтвердил создание сообщения.")
                return
        except HTTPError as error:
            if error.code == 429 and attempt < 3:
                data = json.loads(error.read())
                delay = float(data.get("retry_after", 1))
                if not 0 <= delay <= 30:
                    raise ValueError("Discord просит повторить отправку позже.") from None
                time.sleep(delay + 0.1)
                continue
            # Never include the request URL, token or raw response in CI logs.
            raise ValueError(f"Discord отклонил отправку: HTTP {error.code}.") from None
        except URLError:
            raise ValueError("Не удалось подключиться к Discord.") from None


def main():
    secret = os.environ.get("DISCORD_WEBHOOK_URL", "")
    if not secret:
        print("::error::Добавьте секрет DISCORD_WEBHOOK_URL в Settings → Secrets and variables → Actions.")
        return 1
    try:
        url = webhook_url(secret)
        event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
        count = 0
        for payload in payloads(event, os.environ):
            send(url, payload)
            count += 1
        print(f"Discord подтвердил отправку сообщений: {count}.")
        return 0
    except (ValueError, KeyError, OSError, subprocess.SubprocessError):
        print("::error::Уведомление не отправлено. Проверьте секрет DISCORD_WEBHOOK_URL и доступность Discord.")
        return 1


if __name__ == "__main__":
    sys.exit(main())
