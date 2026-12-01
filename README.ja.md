# CapsTalk（キャップストーク）

**MacBook の `Caps Lock` キーを、バイブコーディング専用の「物理トランシーバー」に変える無料 Mac アプリ**

`Caps Lock` を押して話す（キーボードの緑ランプが点灯）→ 離す／もう一度押すと **100% ローカル AI（Apple Silicon）で文字起こしして自動送信（`Enter`）**。  
送信したくないときは **`Shift` を押すだけで入力欄に下書き出力（編集モード）**。

**完全無料・オープンソース・オフライン完結・API キー不要。**

[English README](README.md)

---

## 主な特徴

* **物理 Caps Lock LED 連動**: 話している間だけキーボードの緑ランプが点灯し、終わると自動で消灯します。
* **途中で途切れないローカル AI (`WhisperKit`)**: Apple Silicon の Neural Engine で高速に文字起こし。日英混在や開発用語も自然に変換します（ダウンロード不要の macOS 標準モードへの切替も可能）。
* **迷わない2キー操作**:
  * `Caps Lock` → 文字起こしして即送信
  * `Shift` → 送信せずに入力欄へ出力（`Shiftで編集`）
* **邪魔にならないフローティングピル**: 画面最下端に緑の波形と秒数だけを表示。チャット入力欄を一切隠しません。
* **あらゆるアプリで動作**: Antigravity、Cursor、Claude Code、ChatGPT、Slack、ターミナル、ブラウザなど。

## インストール

1. [GitHub Releases](https://github.com/cocon-app/CapsTalk/releases/latest) から `CapsTalk.dmg` をダウンロードして **Applications** へドラッグ＆ドロップ。
2. 初回起動ガイドに沿って **アクセシビリティ / 入力監視 / マイク** を許可。
3. 好きな入力欄にカーソルを置いて `Caps Lock` を押すだけ！

## ソースからビルド・公証 DMG 作成

```bash
# CapsTalk.app をビルド
./scripts/build_app.sh
open dist/CapsTalk.app

# Developer ID 署名 + Apple 公証済み DMG を作成
NOTARY_PROFILE="CapsTalkNotary" ./scripts/release_dmg.sh
```

## ライセンス

MIT
