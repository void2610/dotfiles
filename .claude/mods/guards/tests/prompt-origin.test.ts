import assert from "node:assert/strict";
import { test } from "node:test";
import { isHumanPrompt } from "../hooks/prompt-origin.ts";

const HUMAN = ["composer", "bridge", "sdk", "slack-ping"];
const MACHINE = [
  "peer",
  "channel",
  "task-notification",
  "scheduled-trigger",
  "auto-continuation",
  "plugin",
];

test("依頼の語に反応してよいのは人の入力だけ", () => {
  for (const kind of HUMAN) assert.ok(isHumanPrompt(kind), kind);
  for (const kind of MACHINE) assert.ok(!isHumanPrompt(kind), kind);
});
