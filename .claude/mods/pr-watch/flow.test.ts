import { expect, mock, test } from "claude-code/testing";

const URL = "https://github.com/o/r/pull/353";

test("開いた PR を購読し、別のブランチへ移ってからのマージでセッションを起こす", async ($, on) => {
  let branch = "feat/x";
  let state = "OPEN";
  const submitted: string[] = [];
  const clock = mock.clock(on);
  const store = new Map<string, unknown>();
  on("store.get", (_, e) => ({ value: store.get(e.key) }));
  on("store.set", (_, e) => {
    store.set(e.key, e.value);
    return { value: undefined };
  });

  on("session.id", () => ({ value: "s1" }));
  on("session.start", (_, e) => ({ cwd: e.cwd }));
  on("ui.invalidate", () => ({ value: undefined }));
  on("prompt.submit", (_, e) => {
    submitted.push(e.text);
    return { text: e.text };
  });
  on("command.register", () => ({ value: { command: "pr-watch" } }));
  on("process.run", (_, e) => {
    const a = e.argv.join(" ");
    const ok = (stdout: string) => ({
      value: { exitCode: 0, stdout, stderr: "" },
    });
    if (a === "git rev-parse --abbrev-ref HEAD") return ok(branch);
    if (a.startsWith("git rev-parse")) return ok(`${branch}-sha`);
    if (a.startsWith("git symbolic-ref")) return ok("origin/main");
    if (a.startsWith("gh pr view")) {
      // main には PR が無いので、URL 指定の無い取得は失敗する
      if (!a.includes(URL) && branch === "main") {
        return {
          value: { exitCode: 1, stdout: "", stderr: "no pull requests found" },
        };
      }
      return ok(
        JSON.stringify({
          number: 353,
          state,
          url: URL,
          statusCheckRollup: [{ conclusion: "SUCCESS" }],
          reviews: [],
        }),
      );
    }
    return { value: { exitCode: 1, stdout: "", stderr: "" } };
  });

  // 監視は 5 秒おきのタイマーで回る
  await $.session.start({ cwd: "/", surface: "terminal", isInteractive: true });
  await clock.advance(5000);
  expect(store.get("subs:s1")).toEqual([{ number: 353, url: URL, nextAt: 0 }]);

  branch = "main";
  state = "MERGED";
  submitted.length = 0;
  await clock.advance(5000);

  expect(submitted.some((t) => t.includes("PR #353 がマージされた"))).toBe(
    true,
  );
  expect(store.get("subs:s1")).toEqual([]);
});

test("/pr-watch で取り直したときも、CI の失敗でセッションを起こす", async ($, on) => {
  const submitted: string[] = [];
  const clock = mock.clock(on);
  const store = new Map<string, unknown>();
  on("store.get", (_, e) => ({ value: store.get(e.key) }));
  on("store.set", (_, e) => {
    store.set(e.key, e.value);
    return { value: undefined };
  });
  on("session.id", () => ({ value: "s1" }));
  on("ui.invalidate", () => ({ value: undefined }));
  on("prompt.submit", (_, e) => {
    submitted.push(e.text);
    return { text: e.text };
  });
  on("process.run", (_, e) => {
    const a = e.argv.join(" ");
    const ok = (stdout: string) => ({
      value: { exitCode: 0, stdout, stderr: "" },
    });
    if (a === "git rev-parse --abbrev-ref HEAD") return ok("feat/x");
    if (a.startsWith("git rev-parse")) return ok("sha");
    if (a.startsWith("git symbolic-ref")) return ok("origin/main");
    if (a.startsWith("gh pr view")) {
      return ok(
        JSON.stringify({
          number: 353,
          state: "OPEN",
          url: URL,
          statusCheckRollup: [{ conclusion: "FAILURE" }],
          reviews: [],
        }),
      );
    }
    return { value: { exitCode: 1, stdout: "", stderr: "" } };
  });

  const r = await $.command.run({ command: "pr-watch", args: "" });
  expect(r.text).toContain("pr-watch #353 CI:fail");
  await clock.settle();
  expect(submitted.some((t) => t.includes("PR #353 の CI が fail した"))).toBe(
    true,
  );
});

type Check = { conclusion?: string; status?: string };

