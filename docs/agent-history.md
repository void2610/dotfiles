# コードエージェントの履歴保持

履歴保持の設定だけを dotfiles で共有する。会話本文、プロジェクト履歴、ログ、トークン、認証情報、ローカル設定のバックアップは Git に入れない。

| エージェント | 共通方針 |
| --- | --- |
| Claude Code | `cleanupPeriodDays = 36500`。約100年の有限値で、無期限指定ではない。Anthropic の [設定リファレンス](https://code.claude.com/docs/en/settings-reference) を参照。 |
| Codex | `[history]` の `persistence = "save-all"` を明示し、末尾以外を削除する `max_bytes` は指定しない。これは `history.jsonl` の設定であり、全セッションやクラウドの保持を無期限にする設定ではない。[設定リファレンス](https://developers.openai.com/codex/config-reference/) |
| Gemini CLI | 導入済みの端末のみ、ユーザー設定の `general.sessionRetention.enabled = false` で自動削除を無効化する。[セッション管理](https://geminicli.com/docs/cli/session-management/) |
| Google Antigravity | Gemini CLI とは別製品。公式の [設定リファレンス](https://antigravity.google/docs/settings/) に自動保持の指定はないため、未公開の設定値を追加しない。会話の管理には [公式コマンド](https://antigravity.google/docs/cli/conversations/) があり、定期実行やラッパーで `agy conversations clean` を呼んでいないか確認する。 |

## 各端末での適用

dotfiles を更新し、リポジトリのルートで実行する。Python 3.11 以上が必要。Windows では `python3` の代わりに `py -3` を使用できる。Windows と WSL を併用している場合、ホームと設定が別なので両方で確認する。

```sh
python3 scripts/agent-history.py --check
python3 scripts/agent-history.py --apply
python3 scripts/agent-history.py --check
```

- `--check` は読み取り専用。設定の差分や読み取りエラーがある場合は終了コード1。対象アプリが見つからなければ、その設定は作成しない。
- `--apply` は保持設定のキーだけを変更する。独立した設定ファイルを変更するときは、元の設定をユーザーのホーム内の `~/.local/state/dotfiles/agent-history-backups/` に固有名で退避する。この退避先も共有・公開しない。
- `CLAUDE_CONFIG_DIR` と `CODEX_HOME` の指定を優先する。すでに同じ dotfiles の設定を参照している端末は Git の更新で反映される。別の Git 作業ツリーや設定ファイルへのリンクは上書きしない。TOML の複雑な書き方などで安全に合成できない場合はファイルを変更せず、差分だけを手動で確認する。
- この作業のためにホームディレクトリをリンクし直したり、設定フォルダごとコピーしたりしない。コマンドは履歴ファイルに触れない。

## 保存を妨げる別の設定

起動ラッパーやワークスペース・組織設定は、ユーザー設定を上書きすることがある。Claude Code の `CLAUDE_CODE_SKIP_PROMPT_HISTORY=1` と `--no-session-persistence`、Codex の `--ephemeral` と `--ignore-user-config`、Gemini CLI のワークスペース／システムの `sessionRetention` を確認する。OS のクリーンアップやクラウド側の保持期間は、この共通設定では変更しない。

重要な履歴の控えが必要な場合は、製品・バージョンごとに実際の保存先を確認し、アプリ停止中に端末の暗号化バックアップへ保存する。稼働中のデータベースをファイル一つだけコピーしない。異なる端末やプロセスから同じ履歴ディレクトリに同時に書き込まない。
