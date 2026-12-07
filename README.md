# メール・ToDo・予定のウィジェット（KDE Plasma 6）

| ウィジェット | 見えるもの |
|---|---|
| メール | Gmail の受信トレイやラベル（差出人・件名・日時だけ。**本文は読みません**）。押すとブラウザの Gmail で開きます。最小は「未読の件数と最新の 1 通」 |
| ToDo | Google ToDo。押すと完了、＋で追加（**消す操作はありません**）。最小は「次の 1 件と期限」 |
| 予定 | Google カレンダー（読むだけ）。iCalendar（ICS）のアドレスも登録できます |

[koma（コマ）](https://github.com/nagata1634/koma) のマス目にも、普通のデスクトップにも置けます。**個人の道具で、試作です。** ほかの環境ではまだ試していません。

## 入れ方
```sh
bash package/contents/install-bridge.sh            # 中継（~/.local/bin と systemd --user。管理者の権限は不要）
kpackagetool6 -t Plasma/Applet -i package          # メール
kpackagetool6 -t Plasma/Applet -i task-package     # ToDo
kpackagetool6 -t Plasma/Applet -i calendar-package # 予定
```
要るもの: Python 3、`secret-tool`（libsecret）。予定のウィジェットを使うなら `python3-dateutil` も。

Gmail・Google ToDo・Google カレンダーは中継が直接読みます（Gmail 専用です。ほかのメールには対応していません）。

前の版で裏の Thunderbird を入れていた場合は、`install-bridge.sh` を実行し直すと、その仕組み（`thunderbird-bg.service`・`mailwidget-open-app`・`thunderbird-widget.desktop`・KWin の規則 `mailwidget-thunderbird-main`）を片付けます。Thunderbird 本体とプロファイルは消しません。

## Google につなぐ
ウィジェットを置くと、鍵が無いときだけ手順と入力欄が出ます。**自分の** Google Cloud で作った「デスクトップ アプリ」のクライアント ID とシークレットを入れて、「確認して始める」を押します。

- 鍵と許可は Secret Service（KWallet など）にだけ保存します。Google が受け付け、実際に読めたときだけです
- 値は命令行・記録・設定ファイルに出しません
- ウィジェットと中継は、この PC の中（127.0.0.1）で合言葉つきで話します
- メールは `gmail.modify`（既読にするためだけ。本文を読む・消す処理はありません）と `userinfo.profile`（丸いアイコンに自分の写真を出すため）、ToDo は `tasks`、カレンダーは `calendar.readonly` の許可を求めます
- 丸いアイコンは自分の Google の写真です。写真の許可が無い前の鍵では Google の G を出します（設定の「許可する」で足せます）。写真も G も中継が取ってきて `~/.cache/mailbridge/` に置きます（G のロゴはこのリポジトリには入っていません）
- 公開していないプロジェクト（テスト中）だと、許可が 7 日で切れることがあります

## 試験
`python3 tests/test_setup.py`・`python3 tests/test_bridge.py`・`python3 tests/test_notify.py`・`python3 tests/test_alarm.py`・`python3 tests/test_notify_choice.py`・`python3 tests/test_calendar.py`・`bash tests/test_install.sh`（本物の Google・鍵・設定には触りません）、`qmltestrunner-qt6 -input tests/tst_setup.qml`

## 許諾
MIT。

**English (short):** Plasma 6 widgets for Gmail (headers only; opens Gmail in the browser), Google Tasks and Google Calendar, through a small local helper. Gmail only, no Thunderbird. You enter your own OAuth client in the widget; it is kept in the Secret Service only. Early stage. The Japanese text is authoritative.
