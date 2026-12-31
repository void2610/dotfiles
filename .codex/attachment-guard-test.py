import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
spec=importlib.util.spec_from_file_location("guard", Path(__file__).with_name("attachment-guard.py"))
guard=importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)

class AttachmentGuardTests(unittest.TestCase):
    def test_other_delivery_routes_rejected(self):
        for text in (
            "[動画](sandbox:/Users/example/Movies/clip.mp4)",
            "[動画](https://chatgpt.com/library?file_id=example)",
            "[レポートを開く](https://chatgpt.com/space/page_example)",
            "[報告書](https://github.com/a/b/blob/main/report.md)",
            "https://files.oaiusercontent.com/file-example",
            "動画はこちら https://example.com/a",
            "[clip](https://example.com/clip.mp4)",
            "[PDF](file:///C:/Users/example/report.pdf)",
            "[動画](https://github.com/user-attachments/assets/example)",
            "添付しました",
        ):
            with self.subTest(text=text):
                self.assertEqual(guard.decide({"last_assistant_message":text})["decision"],"block")

    def test_normal_replies(self):
        for text in (
            "PR #12 https://github.com/a/b/pull/12",
            "修正内容はsrc/main.pyです。",
            "Libraryに保存しました。親での直接添付は未添付。",
            "動画は用意しましたが添付できませんでした。",
        ):
            with self.subTest(text=text):
                self.assertEqual(guard.decide({"last_assistant_message":text}),{})

    def test_receipt_provenance_and_turn(self):
        def event(kind, **args):
            return {"type":"response_item","payload":{"type":kind,**args}}
        args={"channel":"chatgpt","library_file_ids":["libfile-example"]}
        receipt={"channel":"chatgpt","status":"accepted","message_id":"msg-example","submitted_library_file_ids":["libfile-example"]}
        send=event("function_call",name="mcp__codex_apps__user_message_send_message",call_id="c1",arguments=json.dumps(args))
        output=event("function_call_output",call_id="c1",output=json.dumps(receipt))
        with tempfile.TemporaryDirectory() as td:
            transcript=Path(td)/"transcript.jsonl"
            def decide(rows):
                transcript.write_text("\n".join(json.dumps(r) for r in rows),encoding="utf-8")
                return guard.decide({"last_assistant_message":"添付しました","transcript_path":str(transcript)})
            read=event("function_call",name="mcp__codex_apps__user_message_read_read_messages",call_id="c2",arguments=json.dumps({"message_id":"msg-example"}))
            read_result=event("function_call_output",call_id="c2",output=json.dumps({"message":{"message_id":"msg-example","attachment_reactions":[{"type":"file","attachment_id":"attach-example"}]}}))
            self.assertEqual(decide([send,output])["decision"],"block")
            self.assertEqual(decide([send,output,read,read_result]),{})
            self.assertEqual(decide([output])["decision"],"block")
            self.assertEqual(decide([event("function_call",name="exec_command",call_id="c1",arguments=json.dumps(args)),output])["decision"],"block")
            self.assertEqual(decide([send,event("function_call_output",call_id="c1",output=json.dumps({**receipt,"submitted_library_file_ids":["libfile-other"]}))])["decision"],"block")
            self.assertEqual(decide([send,output,read,read_result,{"type":"event_msg","payload":{"type":"task_started"}}])["decision"],"block")

if __name__=="__main__":
    unittest.main()
