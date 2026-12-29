<!-- i18n: language-switcher -->
[English](architecture.md) | [日本語](architecture.ja.md)

# Hjosugi Hub アーキテクチャ

Hjosugi Hubは静的サイトパイプラインです。Elixirはローカル開発時に実行され、GitHub Actionsはビルドを行います。展開されたサイトは`public/`以下のプレーンファイルです。

## データフロー

```text
config/feeds.exs
  -> HjosugiHub.Fetcher
  -> HjosugiHub.FeedParser
  -> HjosugiHub.Collector
  -> HjosugiHub.Store.merge_items
  -> radar-cache/items.term
  -> HjosugiHub.DigestArchive.freeze -> digest-archive/<週>.json
  -> HjosugiHub.Renderer
  -> public/
```

`mix hub.collect`はネットワーク収集フェーズを担当します。フィード定義を読み込み、有効なソースを並行して取得し、RSS/Atom/YouTube RSSを`HjosugiHub.Item`構造体にパースし、新しいアイテムと以前のキャッシュをマージし、`radar-cache/items.term`に書き込みます。

`mix hub.digest`は、終わってから3日以上たった週を順位付けし、週ごとに一度だけ`digest-archive/`へ書き込みます。

`mix hub.export`は静的エクスポートフェーズを担当します。`config/site.exs`、`config/feeds.exs`、ローカルキャッシュ、ダイジェストの保存先を読み込み、ポートフォリオ、レーダーページ、JSONペイロード、`health.json`、`robots.txt`、静的アセットを`public/`にレンダリングします。

## モジュールの責務

`HjosugiHub.Config`は、サイトとフィードの設定を読み込み、検証します。

`HjosugiHub.Fetcher`は条件付きフィードメタデータを用いたHTTPリクエストを行い、応答を情報源に合ったパーサーへ渡します。
`HjosugiHub.Fetcher.Behaviour`はテストや代替フェッチャーを明示的に管理します。

`HjosugiHub.FeedParser`はフィードXMLを正規化し、アイテム構造体に変換し、著者、カテゴリ、リンク、スコア、公開日時などのソースメタデータを抽出します。スコアとコメント欄のリンクを読むのはアグリゲーターだけです。
`HjosugiHub.XML`はOTPのSAXパーサーで要素の木を作ります。`:xmerl_scan`は、記事全文をエスケープ済みHTMLで載せるフィードに最大で1分近くかかりました。
`HjosugiHub.Discussion`は、アイテムの本文からコメント欄のリンクを取り出します。

`HjosugiHub.HackerNews`は、`api: "hacker-news"`を指定したフィードの検索APIリクエストを組み立て、JSONの応答をアイテム構造体に変換します。数日分をさかのぼって取得し、キャッシュ済みの記事の点数も更新します。

`HjosugiHub.Collector`は取得の並行性を調整し、フィードごとの結果をレポートに変換し、条件付きリクエストのためにフィードの状態を保持します。ETagなどを送るのは、キャッシュにアイテムが残っていて、前回も同じバージョンで解析した情報源だけです。そのため、更新後の最初の実行では全フィードを読み直します。

`HjosugiHub.Store`はキャッシュとJSONの境界線です。レガシーキャッシュエントリを安全に読み込み、アイテムを安定したIDでマージし、ソートして、フィードごとの`:max_items`を適用し、公開用JSONを書き出します。

`HjosugiHub.Renderer`はエクスポートの入口です。共通レイアウトの中にページテンプレートをレンダリングし、公開用レーダーJSON、CSP、アセットバージョン、`robots.txt`、`sitemap.xml`と一緒に書き出します。それ以外の出力の中身は、Rendererが呼び出す次の3つのモジュールが作ります。

- `HjosugiHub.Syndication`: Atomフィード、JSON Feed、購読元のOPML一覧
- `HjosugiHub.Digest`: 期間内のアイテムのランキング。フィード内での投票の順位、サイトの`:interest_tags`、同じリンクを載せたフィードの数で並べ、フィードごとに件数を制限する。`/digest/`には直近7日間を表示する
- `HjosugiHub.DigestArchive`: 終わったISO週をJSONファイルとして保存する。各週は`/digest/2026-W52/`のような固定ページを持ち、保存されるまではキャッシュから計算する
- `HjosugiHub.Health`: エクスポートと直近の収集結果をまとめた`health.json`

`HjosugiHub.PublicItem`は、フィードとダイジェストが共有する表示用のフォールバック(タイトル、要約、タグ)とコメント欄のリンクを持ちます。

`HjosugiHub.HTML`、`HjosugiHub.JSON`、`HjosugiHub.Util`、`HjosugiHub.Tagger`は、エスケープ、エンコード、テキストクリーンアップ、安定ID、日付、要約、タグ付けの純粋なヘルパーです。トピックのタグが付くのは、題名にキーワードがあるか、本文で繰り返し触れている場合だけです。

`HjosugiHub.Kofun`と`HjosugiHub.Dochicken`は、静的ページで使用されるインラインピクセルアートSVGを生成します。

`Mix.Tasks.Hub.Collect`、`Mix.Tasks.Hub.Digest`、`Mix.Tasks.Hub.Export`は、コレクター、ダイジェストの保存、レンダラーのCLIシェルです。`HjosugiHub.CLI`は共有オプションの解析を中央管理します。

## パブリック境界線

`public/`以下に書かれたすべては公開可能で、GitHub Pagesにデプロイされます。
これには`radar-data/items.json`、`radar-data/site.json`、`radar-data/feeds.json`、`health.json`、HTMLからリンクされたスクリーンショット、静的アセットが含まれます。
`config/site.exs`、`config/feeds.exs`、または生成されたキャッシュエントリに秘密情報やプライベートノート、トークン保護されたURLを置かないでください。

生成されたローカル状態はgitに含まれません：

- `radar-cache/items.term`: GitHub Actionsのキャッシュによって復元されるアイテムキャッシュ
- `radar-cache/feed-state.term`: フィードごとの条件付きリクエストメタデータ
- `radar-cache/collection-report.json`: 最新のコレクションレポート
- `digest-archive/`: `digest-archive`ブランチのチェックアウト
- `public/`: 最終的な静的エクスポートで、GitHub Pagesにアーティファクトとして渡される

## キャッシュのライフサイクル

デプロイワークフローでは、`actions/cache`が`radar-cache/items.term`をロール式の`hjosugi-hub-items-`リストアキーを使って復元します。
`mix hub.collect`は新しいフィードアイテムをその復元キャッシュとマージし、更新されたキャッシュと公開用JSONを書き出します。
キャッシュミスは有効です：エクスポートは現在のコレクション実行で取得可能なものであれば成功します。

`radar-cache/feed-state.term`は別のステップで復元します。キャッシュステップのパス一覧を変えると、それまでのキャッシュを参照できなくなるためです。ETagと連続失敗回数を次の実行へ引き継ぎます。

キャッシュは数週間分しかなく、GitHubに削除されることもあるため、終わった週のダイジェストはGitの独立したブランチ`digest-archive`に保存します。
buildジョブがブランチをチェックアウトして新しい週を追加し、`archive`ジョブがcommitします。`contents: write`を持つのはこのジョブだけで、プロジェクトのコードは実行しません。
週の内容を直すときは、ブランチ上のファイルを編集します。直近の2週はファイルを削除してもよく、次の実行で順位を付け直します。

静的エクスポートはGitHub Pagesから一切読まれません。
それは、チェックアウトされた設定、復元されたキャッシュ、保存済みのダイジェスト、現在のコレクション結果、テンプレート、リポジトリ内のアセットに基づいて決定的です。