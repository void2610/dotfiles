import assert from "node:assert/strict";
import { test } from "node:test";
import { playModeDeny } from "../hooks/play-mode-guard.ts";

test("uloop で Play に入るのは止める", () => {
  assert.ok(playModeDeny("uloop control-play-mode --action Play"));
  assert.ok(playModeDeny("cd p && uloop control-play-mode --action 'Play'"));
});

test("uloop で Play を止めるのは通す", () => {
  assert.equal(playModeDeny("uloop control-play-mode --action Stop"), undefined);
});

test("動的コードで Play に入るのは止める", () => {
  assert.ok(playModeDeny("uloop execute-dynamic-code --code 'UnityEditor.EditorApplication.EnterPlaymode(); return 1;'"));
  assert.ok(playModeDeny("uloop execute-dynamic-code --code 'EditorApplication.isPlaying = true;'"));
});

test("Play に入らない動的コードと liminal の入口は通す", () => {
  assert.equal(playModeDeny("uloop execute-dynamic-code --code 'return Application.isPlaying;'"), undefined);
  assert.equal(playModeDeny("liminal --mode editor exec Editor/Playmode/Enter"), undefined);
});
