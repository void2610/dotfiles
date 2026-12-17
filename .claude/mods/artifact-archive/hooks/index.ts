import type { Register } from "claude-code";
import { explanationDeny, explanationMissing, explanationProblems } from "./explanation.ts";

const ARCHIVE_DIR = "~/Documents/claude-artifacts";

// scratchpad (/private)/tmp 配下は セッション終了で消えるため配信元にさせない
const EPHEMERAL = /^\/(private\/)?(tmp|var\/folders)\//;

// explain-diff-html の解説ページの名前 (YYYY-MM-DD-explanation-<slug>.html)
const EXPLANATION = /explanation[^/\s'"]*\.html$/;
const EPHEMERAL_EXPLANATION_IN_COMMAND =
  /(^|[\s'"=])\/(private\/)?(tmp|var\/folders)\/[^\s'"]*explanation[^\s'"]*\.html/;
const EXPLANATION_DENY = `解説ページを一時ディレクトリに置くのは禁止。${ARCHIVE_DIR}/YYYY-MM-DD-explanation-<slug>.html に書き直すこと (泉 2026-10-30・11-11。/tmp は消えて読み返せない)。`;

type ArtifactArgs = { action?: string; file_path?: string; asset?: boolean };

const OPEN_EXPLANATION =
  /(?:^|[\s;&|(])open\s+(?:-[a-zA-Z]+\s+)*['"]?([^\s'"]*claude-artifacts\/[^\s'"]*explanation[^\s'"]*\.html)/;

export const register: Register = (on) => {
  on("tool.call", { tool: "Write" }, (_$, e, next) => {
    if (EPHEMERAL.test(e.file_path) && EXPLANATION.test(e.file_path))
      return { deny: EXPLANATION_DENY };
    if (EXPLANATION.test(e.file_path)) {
      const problems = explanationProblems(e.content ?? "");
      if (problems.length) return { deny: explanationDeny(problems) };
    }
    return next(e);
  });

  on("tool.call", { tool: "Bash" }, async (_$, e, next) => {
    // Write 以外 (REPL の write・heredoc) で書いたページも、開く前に対象を見る
    const opened = OPEN_EXPLANATION.exec(e.command)?.[1];
    if (opened) {
      const path = opened.replace(/^~/, (await _$.env.get("HOME")) ?? "~");
      const html = (await _$.fs.read(path).catch(() => null)) as string | null;
      // 同じコマンドで書いてから開くと、判定の時点ではまだ無いので対象の欠けと取り違える
      if (html === null) return { deny: explanationMissing(path) };
      const problems = explanationProblems(html);
      if (problems.length) return { deny: explanationDeny(problems) };
    }
    // 一時ディレクトリから正しい置き場へ移すコマンドは通す
    if (
      EPHEMERAL_EXPLANATION_IN_COMMAND.test(e.command) &&
      !e.command.includes("claude-artifacts")
    )
      return { deny: EXPLANATION_DENY };
    return next(e);
  });

  // 生成型の tool union に Artifact が無いため RegExp matcher で束縛する
  on("tool.call", { tool: /^Artifact$/ }, async (_$, e, next) => {
    const args = e as unknown as ArtifactArgs;
    const isPublish = (args.action ?? "publish") === "publish" && !args.asset;
    if (isPublish && args.file_path && /\.html?$/.test(args.file_path)) {
      // テンプレートの差し込み口を埋め忘れたまま見出しに {{TITLE}} が出るページを出さない (2026-12-09)
      const html = (await _$.fs.read(args.file_path).catch(() => "")) as string;
      const left = [...new Set(html.match(/\{\{[A-Z_]+\}\}/g) ?? [])];
      if (left.length)
        return {
          deny: `テンプレートの差し込み口が埋まっていない: ${left.join(" ")}。全部埋めてから publish すること。`,
        };
      if (EXPLANATION.test(args.file_path)) {
        const problems = explanationProblems(html);
        if (problems.length) return { deny: explanationDeny(problems) };
      }
    }
    if (isPublish && args.file_path && EPHEMERAL.test(args.file_path)) {
      return {
        deny: `一時ディレクトリからの publish は禁止。ファイルを ${ARCHIVE_DIR}/ へ内容が分かる kebab-case 名で保存し直し、そこから publish し直すこと (セッション終了後もソースを残すため)。${ARCHIVE_DIR} が作業ディレクトリの外で Artifact が読めないときは、そこに残したうえで、作業ディレクトリの中の git に入らない置き場 (.git/ の下など) へ写して publish する。`,
      };
    }
    return next(e);
  });
};
