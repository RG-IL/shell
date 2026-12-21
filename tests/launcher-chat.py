"""Exercise the launcher bridge without contacting a provider or touching real sessions."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

BRIDGE = Path(__file__).resolve().parents[1] / "assets/menu/bin/launcher-chat"


class QuickChatTest(unittest.TestCase):
    def test_chat_lifecycle(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            env = dict(HOME=tmp, PATH=f"{tmp}:{os.environ['PATH']}")
            config = home / ".config/caelestia/menu"
            config.mkdir(parents=True)
            (config / "launcher-chat.txt").write_text("Test prompt\n")
            cli = home / "opencode"
            cli.write_text('''#!/usr/bin/env python3
import json, sys
from pathlib import Path
args = sys.argv[1:]
if args == ["models"]:
    print("opencode/example-free\\nopencode/paid")
elif args[0] == "run":
    assert sys.stdin.read() == ("  שלום  " if "--session" in args else "Question")
    for kind, part in [("tool_use", {"tool": "example"}), ("text", {"text": "Answer"}),
                       ("step_finish", {"reason": "stop"})]:
        print(json.dumps(dict(sessionID="ses_example", type=kind, part=part)))
elif args == ["session", "export", "ses_example"]:
    print(json.dumps(dict(messages=[dict(type="user", text="You are my quick desktop assistant. Do not use sudo.\\n\\nQuestion"),
        dict(type="assistant", finish="stop", content=[dict(type="text", text="Answer")]),
        dict(type="idle", outcome="succeeded")])))
elif args == ["session", "delete", "ses_example"]:
    Path("deleted").touch()
else:
    sys.exit(1)
''')
            cli.chmod(0o755)

            def request(action, **fields):
                output = subprocess.check_output([BRIDGE], text=True, env=env,
                                                 input=json.dumps(dict(action=action, **fields)))
                return [json.loads(line) for line in output.splitlines()]

            self.assertEqual(request("models")[0]["models"], ["opencode/example-free"])
            events = request("ask", query="Question", model="opencode/example-free")
            self.assertEqual([e["label"] for e in events[1:]], ["Tool", "Final answer"])
            (config / "launcher-chat.txt").unlink()
            self.assertEqual(request("ask", query="Question", model="opencode/example-free")[-1]["label"], "Final answer")
            events = request("ask", query="  שלום  ", model="opencode/example-free", session="ses_example")
            self.assertEqual(events[-1]["label"], "Final answer")
            self.assertEqual(request("list")[0]["sessions"][0]["messages"], ["Question", "Answer"])
            self.assertEqual(request("load", session="ses_example")[0]["rows"][0]["body"], "Question")
            self.assertIn("error", request("delete", session="ses_other")[0])
            self.assertFalse((home / "deleted").exists())
            self.assertEqual(request("delete", session="ses_example"), [{"deleted": "ses_example"}])
            self.assertTrue((home / "deleted").exists())
            self.assertEqual(request("list")[0]["sessions"], [])


if __name__ == "__main__":
    unittest.main()
