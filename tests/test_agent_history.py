import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/agent-history.py"


class AgentHistoryTest(unittest.TestCase):
    def setUp(self):
        self.space = tempfile.TemporaryDirectory(dir=None if os.name == "nt" else "/tmp")
        self.addCleanup(self.space.cleanup)
        self.home = Path(self.space.name)
        self.env = {
            k: v for k, v in os.environ.items()
            if k not in ("CLAUDE_CONFIG_DIR", "CODEX_HOME", "CLAUDE_CODE_SKIP_PROMPT_HISTORY")
        }
        self.env.update(HOME=str(self.home), USERPROFILE=str(self.home), PATH="")

    def run_cli(self, flag):
        return subprocess.run([sys.executable, str(SCRIPT), flag], env=self.env, text=True, capture_output=True)

    def write(self, relative, text):
        p = self.home / relative
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
        return p

    def test_apply_preserves_other_settings_and_session_files(self):
        self.env["CLAUDE_CONFIG_DIR"] = str(self.home / "custom-claude")
        self.env["CODEX_HOME"] = str(self.home / "custom-codex")
        claude = self.write("custom-claude/settings.json", '{"cleanupPeriodDays": 7, "hooks": {"Stop": []}}\n')
        codex = self.write("custom-codex/config.toml", '# 端末固有\nmodel = "test"\n\n[history] # 保持\npersistence = "none" # コメント\nmax_bytes = 100\n\n[features]\na = true\n')
        gemini = self.write(".gemini/settings.json", '{"general": {"sessionRetention": {"enabled": true, "maxAge": "7d"}, "quiet": true}}')
        session = self.write("custom-codex/sessions/fake.jsonl", '{"synthetic": true}\n')
        before = {p: p.read_bytes() for p in (claude, codex, gemini)}
        self.assertEqual(self.run_cli("--check").returncode, 1)
        self.assertEqual({p: p.read_bytes() for p in before}, before)
        apply = self.run_cli("--apply")
        self.assertEqual(apply.returncode, 0, apply.stdout + apply.stderr)
        self.assertEqual(json.loads(claude.read_text(encoding="utf-8")), {"cleanupPeriodDays": 36500, "hooks": {"Stop": []}})
        self.assertEqual(tomllib.loads(codex.read_text(encoding="utf-8")), {"model": "test", "history": {"persistence": "save-all"}, "features": {"a": True}})
        self.assertIn("# コメント", codex.read_text(encoding="utf-8"))
        self.assertEqual(json.loads(gemini.read_text(encoding="utf-8"))["general"], {"sessionRetention": {"enabled": False, "maxAge": "7d"}, "quiet": True})
        self.assertEqual(session.read_text(encoding="utf-8"), '{"synthetic": true}\n')
        backup = self.home / ".local/state/dotfiles/agent-history-backups"
        self.assertCountEqual([f.read_bytes() for f in backup.iterdir()], list(before.values()))
        if os.name != "nt":
            self.assertTrue(all(f.stat().st_mode & 0o077 == 0 for f in backup.iterdir()))
        self.assertEqual(self.run_cli("--apply").returncode, 0)
        self.assertEqual(len(list(backup.iterdir())), 3)
        self.assertEqual(self.run_cli("--check").returncode, 0)

    def test_adds_history_without_rewriting_another_table(self):
        codex = self.write(".codex/config.toml", '[features]\nfoo = false\n')
        self.assertEqual(self.run_cli("--apply").returncode, 0)
        self.assertEqual(codex.read_text(encoding="utf-8"), '[features]\nfoo = false\n\n[history]\npersistence = "save-all"\n')

    def test_does_not_overwrite_unfamiliar_toml_or_duplicate_json_keys(self):
        codex = self.write(".codex/config.toml", 'history.persistence = "none"\n')
        claude = self.write(".claude/settings.json", '{"cleanupPeriodDays": 2, "cleanupPeriodDays": 3}')
        old = codex.read_bytes(), claude.read_bytes()
        self.assertEqual(self.run_cli("--apply").returncode, 1)
        self.assertEqual((codex.read_bytes(), claude.read_bytes()), old)

    @unittest.skipIf(os.name == "nt", "Windows ではリンクの作成権限が必要")
    def test_linked_configuration_is_not_replaced(self):
        repo = self.home / "checkout"
        repo.mkdir()
        (repo / ".git").mkdir()
        (repo / ".git/HEAD").write_text("ref: refs/heads/main\n", encoding="utf-8")
        (repo / "config.toml").write_text("[history]\npersistence = 'none'\n", encoding="utf-8")
        link = self.home / ".codex/config.toml"
        link.parent.mkdir()
        link.symlink_to(repo / "config.toml")
        self.assertEqual(self.run_cli("--apply").returncode, 1)
        self.assertTrue(link.is_symlink())
        self.assertIn("'none'", link.read_text(encoding="utf-8"))

    def test_ignores_uninstalled_agents(self):
        result = self.run_cli("--apply")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse((self.home / ".claude").exists())
        self.assertFalse((self.home / ".codex").exists())
        self.assertFalse((self.home / ".gemini").exists())


if __name__ == "__main__":
    unittest.main()
