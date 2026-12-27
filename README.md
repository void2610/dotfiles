# dotfiles

個人用のdotfiles設定リポジトリです。
パッケージ管理と Homebrew 管理は別の `nix-config` リポジトリで行い、このリポジトリは主にシェルやアプリ設定を管理します。

## セットアップ手順

### 1. リポジトリのクローン

```bash
git clone https://github.com/yourusername/dotfiles.git ~/dotfiles
cd ~/dotfiles
```

### 2. Nix / nix-darwin 設定の適用

```bash
cd ~/nix-config
darwin-rebuild switch --flake .#<nix-configで定義したホスト名>
```

### 3. dotfilesのシンボリックリンク作成

```bash
./install.sh
```

既存の設定は実行ごとに別の `~/backup/dotfiles.*` ディレクトリへ退避し、以前のバックアップは削除しません。既に正しいリンクがある場合は何もしません。

`~/.claude`・`~/.codex` には管理対象の設定・補助ファイルだけを個別にリンクします。履歴・認証情報や既存設定は移動・置換しません。以前からリポジトリを指すディレクトリリンクがある場合も、データ移行はせず維持します。他のアプリに触れず、エージェントのリンクだけを確認・作成するには `./link.sh --agents-only` を使用します。既存設定との競合や別の場所へのリンクがあり反映を保留する場合、このモードは終了コード 1 を返します。保留した設定の履歴保持項目は、元の設定ファイルへ個別に反映してください。

## ファイル構成

- `install.sh`: dotfilesのシンボリックリンク作成スクリプト
- `MANUAL_APPS.md`: 手動インストールが必要なアプリケーション一覧
- `.config/`: 各種アプリケーションの設定ファイル
- `.zshrc`: Zshシェルの設定
- `.gitconfig`: Git設定
- `.tmux.conf`: tmux設定
- `.claude/`: Claude Code の設定
- `.codex/`: Codex の設定

## コードエージェントの履歴保持

[履歴保持ポリシーと各端末での適用手順](docs/agent-history.md)
