#!/usr/bin/env python3
"""dotfiles の履歴ポリシーを、端末の既存設定を保ったまま確認・適用する。"""

import argparse
import copy
import json
import os
from pathlib import Path
import re
import shutil
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]
HISTORY_HEADER = re.compile(r"^\s*\[history\]\s*(?:#.*)?$")
KEY_LINE = re.compile(r"^(\s*)(persistence|max_bytes)\s*=.*$")
HEADER = re.compile(r"^\s*\[\[?.*\]\]?\s*(?:#.*)?$")


def json_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("JSON に重複するキーがあります")
        result[key] = value
    return result


def invalid_constant(_):
    raise ValueError("非標準の JSON 値があります")


def json_settings(raw):
    data = json.loads(raw or "{}", object_pairs_hook=json_object, parse_constant=invalid_constant)
    if not isinstance(data, dict):
        raise ValueError("JSON のルートがオブジェクトではありません")
    return data


def claude_text(raw):
    data = json_settings(raw)
    days = json_settings((ROOT / ".claude/settings.json").read_text(encoding="utf-8"))["cleanupPeriodDays"]
    if type(days) is not int or days < 1:
        raise ValueError("dotfiles の保持日数が無効です")
    if type(data.get("cleanupPeriodDays")) is int and data["cleanupPeriodDays"] == days:
        return raw
    data["cleanupPeriodDays"] = days
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"


def gemini_text(raw):
    data = json_settings(raw)
    general = data.setdefault("general", {})
    if not isinstance(general, dict):
        raise ValueError("general がオブジェクトではありません")
    retention = general.setdefault("sessionRetention", {})
    if not isinstance(retention, dict):
        raise ValueError("sessionRetention がオブジェクトではありません")
    if retention.get("enabled") is False:
        return raw
    retention["enabled"] = False
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"


def codex_text(raw):
    value = tomllib.loads((ROOT / ".codex/config.toml").read_text(encoding="utf-8"))["history"]["persistence"]
    if value != "save-all":
        raise ValueError("dotfiles の履歴保存設定が無効です")
    data = tomllib.loads(raw)
    expected = copy.deepcopy(data)
    history = expected.setdefault("history", {})
    if not isinstance(history, dict):
        raise ValueError("history がテーブルではありません")
    history.update(persistence=value)
    history.pop("max_bytes", None)
    if data == expected:
        return raw

    newline = "\r\n" if "\r\n" in raw else "\n"
    lines = raw.splitlines(keepends=True)
    header = next((j for j, line in enumerate(lines) if HISTORY_HEADER.fullmatch(line.rstrip("\r\n"))), None)
    setting = f'persistence = "{value}"'
    if header is None:
        candidate = (raw.rstrip("\r\n") + newline * 2 if raw else "") + "[history]" + newline + setting + newline
    else:
        stop = next((j for j in range(header + 1, len(lines)) if HEADER.fullmatch(lines[j].rstrip("\r\n"))), len(lines))
        body = []
        inserted = False
        for line in lines[header + 1 : stop]:
            match = KEY_LINE.fullmatch(line.rstrip("\r\n"))
            if not match:
                body.append(line)
            elif match[2] == "persistence":
                comment = re.search(r"""(?:'[^']*'|"[^"]*")([ \t]+#.*)$""", line.rstrip("\r\n"))
                body.append(match[1] + setting + (comment[1] if comment else "") + newline)
                inserted = True
        if not inserted:
            body.insert(0, setting + newline)
        heading = lines[header].rstrip("\r\n") + newline
        candidate = "".join(lines[:header] + [heading] + body + lines[stop:])
    # 複雑な TOML 表現を取りこぼしても、履歴以外の意味が変わる書き込みは拒否する。
    if tomllib.loads(candidate) != expected:
        raise ValueError("履歴以外の設定を保ったまま TOML を変更できません")
    return candidate


def in_git_tree(path):
    for parent in (path, *path.parents):
        marker = parent / ".git"
        if parent == ROOT or marker.is_file() or (marker / "HEAD").is_file():
            return True
    return False


def write_local(path, previous, content, backup_dir):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink() or in_git_tree(path.resolve()):
        raise ValueError("シンボリックリンク先または Git 作業ツリーへの書き込みは行いません")
    if previous is not None:
        if in_git_tree(backup_dir.resolve()):
            raise ValueError("バックアップ先が Git 作業ツリー内です")
        backup_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
        with tempfile.NamedTemporaryFile(dir=backup_dir, prefix=path.name + ".", delete=False) as backup:
            backup.write(previous)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temporary:
        temp_path = Path(temporary.name)
        try:
            temporary.write(content.encode("utf-8"))
            temporary.close()
            current = path.read_bytes() if path.exists() else None
            if path.is_symlink() or current != previous:
                raise ValueError("確認後に設定が変更されたので上書きを中止しました")
            os.replace(temp_path, path)
        finally:
            temp_path.unlink(missing_ok=True)


def config_home(variable, fallback):
    return Path(os.environ.get(variable) or fallback).expanduser()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="設定を変更せずに差分を確認する")
    group.add_argument("--apply", action="store_true", help="既存設定の履歴関連キーだけを更新する")
    args = parser.parse_args()
    home = Path.home()
    tools = (
        ("Claude Code", "claude", config_home("CLAUDE_CONFIG_DIR", home / ".claude") / "settings.json", claude_text),
        ("Codex", "codex", config_home("CODEX_HOME", home / ".codex") / "config.toml", codex_text),
        ("Gemini CLI", "gemini", home / ".gemini/settings.json", gemini_text),
    )
    backup_dir = home / ".local/state/dotfiles/agent-history-backups"
    failed = False
    for name, command, path, transform in tools:
        if not (path.exists() or path.is_symlink() or shutil.which(command)):
            print(f"{name}: 設定・CLI を検出せず")
            continue
        try:
            if path.is_symlink() and not path.is_file():
                raise ValueError("設定へのリンクが切れています")
            previous = path.read_bytes() if path.exists() else None
            raw = previous.decode("utf-8") if previous is not None else ""
            result = transform(raw)
            if raw == result:
                status = "保持設定は一致"
            elif not args.apply:
                status = "保持設定に差分あり"
                failed = True
            else:
                write_local(path, previous, result, backup_dir)
                if transform(path.read_bytes().decode("utf-8")) != result:
                    raise ValueError("適用後の確認に失敗しました")
                status = "保持設定を適用"
            print(f"{name}: {status}")
        except (OSError, ValueError) as exc:
            print(f"{name}: 処理を中止 ({exc})")
            failed = True

    if os.environ.get("CLAUDE_CODE_SKIP_PROMPT_HISTORY") == "1":
        print("Claude Code: CLAUDE_CODE_SKIP_PROMPT_HISTORY=1 が履歴保存を無効化しています")
        failed = True
    detected = shutil.which("agy") or shutil.which("antigravity") or (home / ".gemini/antigravity").is_dir()
    if detected:
        print("Antigravity: 公式の自動保持設定なし。定期ジョブの conversations clean を別途確認")
    else:
        print("Antigravity: CLI・標準のデータディレクトリを検出せず")
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