// ターン中に CI の結果を見た PR を、ターンの終わりにどう伝えるかを見る。atTurnEnd はターンが終わるまでに変わった後の CI の結果
async function noticesAfterTurn(
  $: Parameters<Parameters<typeof test>[1]>[0],
  on: Parameters<Parameters<typeof test>[1]>[1],
  atTurnEnd: Check[],
  atTurnStart: Check[] = [{ conclusion: "SUCCESS" }],
): Promise<{ during: string[]; after: string[] }> {
  let checks = atTurnStart;
  let head = "sha1";
  const submitted: string[] = [];
  const clock = mock.clock(on);
  const store = new Map<string, unknown>();
  on("store.get", (_, e) => ({ value: store.get(e.key) }));
  on("store.set", (_, e) => {
    store.set(e.key, e.value);
    return { value: undefined };
  });
  on("session.id", () => ({ value: "s1" }));
  on("session.start", (_, e) => ({ cwd: e.cwd }));
  on("ui.invalidate", () => ({ value: undefined }));
  on("prompt.submit", (_, e) => {
    submitted.push(e.text);
    return { text: e.text };
  });
  on("command.register", () => ({ value: { command: "pr-watch" } }));
  on("turn.start", (_, e) => ({ text: e.text, turnId: e.turnId }));
  on("turn.complete", (_, e) => ({ text: e.answer }));
  on("process.run", (_, e) => {
    const a = e.argv.join(" ");
    const ok = (stdout: string) => ({
      value: { exitCode: 0, stdout, stderr: "" },
    });
    if (a === "git rev-parse --abbrev-ref HEAD") return ok("feat/x");
    if (a.startsWith("git rev-parse")) return ok(head);
    if (a.startsWith("git symbolic-ref")) return ok("origin/main");
    if (a.startsWith("gh pr view")) {
      return ok(
        JSON.stringify({
          number: 353,
          state: "OPEN",
          url: URL,
          statusCheckRollup: checks,
          reviews: [
            {
              author: { login: "copilot-pull-request-reviewer" },
              body: "Copilot was unable to review this pull request because the user who requested the review has insufficient remaining quota.",
            },
          ],
        }),
      );
    }
    return { value: { exitCode: 1, stdout: "", stderr: "" } };
  });

  await $.session.start({ cwd: "/", surface: "terminal", isInteractive: true });
  await $.turn.start({ text: "直して", turnId: "t1" });
  await clock.advance(5000);
  const during = [...submitted];

  checks = atTurnEnd;
  if (atTurnEnd.some((c) => c.conclusion !== "SUCCESS")) head = "sha2";
  await $.turn.complete({
    turnId: "t1",
    answer: "",
    reason: "answer",
    durationMs: 1,
    isAborted: false,
  });
  await clock.advance(5000);
  return { during, after: submitted.slice(during.length) };
}

test("ターン中に CI が通っても、終わるまでに push して走り直していれば起こさない", async ($, on) => {
  const { during, after } = await noticesAfterTurn($, on, [
    { status: "IN_PROGRESS" },
  ]);
  expect(during).toEqual([]);
  expect(after).toEqual([]);
});

test("ターン中に CI が通り、終わっても通ったままなら、終わってから 1 回だけ起こす", async ($, on) => {
  const { during, after } = await noticesAfterTurn($, on, [
    { conclusion: "SUCCESS" },
  ]);
  expect(during).toEqual([]);
  expect(after.length).toBe(1);
  expect(after[0]).toContain("PR #353 の CI が全て完了し");
});

test("CI が 1 つも付いていない PR は、完了ではなく、結果が無いと伝える", async ($, on) => {
  const { after } = await noticesAfterTurn($, on, [], []);
  expect(after.length).toBe(1);
  expect(after[0]).toContain("PR #353 には CI の結果が 1 つも付いておらず");
  expect(after[0]).not.toContain("全て完了");
});

test("ターン中に CI が落ち、終わっても落ちたままなら、終わってから起こす", async ($, on) => {
  const { after } = await noticesAfterTurn($, on, [{ conclusion: "FAILURE" }]);
  expect(after.length).toBe(1);
  expect(after[0]).toContain("PR #353 の CI が fail した");
});
