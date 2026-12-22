# Claude Code Mods

Claude Code の function hooks (`CLAUDE_CODE_ENABLE_FUNCTION_HOOKS=1`) で動く自作プラグイン群。
常時ロードは `.claude/skills/<name>` → `../mods/<name>` の symlink で行う (`--plugin-dir` 不要)。

## Mod 一覧

| Mod | 主なイベント | 機能 |
| --- | --- | --- |
| `git-context` | `prompt.context` | 現在ブランチ・`git status --short`・main からの差分コミットを毎ターンのコンテキストに注入 |
| `guards` | `prompt.submit` / `tool.call` | ガード集約 (下表参照)。イベント登録は `index.ts` に一本化し、機能は 1 ファイル 1 ガード |
| `pr-watch` | `clock` / `prompt.submit` / `turn.start` / `turn.complete` / `ui.render` | セッションが開いた PR を購読して常駐監視 (今いるブランチに OPEN な PR があれば購読し、ブランチを移っても PR 単位で追い続ける。今いるブランチ以外の購読中の PR は 5 分間隔。購読はセッションごとに store へ持つ)。今いるブランチの PR は (gh 60 秒間隔 + バックオフ。CI が通り Copilot レビューの未解決スレッドも無い PR は 5 分間隔。push・コミット・fetch で HEAD か upstream が変わったら即時。マージ・クローズ済みの PR は手元が変わるか `/pr-watch`・↻ まで取り直さない)。購読中の PR の CI fail / Copilot レビュー未解決スレッド / マージ・クローズ (購読をやめる) で `$.prompt.submit` によりセッションを自動起床。CI とレビューの通知は、ターン中に起こすと終わるまで列で待たされて push 前の古い話になるので、ターン中は見送り、終わったらすぐ取り直してその時点の状態で決める。プロンプト直上の監視行はボタンで、押すと PR の checks ページを開く。`/pr-watch` で即時更新。Copilot が枠の不足などでレビューできなかった PR は、待っても付かないので CI が通った時点で片付いたものとして起こす |
| `flow-hud` | `ui.render` / `command.run` | flow 状態機械をプロンプト直上 (AbovePrompt) に常時表示 (goal・フェーズ列・report の approve ボタン)。`/flow-hud` で表示トグル、`mcp__flow-hud__status` 等のツールも提供 |
| `scratchpad-open` | `ui.render` / `command.run` / `clock` | scratchpad にファイルがある時だけプロンプト直上に `scratchpad (N)` ボタンを表示し、押すと Finder で開く。`/scratchpad` コマンドも同じ動作 |
| `artifact-archive` | `tool.call` | 一時ディレクトリ (`/tmp`・`/var/folders` = scratchpad) からの Artifact publish を deny し、`~/Documents/claude-artifacts/` への保存へ誘導 |
| `ntfy-notify` | `turn.complete` | メインループのターン完了を `notify.sh` 経由で ntfy.sh にプッシュ通知 (サブエージェント・中断は除外) |
| `turn-timer` | `turn.complete` | ターンの所要時間とトークン消費をトースト表示 |
| `nvim-title-state` | `turn.start` / `tool.check` / `tool.call` / `turn.complete` / `session.end` | nvim の :terminal 内で動く Claude の状態 (作業中 / 許可待ち / 完了) を `$NVIM` 経由で親 nvim のタブタイトルへ通知 |

## guards の内訳 (`guards/hooks/`)

| ファイル | 発火 | 内容 |
| --- | --- | --- |
| `git-skill-enforcer.ts` | Bash | `git commit` / `git push` / `gh pr create` の直接実行を deny し、`CLAUDE_GIT_SKILL=<skill>` マーカー付き (スキル経由) のみ許可。コマンドの位置に来たものだけを見るので、grep のパターン等の引数中の語では止めない |
| `branch-track-guard.ts` | Bash | `origin/main` 起点のブランチ作成 (`--no-track` なし) と upstream の main 向け変更を deny |
| `comment-style-guard.ts` | Edit / Write | 複数行コメントブロックの追加を検知し、CLAUDE.md の Comments ルールに沿った削減ワークフローを注入 |
| `task-contract-trigger.ts` | prompt.submit | 開放的依頼の語彙を検知し task-contract スキルの発動を指示 |
| `explain-diff-trigger.ts` | prompt.submit | PR のレビュー・解説の依頼 (同じ文の中の #番号・PR・URL とレビュー・解説の語) を検知し explain-diff-html スキルの発動を指示。一覧の依頼・質問と、人が送っていない投入 (pr-watch の起床・タスク通知等) は除く |
| `reset-restack-hint.ts` | prompt.submit | reset / 積み直し系の依頼で「破壊的操作をせずコミットを積み直せ」と注入 |
| `gh-stack-help.ts` | prompt.submit | スタック PR 関連の依頼で gh の help をセッション 1 回だけ注入 |

## 開発メモ

- 検証 3 段: `claude plugin validate <dir>` / `cd .claude/mods && biome check <dir>` / `npx -y -p typescript tsc -p tsconfig.json --noEmit`
- テスト: 判断は `hooks/` の副作用のない `.ts` に切り出し、`<mod>/tests/*.test.ts` に node:test で書く。`cd .claude/mods && node --test */tests/*.test.ts` で走る (Node の型除去で `.ts` を直接読むので、テストからは拡張子付きで import する)
- フックの流れ (gh の応答・ブランチ移動・起こす文面) は `<mod>/*.test.ts` (Mod 直下) に `claude-code/testing` で書き、`claude plugin test <mod>` で走らせる。`$.process.run` / `$.store` を test の `on` で答え、タイマーは `mock.clock` で進める。この実行は `tests/` の node:test も読もうとして load 失敗を出すので、Mod 直下のファイルの結果だけを見る
- `~/.claude/mods` の Mod は起動時に読み込まれ、編集は動いているセッションに反映されない。実地で確かめるのは新しいセッションから
- 型: 生成コマンドは無く、エンジンが書く。plugin-authoring スキルを読み込むと、そのビルドの API と組み込みツールを収めた `claude-code.d.ts` が書かれ、読み込み結果にパスが出るので `types/claude-code.d.ts` へ複写する (`types/` と `node_modules/` は gitignore)
- biome はリポジトリルートから実行すると nested root エラーになるため、この `mods/` ディレクトリから実行する
- 同一イベントの matcher なし重複登録はエンジンに拒否されるため、イベント登録は各 Mod の `index.ts(x)` に束ねる
- 自前登録ツールや `Artifact` 等、生成型の tool union に無いツールの `tool.call` matcher は RegExp で書く
