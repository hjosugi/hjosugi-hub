defmodule HjosugiHub.RendererTest do
  use ExUnit.Case, async: true

  alias HjosugiHub.{Digest, Item, Renderer, Store}

  test "export writes radar pages, OPML, and weighted public data" do
    out_dir =
      Path.join(System.tmp_dir!(), "hjosugi-hub-renderer-#{System.unique_integer([:positive])}")

    collected_at = DateTime.utc_now() |> DateTime.truncate(:second)
    published_at = DateTime.add(collected_at, -3600, :second)

    site = %{
      handle: "test-hub",
      display_name: "Test Hub",
      headline: "A test site",
      location: "Tokyo, Japan",
      about: "Testing the static export.",
      links: [],
      projects: [],
      skills: []
    }

    feeds = [
      %{
        id: "hacker-news",
        name: "Hacker & News",
        url: "https://example.com/hn.xml",
        kind: "aggregator",
        enabled: true,
        tags: []
      },
      %{
        id: "private-feed",
        name: "Private Feed",
        url: "https://example.com/private.xml",
        kind: "newsletter",
        enabled: true,
        public: false,
        tags: []
      },
      %{
        id: "disabled",
        name: "Disabled Feed",
        url: "https://example.com/disabled.xml",
        kind: "official",
        enabled: false,
        tags: []
      }
    ]

    items = [
      %Item{
        id: "item-1",
        source_id: "hacker-news",
        source_name: "Hacker News",
        source_kind: "aggregator",
        title: "An interesting link",
        url: "https://example.com/item",
        summary: "A summary",
        content: "Long searchable body content",
        published_at: published_at,
        collected_at: collected_at,
        tags: ["elixir"]
      },
      %Item{
        id: "item-private",
        source_id: "private-feed",
        source_name: "Private Feed",
        source_kind: "newsletter",
        title: "Private source link",
        url: "https://example.com/private",
        summary: "Should not be exported",
        published_at: published_at,
        collected_at: collected_at,
        tags: []
      },
      %Item{
        id: "item-disabled",
        source_id: "disabled",
        source_name: "Disabled Feed",
        source_kind: "official",
        title: "Disabled source link",
        url: "https://example.com/disabled",
        summary: "Should not be exported",
        published_at: published_at,
        collected_at: collected_at,
        tags: []
      },
      %Item{
        id: "item-deleted",
        source_id: "deleted-feed",
        source_name: "Deleted Feed",
        source_kind: "official",
        title: "Deleted source link",
        url: "https://example.com/deleted",
        summary: "Should not be exported",
        published_at: published_at,
        collected_at: collected_at,
        tags: []
      }
    ]

    try do
      legacy_data_dir = Path.join(out_dir, "data")
      File.mkdir_p!(legacy_data_dir)
      File.write!(Path.join(legacy_data_dir, "items.json"), "[]")

      collection_report = %{
        status: "warning",
        started_at: ~U[2026-06-20 13:00:00Z],
        finished_at: ~U[2026-06-20 13:01:00Z],
        fresh_items: 0,
        successful_sources: 1,
        failed_sources: 1,
        stale_sources: 1,
        warnings: [
          %{
            code: "feed_failures",
            count: 1,
            source_ids: ["hacker-news"],
            message: "1 feed(s) failed during collection."
          }
        ]
      }

      assert :ok =
               Renderer.export(site, feeds, items, out_dir, "https://example.com/hub/",
                 collection_report: collection_report,
                 feed_state: %{
                   "hacker-news" => %{
                     last_status: "error",
                     consecutive_failures: 7
                   }
                 }
               )

      assert File.exists?(Path.join(out_dir, "index.html"))
      assert File.exists?(Path.join(out_dir, "radar/index.html"))
      assert File.exists?(Path.join(out_dir, "popular/index.html"))
      assert File.exists?(Path.join(out_dir, "digest/index.html"))
      assert File.exists?(Path.join(out_dir, "friends/index.html"))
      assert File.exists?(Path.join(out_dir, "404.html"))
      assert File.exists?(Path.join(out_dir, "feeds.opml"))
      assert File.exists?(Path.join(out_dir, "radar.xml"))
      assert File.exists?(Path.join(out_dir, "feed.json"))
      assert File.exists?(Path.join(out_dir, "static/og-image.svg"))
      refute File.exists?(legacy_data_dir)

      index = File.read!(Path.join(out_dir, "index.html"))
      not_found = File.read!(Path.join(out_dir, "404.html"))
      radar = File.read!(Path.join(out_dir, "radar/index.html"))
      popular = File.read!(Path.join(out_dir, "popular/index.html"))
      digest = File.read!(Path.join(out_dir, "digest/index.html"))
      friends = File.read!(Path.join(out_dir, "friends/index.html"))
      items_json = File.read!(Path.join(out_dir, "radar-data/items.json"))
      recent_json = File.read!(Path.join(out_dir, "radar-data/items-recent.json"))
      archive_json = File.read!(Path.join(out_dir, "radar-data/items-archive.json"))
      feeds_json = File.read!(Path.join(out_dir, "radar-data/feeds.json"))
      health_json = File.read!(Path.join(out_dir, "health.json"))
      opml = File.read!(Path.join(out_dir, "feeds.opml"))
      atom = File.read!(Path.join(out_dir, "radar.xml"))
      json_feed = File.read!(Path.join(out_dir, "feed.json"))
      og_image = File.read!(Path.join(out_dir, "static/og-image.svg"))
      sitemap = File.read!(Path.join(out_dir, "sitemap.xml"))
      pages = [index, radar, popular, digest, friends, not_found]

      assert radar =~ ~s(data-category="all")
      assert popular =~ ~s(data-category="github")
      assert digest =~ "No ranked radar items in the last 7 days."
      assert not_found =~ "<title>404 - test-hub</title>"
      assert not_found =~ "No such file or directory."
      assert not_found =~ ~s(href="/hub/static/app.css?v=)
      assert not_found =~ ~s(href="/hub/">go home</a>)
      assert not_found =~ ~s(href="/hub/radar/">open radar</a>)
      assert radar =~ ~s(href="../feeds.opml")
      assert popular =~ ~s(href="../feeds.opml")
      assert digest =~ ~s(href="../feeds.opml")
      assert radar =~ ~s(<a href="../feeds.opml">1 feeds</a>)
      assert radar =~ ~s(<span data-total-count>1</span> indexed items)
      assert popular =~ ~s(<span data-total-count>0</span> github links)

      # Every page shares one layout; nav state, extra scripts, and the footer
      # note come from the page's metadata.
      assert radar =~ ~s(<a class="nav-link active" href="../radar/">radar/</a>)
      assert popular =~ ~s(<a class="nav-link active" href="../popular/">popular/</a>)
      refute index =~ "nav-link active"
      assert index =~ ~s(<a class="brand" href="./")
      assert radar =~ ~s(src="../static/radar.js?v=)
      refute friends =~ "radar.js"
      assert friends =~ "pixel mascots, hand-placed one dot at a time"
      assert length(String.split(index, "<main")) == 2
      assert Enum.all?(pages, &(&1 =~ ~s(<meta http-equiv="Content-Security-Policy")))
      assert Enum.all?(pages, &(&1 =~ "default-src &#39;self&#39;"))

      assert Enum.all?(
               pages,
               &(&1 =~
                   "img-src &#39;self&#39; https://github.com https://avatars.githubusercontent.com https://i.ytimg.com")
             )

      assert Enum.all?(
               pages,
               &(&1 =~ ~s(<meta name="referrer" content="strict-origin-when-cross-origin">))
             )

      assert Enum.all?(pages, &(&1 =~ ~s(<meta property="og:title" content=")))
      assert Enum.all?(pages, &(&1 =~ ~s(<meta property="og:description" content=")))
      assert Enum.all?(pages, &(&1 =~ ~s(<meta property="og:type" content="website">)))

      assert Enum.all?(
               pages,
               &(&1 =~
                   ~s(<meta property="og:image" content="https://example.com/hub/static/og-image.svg">))
             )

      assert Enum.all?(pages, &(&1 =~ ~s(<meta name="twitter:card" content="summary">)))

      assert Enum.all?(
               pages,
               &(&1 =~
                   ~s(<link rel="alternate" type="application/atom+xml" title="test-hub radar Atom feed" href="https://example.com/hub/radar.xml">))
             )

      assert Enum.all?(
               pages,
               &(&1 =~
                   ~s(<link rel="alternate" type="application/feed+json" title="test-hub radar JSON feed" href="https://example.com/hub/feed.json">))
             )

      assert index =~ ~s(<meta property="og:url" content="https://example.com/hub/">)
      assert radar =~ ~s(<meta property="og:url" content="https://example.com/hub/radar/">)
      assert popular =~ ~s(<meta property="og:url" content="https://example.com/hub/popular/">)
      assert digest =~ ~s(<meta property="og:url" content="https://example.com/hub/digest/">)
      assert friends =~ ~s(<meta property="og:url" content="https://example.com/hub/friends/">)
      assert not_found =~ ~s(<meta property="og:url" content="https://example.com/hub/404.html">)

      assert items_json =~ ~s("weight":1.3)
      assert items_json =~ "An interesting link"
      assert recent_json =~ "An interesting link"
      refute recent_json =~ "Long searchable body content"
      assert archive_json =~ "Long searchable body content"
      refute items_json =~ "Private source link"
      refute items_json =~ "Disabled source link"
      refute items_json =~ "Deleted source link"
      assert feeds_json =~ "Hacker & News"
      refute feeds_json =~ "Private Feed"
      refute feeds_json =~ "Disabled Feed"
      health = JSON.decode!(health_json)
      assert health["status"] == "warning"
      assert health["collection_status"] == "warning"
      assert health["generated_at"] =~ ~r/T.*Z$/
      assert health["generated_text"] =~ "UTC"
      assert health["fresh_items"] == 0
      assert health["failed_sources"] == 1
      assert health["failing_sources"] == 1
      assert health["stale_sources"] == 1
      assert health["successful_sources"] == 1
      assert health["collection_started_at"] == "2026-06-20T13:00:00Z"
      assert health["collection_finished_at"] == "2026-06-20T13:01:00Z"
      assert [%{"code" => "feed_failures", "count" => 1} = warning] = health["warnings"]
      refute Map.has_key?(warning, "source_ids")
      assert opml =~ ~s(<opml version="2.0">)
      assert opml =~ ~s(<title>test-hub feeds</title>)
      assert opml =~ ~s(text="Hacker &amp; News")
      assert opml =~ ~s(title="Hacker &amp; News")
      assert opml =~ ~s(type="rss")
      assert opml =~ ~s(xmlUrl="https://example.com/hn.xml")
      assert opml =~ ~s(category="aggregator")
      assert opml =~ ~s(kind="aggregator")
      refute opml =~ "Private Feed"
      refute opml =~ "private.xml"
      refute opml =~ "Disabled Feed"
      refute opml =~ "disabled.xml"
      assert {_xml, []} = :xmerl_scan.string(String.to_charlist(atom))
      assert atom =~ ~s(<feed xmlns="http://www.w3.org/2005/Atom">)
      assert atom =~ ~s(<title>test-hub radar</title>)

      assert atom =~
               ~s(<subtitle>Search collected technical reading items from test-hub.</subtitle>)

      assert atom =~ ~s(<id>https://example.com/hub/radar/</id>)

      assert atom =~
               ~s(<link rel="self" type="application/atom+xml" href="https://example.com/hub/radar.xml"/>)

      assert atom =~ ~s(<title>An interesting link</title>)
      assert atom =~ ~s(<link rel="alternate" type="text/html" href="https://example.com/item"/>)
      assert atom =~ ~s(<summary type="text">A summary</summary>)
      assert atom =~ ~s(<category term="elixir"/>)
      refute atom =~ "Private source link"
      refute atom =~ "Disabled source link"

      decoded_feed = JSON.decode!(json_feed)
      assert decoded_feed["version"] == "https://jsonfeed.org/version/1.1"
      assert decoded_feed["title"] == "test-hub radar"
      assert decoded_feed["home_page_url"] == "https://example.com/hub/radar/"
      assert decoded_feed["feed_url"] == "https://example.com/hub/feed.json"
      assert decoded_feed["icon"] == "https://example.com/hub/static/og-image.svg"
      assert [feed_item] = decoded_feed["items"]
      assert feed_item["title"] == "An interesting link"
      assert feed_item["url"] == "https://example.com/item"
      assert feed_item["summary"] == "A summary"
      assert feed_item["content_text"] == "A summary"
      assert feed_item["date_published"] == DateTime.to_iso8601(published_at)
      assert feed_item["tags"] == ["elixir"]
      refute json_feed =~ "Private source link"
      refute json_feed =~ "Disabled source link"
      assert og_image =~ ~s(width="1200" height="630")
      assert og_image =~ "test-hub"
      assert sitemap =~ "https://example.com/hub/radar/"
      assert sitemap =~ "https://example.com/hub/popular/"
      assert sitemap =~ "https://example.com/hub/digest/"
      assert sitemap =~ "https://example.com/hub/friends/"
    after
      File.rm_rf(out_dir)
    end
  end

  test "export writes digest page with votes, topics, and other feeds" do
    out_dir =
      Path.join(System.tmp_dir!(), "hjosugi-hub-renderer-#{System.unique_integer([:positive])}")

    site = %{
      handle: "test-hub",
      display_name: "Test Hub",
      headline: "A test site",
      location: "Tokyo, Japan",
      about: "Testing the static export.",
      links: [],
      projects: [],
      skills: [],
      interest_tags: ["database"]
    }

    feeds = [
      %{
        id: "hacker-news",
        name: "Hacker News",
        url: "https://example.com/hn.xml",
        kind: "aggregator",
        enabled: true,
        tags: []
      },
      %{
        id: "boosted",
        name: "Boosted Feed",
        url: "https://example.com/boosted.xml",
        kind: "newsletter",
        weight: 2.0,
        enabled: true,
        tags: []
      }
    ]

    now = DateTime.utc_now() |> DateTime.truncate(:second)

    items = [
      %{
        digest_item(
          "popular",
          "hacker-news",
          "Popular <story>",
          500,
          DateTime.add(now, -60, :second)
        )
        | discussion_url: "https://news.example.com/popular",
          comments: 12
      },
      digest_item(
        "average",
        "hacker-news",
        "Average story",
        50,
        DateTime.add(now, -120, :second)
      ),
      digest_item("low", "hacker-news", "Low story", 10, DateTime.add(now, -300, :second)),
      %{
        digest_item("popular", "boosted", "Same link", nil, DateTime.add(now, -360, :second))
        | id: "popular-copy",
          tags: ["digest"]
      },
      digest_item(
        "topic",
        "boosted",
        "PostgreSQL on topic",
        nil,
        DateTime.add(now, -400, :second)
      ),
      digest_item("no-signal", "boosted", "No signal", nil, DateTime.add(now, -420, :second)),
      digest_item(
        "too-old",
        "hacker-news",
        "Too old",
        200,
        DateTime.add(now, -29 * 24 * 60 * 60, :second)
      )
    ]

    try do
      assert :ok = Renderer.export(site, feeds, items, out_dir, "https://example.com/hub/")

      digest = File.read!(Path.join(out_dir, "digest/index.html"))

      assert digest =~ "<title>Weekly digest - test-hub</title>"
      assert digest =~ ~s(<a class="nav-link active" href="../digest/">digest/</a>)
      assert digest =~ "Ranked by votes within each feed"
      assert digest =~ "at most 4 items per aggregator and 2 per other feed"
      assert digest =~ "Last 7 days"
      assert digest =~ ~s(title="votes on Hacker News">▲ 500 pts</span>)

      assert digest =~
               ~s(<a href="https://news.example.com/popular" target="_blank" rel="noopener">12 comments on Hacker News</a>)

      assert digest =~ "also on: Boosted Feed"
      assert digest =~ "topics: database"

      # (5/6 + 0.3) * 1.3 for the shared top story, then 0.7 * 2.0 for the topic.
      assert_in_order(digest, [
        "Popular &lt;story&gt;",
        "PostgreSQL on topic",
        "Average story",
        "Low story"
      ])

      refute digest =~ "No signal"
      refute digest =~ "Too old"
    after
      File.rm_rf(out_dir)
    end
  end

  test "export gives every finished week its own page" do
    out_dir =
      Path.join(System.tmp_dir!(), "hjosugi-hub-renderer-#{System.unique_integer([:positive])}")

    digests = Path.join(out_dir, "archive")

    site = %{
      handle: "test-hub",
      display_name: "Test Hub",
      headline: "A test site",
      location: "Tokyo, Japan",
      about: "Testing the static export.",
      links: [],
      projects: [],
      skills: []
    }

    feeds = [%{id: "hacker-news", name: "Hacker News", url: "https://example.com/hn.xml"}]
    last_week = Date.utc_today() |> Date.beginning_of_week() |> Date.add(-7)
    last_week_id = Digest.week_id(last_week)
    at = DateTime.new!(last_week, ~T[12:00:00], "Etc/UTC")

    archived = %{
      id: "2020-W53",
      start_date: ~D[2020-12-28],
      end_date: ~D[2021-01-03],
      items: [%{rank: 1, title: "Archived <story>", item_date: "2020-12-30"}]
    }

    try do
      Store.write_json(Path.join(digests, "2020-W53.json"), archived)
      items = [digest_item("recent", "hacker-news", "Recent story", 50, at)]

      assert :ok =
               Renderer.export(site, feeds, items, out_dir, "https://example.com/hub",
                 digests: digests
               )

      index = File.read!(Path.join(out_dir, "digest/index.html"))
      old = File.read!(Path.join(out_dir, "digest/2020-W53/index.html"))
      recent = File.read!(Path.join(out_dir, "digest/#{last_week_id}/index.html"))
      sitemap = File.read!(Path.join(out_dir, "sitemap.xml"))

      assert_in_order(index, [~s(href="../digest/#{last_week_id}/"), ~s(../digest/2020-W53/)])
      assert index =~ "Dec 28, 2020 - Jan 3, 2021"

      assert old =~ "<title>Weekly digest 2020-W53 - test-hub</title>"
      assert old =~ "Archived &lt;story&gt;"
      assert old =~ ~s(href="../../static/app.css?v=)
      assert old =~ ~s(<a class="nav-link active" href="../../digest/">digest/</a>)
      assert old =~ ~s(<a href="../../digest/#{last_week_id}/" rel="next">)
      refute old =~ ~s(rel="prev")

      assert recent =~ "Recent story"
      assert recent =~ ~s(<a href="../../digest/2020-W53/" rel="prev">)
      refute recent =~ ~s(rel="next")

      assert sitemap =~ "<loc>https://example.com/hub/digest/2020-W53/</loc>"
      assert sitemap =~ "<loc>https://example.com/hub/digest/#{last_week_id}/</loc>"
    after
      File.rm_rf(out_dir)
    end
  end

  test "export without base URL keeps feed discovery relative and omits absolute social URLs" do
    out_dir =
      Path.join(System.tmp_dir!(), "hjosugi-hub-renderer-#{System.unique_integer([:positive])}")

    site = %{
      handle: "test-hub",
      display_name: "Test Hub",
      headline: "A test site",
      location: "Tokyo, Japan",
      about: "Testing the static export.",
      links: [],
      projects: [],
      skills: []
    }

    try do
      assert :ok = Renderer.export(site, [], [], out_dir, "")

      index = File.read!(Path.join(out_dir, "index.html"))
      radar = File.read!(Path.join(out_dir, "radar/index.html"))
      digest = File.read!(Path.join(out_dir, "digest/index.html"))
      atom = File.read!(Path.join(out_dir, "radar.xml"))
      decoded_feed = JSON.decode!(File.read!(Path.join(out_dir, "feed.json")))

      assert index =~
               ~s(<link rel="alternate" type="application/atom+xml" title="test-hub radar Atom feed" href="radar.xml">)

      assert radar =~
               ~s(<link rel="alternate" type="application/atom+xml" title="test-hub radar Atom feed" href="../radar.xml">)

      assert digest =~
               ~s(<link rel="alternate" type="application/atom+xml" title="test-hub radar Atom feed" href="../radar.xml">)

      assert index =~ ~s(<meta property="og:title" content="test-hub - A test site">)
      refute index =~ ~s(property="og:url")
      refute index =~ ~s(property="og:image")
      refute index =~ ~s(name="twitter:image")
      refute index =~ ~s(rel="canonical")
      assert atom =~ ~s(<id>urn:hjosugi-hub:feed:)
      refute atom =~ ~s(rel="self")
      assert decoded_feed["items"] == []
      refute Map.has_key?(decoded_feed, "feed_url")
      refute Map.has_key?(decoded_feed, "home_page_url")
      refute Map.has_key?(decoded_feed, "icon")
    after
      File.rm_rf(out_dir)
    end
  end

  defp digest_item(id, source_id, title, score, published_at) do
    %Item{
      id: id,
      source_id: source_id,
      source_name: source_id,
      source_kind: "aggregator",
      title: title,
      url: "https://example.com/#{id}",
      summary: "#{title} summary",
      published_at: published_at,
      collected_at: published_at,
      score: score,
      tags: ["digest"]
    }
  end

  defp assert_in_order(content, labels) do
    positions =
      Enum.map(labels, fn label ->
        {position, _length} = :binary.match(content, label)
        position
      end)

    assert positions == Enum.sort(positions)
  end
end
