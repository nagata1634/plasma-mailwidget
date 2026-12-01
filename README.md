# メール・ToDo・予定のウィジェット（KDE Plasma 6）

| ウィジェット | 見えるもの |
|---|---|
| メール | Gmail の受信箱（差出人・件名・日時だけ。**本文は読みません**）。最小は「未読の件数と最新の 1 通」 |
| ToDo | Google ToDo。押すと完了、＋で追加（**消す操作はありません**）。最小は「次の 1 件と期限」 |
| 予定 | iCalendar（ICS）の予定 |

[koma（コマ）](https://github.com/nagata1634/koma) のマス目にも、普通のデスクトップにも置けます。**個人の道具で、試作です。** ほかの環境ではまだ試していません。

## 入れ方
```sh
bash package/contents/install-bridge.sh            # 中継（~/.local/bin と systemd --user。管理者の権限は不要）
kpackagetool6 -t Plasma/Applet -i package          # メール
kpackagetool6 -t Plasma/Applet -i task-package     # ToDo
kpackagetool6 -t Plasma/Applet -i calendar-package # 予定
```
要るもの: Python 3、`secret-tool`（libsecret）。予定のウィジェットを使うなら `python3-dateutil` も。

Gmail と Google ToDo は直接読むので、**Thunderbird は要りません**。Gmail 以外のメールや予備として裏で動かしたいときだけ、`install-bridge.sh --thunderbird`。

## Google につなぐ
ウィジェットを置くと、鍵が無いときだけ手順と入力欄が出ます。**自分の** Google Cloud で作った「デスクトップ アプリ」のクライアント ID とシークレットを入れて、「確認して始める」を押します。

- 鍵と許可は Secret Service（KWallet など）にだけ保存します。Google が受け付け、実際に読めたときだけです
- 値は命令行・記録・設定ファイルに出しません
- ウィジェットと中継は、この PC の中（127.0.0.1）で合言葉つきで話します
- メールは `gmail.metadata`、ToDo は `tasks` の許可だけを求めます
- 公開していないプロジェクト（テスト中）だと、許可が 7 日で切れることがあります

## 試験
`python3 tests/test_setup.py`（本物の Google・鍵には触りません）、`qmltestrunner-qt6 -input tests/tst_setup.qml`

## 許諾
MIT。`thunderbird-addon/experiments/calendar/` は tb-web-ext-experiments の写しで **MPL-2.0**（[UPSTREAM.md](thunderbird-addon/experiments/calendar/UPSTREAM.md)）。

**English (short):** Plasma 6 widgets for Gmail (headers only), Google Tasks and iCalendar, through a small local helper. You enter your own OAuth client in the widget; it is kept in the Secret Service only. Early stage. The Japanese text is authoritative.
