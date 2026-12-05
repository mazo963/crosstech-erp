# 共同作業のルール（crosstech-erp）

2人以上でこのシステムを作るときの、作業の進め方です。Claude Code を使う場合も同じルールに従います（Claude Code は `CLAUDE.md` を最初に読みます。このファイルもあわせて読ませてください）。

## 1. 基本の流れ

1. **作業は GitHub の Issue から始める。** やることを Issue にして、担当者（Assignees）を自分にする。ほかの人が担当している Issue には手を出さない。
2. **最新の main からブランチを作る。**
   ```bash
   git switch main
   git pull origin main
   git switch -c feature/外注費の一覧
   ```
   ブランチ名は `feature/…`（機能）、`fix/…`（不具合）、`docs/…`（書類だけ）。日本語でもよい。
3. **小さく区切ってコミットする。** 1つのコミットに1つの変更。メッセージは日本語で、何をなぜ変えたかを書く。
4. **プルリクエスト（PR）を作る。** ひな形（`.github/pull_request_template.md`）の項目を埋める。Issue 番号を書く（例: `Closes #12`）。
5. **CI（自動テスト）が合格し、もう1人が確認してから、main に取り込む（マージ）。** 自分の PR を自分だけで取り込まない。
6. 取り込んだら、ブランチは消してよい。次の作業は、また最新の main から始める。

## 2. 変更ごとに守ること（`CLAUDE.md` §3 の要約）

- **金額の計算と整合性チェックは DB（SQL関数・トリガー）で行う。** 画面で計算して保存しない。
- **帳票・納品・請求・入金は削除しない。** 取消で残す。
- **秘密情報をコミットしない。** Supabase の service_role キー、Anthropic の APIキー、受注GASのURL、パスワード。チャット・メール・Issue・PR にも書かない（Supabase と GitHub の secret にだけ保存する）。
- **スキーマや機能を変えたら、`docs/システム概要書.md`（変更履歴）と、関係する書類（仕様書・操作マニュアル）を同じ PR で更新する。** 電子帳簿保存法の備付け書類のため。
- 1ファイルは目安300行以内。

## 3. DB を変えるとき（マイグレーション）

DB の変更は、2人が同時に進めると、適用の順番がずれたり、同じ番号のファイルができたりする。

- **DB を変える作業は、一度に1人だけ。** Issue に `DB変更` のラベルを付け、担当中の人がいる間は、ほかの人は DB を変えない。
- **新しいファイルを追加する。** 既存のマイグレーションは書き換えない（本番に適用した後は特に）。
- **ファイル名は `YYYYMMDD` + 連番6桁。** 作る直前に `git pull origin main` し、`supabase/migrations/` の最後の番号の次にする（例: `20261205000019_item_costs.sql` の次は `…000020_…`）。
- **ビューに列を足すときの注意:** `select x.*` のビューは、作った後に元のテーブルへ足した列を含まない。列を足したら関係するビューを作り直す（`scripts/test_views.sql` が検出する）。
- **テストを足す。** `scripts/test_*.sql` を追加し、`scripts/ci_db_tests.sh` と `CLAUDE.md` §5 に登録する。

## 4. 動かして確かめる

- **DB の業務シナリオテスト**（PostgreSQL があれば）: `CLAUDE.md` §5。`scripts/ci_db_tests.sh` でまとめて流せる。
- **単体テスト**: `node --experimental-strip-types --test supabase/functions/*/*.test.ts web/src/lib/*.test.ts`
- **画面**: `web/` で `npm ci` → `npm run build`（型チェックつき）。実際に動かすときは、Docker でローカルの Supabase を起動する（`README.md`「ローカルで動かして確認する」）。
- **CI**: PR を作ると、GitHub Actions が上の3つ（DB・単体テストとビルド・ローカルの実 Supabase）を自動で実行する。3つとも合格するまで取り込まない。

## 5. 本番（Supabase のクラウド）

- 本番の Supabase プロジェクトは1つ。**本番への適用（`supabase db push`、Edge Function のデプロイ、secret の設定）は、本番の管理担当だけが行う。** 手順は `README.md`。
- 本番に適用するのは、main に取り込まれた内容だけ。
- 開発と確認は、各自のパソコンのローカルの Supabase で行う。本番のデータで試さない。

## 6. 決めたことの記録

- 業務上の決定（運用・規程・税理士とのやり取りの結果）は、`CLAUDE.md` の §2（決定事項）・§7（未決事項）と、ハブ（claude.ai Project「社内運用管理システム」）の意思決定ログに残す。
- 決まっていないことを、コードや書類で勝手に決めない。Issue に `未決事項` のラベルを付けて相談する。

## 7. GitHub の設定（管理者が1回だけ行う）

### 7.1 パートナーを招待する
リポジトリの **Settings → Collaborators → Add people** で、パートナーの GitHub アカウントを招待する（権限は Write）。

### 7.2 main を保護する（ブランチ保護）
**Settings → Branches → Add branch ruleset**（または Add classic branch protection rule）で、対象を `main` にして、次をオンにする。
- Require a pull request before merging（PR を必須にする）
  - Required approvals: **1**（もう1人の確認を必須にする）
- Require status checks to pass（CI の合格を必須にする）。次の3つを選ぶ:
  - `DB（マイグレーションと業務シナリオテスト）`
  - `単体テストと画面のビルド`
  - `実Supabase（ローカル起動での動作確認）`
- Block force pushes（強制的な書き換えを禁止する）

※ ブランチ保護は、公開（public）リポジトリなら無料で使える。**非公開（private）にする場合は、GitHub の有料プラン（Pro 以上）が必要。**

### 7.3 ラベル
Issue のラベル（`残作業`・`未決事項`・`DB変更`・`税理士・MF確認`・`本番`）は作成済み。

### 7.4 Supabase
本番のプロジェクトを作ったら、Supabase の **Organization → Members** でパートナーを招待する。service_role キーは、本番の管理担当だけが扱う。
