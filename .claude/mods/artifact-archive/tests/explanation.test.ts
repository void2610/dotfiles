import assert from "node:assert/strict";
import { test } from "node:test";
import { explanationMissing, explanationProblems } from "../hooks/explanation.ts";

const page = (link: string) =>
  `<h1>t</h1>\n<p class="source-link">対象: ${link}</p>`;

test("PR の URL と見出しがあれば通す", () => {
  assert.deepEqual(
    explanationProblems(
      page(
        '<a href="https://github.com/AKARI-Inc/polaris/pull/4204">AKARI-Inc/polaris#4204</a>',
      ),
    ),
    [],
  );
});

test("リンクの見出しが空なら止める", () => {
  assert.equal(
    explanationProblems(
      page('<a href="https://github.com/AKARI-Inc/polaris/pull/4204"></a>'),
    ).length,
    1,
  );
});

test("href が空なら止める", () => {
  assert.equal(explanationProblems(page('<a href="">x</a>')).length, 1);
});

test("対象の行が無ければ止める", () => {
  assert.equal(explanationProblems("<h1>t</h1>").length, 1);
});

test("差し込み口が残っていれば止める", () => {
  assert.equal(
    explanationProblems(page('<a href="{{SOURCE_URL}}">{{SOURCE_LABEL}}</a>'))
      .length,
    2,
  );
});

test("まだ無いページは対象の欠けでなく、書いてから開くよう言う", () => {
  const msg = explanationMissing("/a/2026-01-01-explanation-x.html");
  assert.match(msg, /まだ無い/);
  assert.doesNotMatch(msg, /対象が欠けている/);
});
