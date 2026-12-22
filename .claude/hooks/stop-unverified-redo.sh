#!/bin/bash
# 最後の応答に未確認を表す言い回しがあれば停止を止め、確かめてから答え直させる
input=$(cat)
transcript=$(echo "$input" | jq -r '.transcript_path // empty')
session_id=$(echo "$input" | jq -r '.session_id // "none"')
# Stop の時点で transcript に最後の応答がまだ書かれていない回があるため、入力の last_assistant_message も見る
last=$(echo "$input" | jq -r '.last_assistant_message // empty')

# 直近のユーザー入力より後の assistant のテキストだけを見る。記録は数百 MB になるので末尾の 3000 行だけを読む
text=""
if [ -f "$transcript" ]; then
  text=$(jq -rs '
    (map(.type == "user" and ((.message.content | type) == "string" or any(.message.content[]?; .type == "text"))) | rindex(true)) as $u
    | .[(($u // -1) + 1):]
    | map(select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text)
    | join("\n")
  ' < <(tail -n 3000 "$transcript") 2>/dev/null)
fi
text="${text}"$'\n'"${last}"
raw="$text"
# 「」やバッククォートの中は過去の発言やフックの文言への言及なので、未確認の申告として数えない (差し戻された言い回しを引いて答え直すたびに再び止まる)
text=$(printf '%s' "$text" | perl -CSD -Mutf8 -pe 's/「[^「」\n]*」//g; s/`[^`\n]*`//g')
# 「誰も見ていない」は画面を開いている人がいない状態の説明で、確認の未実施ではない
text=$(printf '%s' "$text" | perl -CSD -Mutf8 -pe 's/(誰|だれ)も見て(い)?(ない|ません|なかった)//g')
# 主語がコード・計画・検査など (「〇〇が」「〇〇で」) の文は、そのコードが何を判定しないかの説明で、確認の未実施ではない
text=$(printf '%s' "$text" | perl -CSD -Mutf8 -ne 'for my $s (split /(?<=。)|\n/) { next if $s =~ /(コード|関数|計画|検査|テスト|ルール|フック|実装|処理|ドライバ|driver|lint|CI|PR)(が|で|の中で)/; print "$s\n" }')
# 「〜ないか調べる」は確かめる中身を言う問いで未実施の申告ではない (推測の「ないかも」と理由の「ないから」は残す)
text=$(printf '%s' "$text" | perl -CSD -Mutf8 -pe 's/ない(?=か(?![もら]))/ナイ/g')

# 動詞 (確かめる・確認・検証・調べる・裏取り・読む・見る) の未実施と「未確認・未検証・未読」を拾う
pattern='(確かめ|調べ|見|聞い|試し)て(い)?(ない|ません|なかった)|読んで(い)?(ない|ません|なかった)|(確かめ|調べ)られ(てい)?(ない|ません|なかった)|(確認|検証|照合|突き合わせ|裏取り|実測|動作確認)(は|を|が)?(して|できて|でき|されて)(い)?(ない|ません|なかった)|未確認|未検証|未読|未調査|未照合|裏取りなし|確認なし|要確認|確認待ち'
hit=$(echo "$text" | grep -oE "$pattern" | sort -u | head -5 | paste -sd '、' -)

# かなを含まず、英語の機能語が3つ以上か、機能語を含む英小文字の語が3つ以上ある段落は、日本語で書くべき段落を英語で書いたとみなす
english=$(printf '%s' "$raw" | perl -0 -CSD -Mutf8 -ne '
  s/```.*?```//gs; s/`[^`\n]*`//g; s/「[^「」]*」//g; s{https?://\S+}{}g;
  for my $p (split /\n\s*\n/) {
    next if $p =~ /[\p{Hiragana}\p{Katakana}]/;
    my $n = () = $p =~ /\b(?:the|and|is|are|to|of|in|for|that|this|with|was|it|not|be)\b/gi;
    my $w = () = $p =~ /\b[a-z]{2,}\b/g;
    if ($n >= 3 || ($n >= 1 && $w >= 3)) { (my $s = $p) =~ s/\s+/ /g; print substr($s, 0, 60), "\n"; last }
  }')

counter="${TMPDIR:-/tmp}/claude-unverified-redo-${session_id}"
if [ -n "$english" ]; then
  count=$(cat "$counter" 2>/dev/null || echo 0)
  if [ "$count" -lt 3 ]; then
    echo $((count + 1)) > "$counter"
    jq -n --arg s "$english" '{
      decision: "block",
      reason: ("応答に英語で書いた段落がある (" + $s + "…)。ユーザーへの応答はすべて日本語で書き直すこと。")
    }'
    exit 0
  fi
fi
if [ -z "$hit" ]; then
  rm -f "$counter"
  exit 0
fi

# 確かめようがない事項で無限に止め続けないよう、連続 3 回で打ち切る
count=$(cat "$counter" 2>/dev/null || echo 0)
if [ "$count" -ge 3 ]; then
  rm -f "$counter"
  exit 0
fi
echo $((count + 1)) > "$counter"

jq -n --arg hit "$hit" '{
  decision: "block",
  reason: ("応答に未確認を表す言い回し (" + $hit + ") が含まれている。確かめていない事項を実際に調べて (コード・GitHub・Notion・Slack 等の一次情報を取り直して) 事実を確定させ、その結果で応答をやり直すこと。どうしても確かめられない場合は、何を試してなぜ確かめられないのかを具体的に書くこと。")
}'
