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

    def test_full_unicode_message_is_kept(self):
        message = "Иконки монстров\n\nИзменения (diff):\n+ Больше 😈\nПроверка: успешно\n" * 200
        event = {"commits": [{"id": "a" * 40, "message": message}]}
        result = list(notify.payloads(event, self.environment))
        parts = [p["embeds"][0]["description"][8:-4] for p in result]
        self.assertEqual("".join(parts), message)
        for payload in result:
            self.assertEqual(payload["allowed_mentions"], {"parse": []})
            self.assertLessEqual(len(payload["embeds"][0]["description"].encode("utf-16-le")) // 2, 4096)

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
