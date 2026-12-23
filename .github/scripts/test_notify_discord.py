import importlib.util
import io
import json
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError

spec = importlib.util.spec_from_file_location("notify", Path(__file__).with_name("notify_discord.py"))
notify = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notify)


class Notifications(unittest.TestCase):
    environment = {"GITHUB_REPOSITORY": "tohiro15/Humans-VS-Monsters", "GITHUB_REF_NAME": "main"}

    def test_readable_summary_and_colors(self):
        message = ("Обновлены классы\n\nИзменения (diff):\n+ Добавлен монстр\n"
                   "~ Обновлены описания\n- Убрана надпись\nВсего три изменения.\n\n"
                   "Проверка:\nLua 5.1: успешно\n")
        event = {"commits": [{"id": "a" * 40, "message": message}]}
        result = list(notify.payloads(event, self.environment))
        self.assertEqual(len(result), 1)
        embed = result[0]["embeds"][0]
        self.assertEqual(embed["title"], "Обновлены классы")
        self.assertEqual(embed["description"], "```diff\n+ Добавлен монстр\n  Обновлены описания\n- Убрана надпись\n```")
        self.assertEqual(embed["url"], "https://github.com/tohiro15/Humans-VS-Monsters/commit/" + "a" * 40)

    def test_long_unicode_lines_keep_color_and_limits(self):
        text = "Больше 😈 " * 2000
        event = {"commits": [{"id": "a" * 40, "message": "😈" * 400 + "\n\n+ " + text}]}
        result = list(notify.payloads(event, self.environment))
        lines = [line for p in result for line in p["embeds"][0]["description"][8:-4].splitlines()]
        self.assertTrue(all(line.startswith("+ ") for line in lines))
        self.assertEqual("".join(line[2:] for line in lines), text.rstrip())
        for payload in result:
            self.assertEqual(payload["allowed_mentions"], {"parse": []})
            self.assertLessEqual(len(payload["embeds"][0]["description"].encode("utf-16-le")) // 2, 4096)
            self.assertLessEqual(len(payload["embeds"][0]["title"].encode("utf-16-le")) // 2, 256)

    def test_plain_body_and_legacy_checks(self):
        title, entries = notify.commit_summary("Простой заголовок\n\nОбновлены описания.\nПроверка: успешно\nСкрытая техническая строка")
        self.assertEqual(title, "Простой заголовок")
        self.assertEqual(entries, [("~", "Обновлены описания.")])

    def test_title_only_and_empty_message(self):
        for message, title in [("Только заголовок", "Только заголовок"), ("", "Без описания")]:
            result = list(notify.payloads({"commits": [{"id": "a" * 40, "message": message}]}, self.environment))
            self.assertEqual(result[0]["embeds"][0]["title"], title)
            self.assertNotIn("description", result[0]["embeds"][0])

    def test_embedded_markdown_cannot_close_the_diff_block(self):
        result = list(notify.payloads({"commits": [{"id": "a" * 40, "message": "Заголовок\n\n~ Текст ``` @everyone"}]}, self.environment))
        self.assertEqual(result[0]["embeds"][0]["description"].count("```"), 2)
        self.assertEqual(result[0]["allowed_mentions"], {"parse": []})

    def test_plain_webhook_and_old_github_endpoint(self):
        self.assertEqual(notify.webhook_url("https://discord.com/api/webhooks/123/fake_token/github"),
                         "https://discord.com/api/webhooks/123/fake_token?wait=true")
        with self.assertRaises(ValueError):
            notify.webhook_url("https://example.com/api/webhooks/123/fake_token")

    def test_manual_run_uses_full_message_without_a_shell(self):
        env = dict(self.environment, GITHUB_SHA="b" * 40)
        with patch.object(notify.subprocess, "check_output", return_value="Заголовок\n\n+ Подробности\n") as git:
            result = list(notify.payloads({}, env))
        self.assertIn("+ Подробности", result[0]["embeds"][0]["description"])
        self.assertIsInstance(git.call_args.args[0], list)

    def test_rate_limit_retry_and_confirmation(self):
        class Response:
            def __enter__(self): return self
            def __exit__(self, *args): pass
            def read(self): return b'{"id":"456"}'
        limited = HTTPError("https://discord.com/redacted", 429, "rate limit", {},
                            io.BytesIO(json.dumps({"retry_after": 0.1}).encode()))
        with patch.object(notify, "urlopen", side_effect=[limited, Response()]) as post, \
                patch.object(notify.time, "sleep"):
            notify.send("https://discord.com/api/webhooks/123/fake_token?wait=true", {"content": "test"})
        self.assertEqual(post.call_count, 2)


if __name__ == "__main__":
    unittest.main()
