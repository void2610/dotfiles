#!/usr/bin/env python3
"""Codex Stop hook: enforce native file attachment instead of deliverable URLs."""
import json
import re
import sys
from pathlib import Path
from urllib.parse import unquote

EXT = r"(?:mp4|mov|m4v|webm|avi|mkv|gif|png|jpe?g|webp|pdf|docx?|pptx?|xlsx?|zip|html?|md)"
URL = re.compile(r'https?://[^\s<>"\]\)]+', re.I)
MD_LINK = re.compile(r'!?\[([^\]\n]+)\]\((?:<([^>\n]+)>|([^\s)\n]+))[^)\n]*\)')
LOCAL = re.compile(r'(?i)(?:sandbox:\s*|file:\s*|(?:/Users/|/tmp/|/workspace/|/mnt/data/|/private/tmp/|[A-Z]:[\\/])[^<>\n]*?\.' + EXT + r'(?=$|[\s\]\)。，]))')
MEDIA = re.compile(r'(?i)\.(?:mp4|mov|m4v|webm|avi|mkv|gif|png|jpe?g|webp|pdf|docx?|pptx?|xlsx?|zip)(?:$|[?#])')
REPORT = re.compile(r'(?:動画|録画|映像|画像|スクリーンショット|レポート|報告書|成果物|添付|ダウンロード|実機検証|実測結果|video|screenshot|recording|report|download|artifact)', re.I)
CLAIM = re.compile(r'(?:添付しました|添付済み|添付完了|添付してあります|attached (?:the|a|your|[0-9]+)|(?:video|report|file|image)s? (?:is|are) attached)', re.I)
NEGATIVE = re.compile(r'(?:未添付|添付できません|添付できなかった|添付されていません|not attached|unable to attach)', re.I)

def invalid_link(url, label=""):
    u = unquote(url).lower()
    if u.startswith(("sandbox:", "file:", "library-file:", "sediment:", "file-service:")):
        return True
    if re.search(r'chatgpt\.com/(?:library|backend-api/|space/)|(?:drive\.google\.com/file/|docs\.google\.com/|github\.com/user-attachments/|user-images\.githubusercontent\.com|files\.oaiusercontent\.com|blob\.core\.windows\.net|s3[.-].*amazonaws\.com)', u):
        return True
    if re.search(r'(?:x-amz-signature|x-goog-signature|[?&]sig=|[?&]token=)', u):
        return True
    if MEDIA.search(u):
        return True
    if REPORT.search(label) and u.startswith(("https://", "http://")):
        if re.match(r'https://github\.com/[^/]+/[^/]+/(?:pull|commit|compare|issues)/', u):
            return False
        return True
    return False

def bad_delivery(text):
    if LOCAL.search(unquote(text)):
        return True
    for m in MD_LINK.finditer(text):
        if invalid_link(m.group(2) or m.group(3), m.group(1)):
            return True
    return any(invalid_link(m.group(0), line) for line in text.splitlines() for m in URL.finditer(line))

def payloads(obj):
    if isinstance(obj, dict):
        yield obj
        for v in obj.values():
            if isinstance(v, (dict, list)):
                yield from payloads(v)
            elif isinstance(v, str) and v.lstrip().startswith(("{", "[")):
                try:
                    yield from payloads(json.loads(v))
                except (ValueError, RecursionError):
                    pass
    elif isinstance(obj, list):
        for v in obj:
            yield from payloads(v)

def native_receipt(path):
    """Check tool identity, current turn, submitted and accepted exact IDs."""
    if not path:
        return False
    pending = {}
    accepted = {}
    reads = {}
    verified = False
    try:
        with Path(path).open(encoding="utf-8") as fh:
            for line in fh:
                try:
                    event = json.loads(line)
                except ValueError:
                    continue
                p = event.get("payload", {})
                if not isinstance(p, dict):
                    continue
                if event.get("type") == "event_msg" and p.get("type") in ("task_started", "turn_started", "user_message"):
                    pending.clear()
                    accepted.clear()
                    reads.clear()
                    verified = False
                if event.get("type") != "response_item":
                    continue
                kind = p.get("type", "")
                if kind in ("function_call", "custom_tool_call", "mcp_tool_call"):
                    name = p.get("name")
                    if name in ("mcp__codex_apps__user_message_read_read_messages", "mcp__user_message__read_messages"):
                        try:
                            args = json.loads(p.get("arguments", "{}")) if isinstance(p.get("arguments"), str) else p.get("arguments", {})
                            if args.get("message_id") in accepted:
                                reads[p.get("call_id")] = args["message_id"]
                        except (ValueError, AttributeError, TypeError):
                            pass
                    if name in ("mcp__codex_apps__user_message_send_message", "mcp__user_message__send_message"):
                        try:
                            args = json.loads(p.get("arguments", "{}")) if isinstance(p.get("arguments"), str) else p.get("arguments", {})
                            ids = args.get("library_file_ids", [])
                            if args.get("channel") == "chatgpt" and ids and all(isinstance(i, str) and i.startswith("libfile") for i in ids):
                                pending[p.get("call_id")] = set(ids)
                        except (ValueError, AttributeError, TypeError):
                            pass
                elif kind in ("function_call_output", "custom_tool_call_output", "mcp_tool_call_output"):
                    ids = pending.pop(p.get("call_id"), None)
                    read_id = reads.pop(p.get("call_id"), None)
                    if read_id:
                        result = p.get("output", p.get("result", {}))
                        for record in payloads(result if isinstance(result, (dict, list)) else {"output": result}):
                            msg = record.get("message")
                            if isinstance(msg, dict) and msg.get("message_id") == read_id:
                                files = [a for a in msg.get("attachment_reactions", []) if a.get("type") == "file" and a.get("attachment_id")]
                                if len(files) >= len(accepted[read_id]):
                                    verified = True
                    if ids:
                        result = p.get("output", p.get("result", {}))
                        for receipt in payloads(result if isinstance(result, (dict, list)) else {"output": result}):
                            returned = receipt.get("submitted_library_file_ids", [])
                            if receipt.get("status") == "accepted" and receipt.get("channel") == "chatgpt" and receipt.get("message_id") and set(returned) == ids:
                                accepted[receipt["message_id"]] = ids
        return verified
    except (OSError, ValueError, TypeError):
        return False

def decide(data):
    text = data.get("last_assistant_message") or ""
    if not isinstance(text, str):
        return {"decision":"block", "reason":"成果物の提示ガード: 最終回答を確認できません。"}
    if bad_delivery(text):
        return {"decision":"block", "reason":"成果物の提示ガード: ローカルパス、Library/Space/Driveリンク、直接メディアURL、レポートのリンクによる納品は禁止です。ChatGPTのネイティブファイル添付だけを使ってください。使えない場合はLibraryへ保存し、親セッションへファイルIDを返してください。ユーザー向け回答にファイルリンクを出さないでください。"}
    if CLAIM.search(text) and not NEGATIVE.search(text) and not native_receipt(data.get("transcript_path")):
        return {"decision":"block", "reason":"成果物の提示ガード: 今ターンのネイティブ添付成功レシートを確認できないため、添付済みとは報告できません。Libraryへ保存した場合も親の実際の添付完了までは未添付と明記してください。"}
    return {}

if __name__ == "__main__":
    try:
        result = decide(json.load(sys.stdin))
    except (ValueError, TypeError, AttributeError):
        result = {"decision":"block","reason":"成果物の提示ガード: Hook入力の検証に失敗しました。"}
    print(json.dumps(result, ensure_ascii=False))
