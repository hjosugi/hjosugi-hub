defmodule HjosugiHub.DigestTest do
  use ExUnit.Case, async: true

  alias HjosugiHub.Digest

  @now ~U[2026-06-20 12:00:00Z]

  test "groups items into weekly windows ranked by votes within their feed" do
    items = [
      item("low", 10, 1),
      item("high", 900, 2),
      item("middle", 50, 1),
      item("last-week", 5, 8),
      item("future", 99, -1),
      item("too-old", 99, 28)
    ]

    assert [this_week, last_week] = Digest.sections(items, @now)

    assert this_week.label == "Last 7 days"
    assert this_week.period == "2026-06-13 - 2026-06-20 UTC"

    assert Enum.map(this_week.items, &{&1.rank, &1.title, &1.score}) ==
             [{1, "high", 900}, {2, "middle", 50}, {3, "low", 10}]

    assert last_week.index == 1
    assert last_week.label == "8-14 days ago"
    assert titles(last_week) == ["last-week"]
  end

  test "compares votes with the same feed only" do
    items = [
      item("big-low", 500, 1, source_id: "big"),
      item("big-high", 900, 1, source_id: "big"),
      item("small-low", 3, 1, source_id: "small"),
      item("small-high", 9, 1, source_id: "small")
    ]

    assert [%{items: [first, second | _rest]}] = Digest.sections(items, @now)
    assert Enum.sort([first.title, second.title]) == ["big-high", "small-high"]
    assert first.rank_score == second.rank_score
  end

  test "ranks unvoted items by followed topics and other feeds, and skips the rest" do
    items = [
      item("no-signal", nil, 1),
      item("topic", nil, 1, tags: ["database"]),
      item("shared", nil, 1,
        sources: [
          %{source_id: "feed", source_name: "Feed", score: nil},
          %{source_id: "other", source_name: "Other", score: nil}
        ]
      )
    ]

    assert [section] = Digest.sections(items, @now, interest_tags: ["Database"])
    assert titles(section) == ["shared", "topic"]
    assert Enum.map(section.items, & &1.other_feeds) == [["Other"], []]
    assert Enum.map(section.items, & &1.topics) == [[], ["database"]]
  end

  test "ignores topics that the feed puts on every item" do
    items = [item("tagged-by-feed", nil, 1, tags: ["database"])]
    opts = [interest_tags: ["database"], feed_tags: %{"feed" => ["database"]}]

    assert Digest.sections(items, @now, opts) == []
  end

  test "uses the votes of whichever feed reported them" do
    sources = [
      %{source_id: "blog", source_name: "Blog", score: nil},
      %{source_id: "feed", source_name: "Feed", score: 700}
    ]

    items = [
      item("low", 10, 1),
      item("shared", nil, 1, source_id: "blog", sources: sources)
    ]

    assert [section] = Digest.sections(items, @now)
    assert titles(section) == ["shared", "low"]
    assert %{score: 700, score_source: "Feed", other_feeds: ["Feed"]} = hd(section.items)
  end

  test "multiplies by the feed weight and limits items per feed" do
    aggregator = for n <- 1..6, do: item("agg-#{n}", n, 1)
    blog = for n <- 1..3, do: item("blog-#{n}", nil, n, blog_attrs())

    assert [section] = Digest.sections(aggregator ++ blog, @now, interest_tags: ["database"])
    assert titles(section) == ["blog-1", "blog-2", "agg-6", "agg-5", "agg-4", "agg-3"]
  end

  defp blog_attrs do
    [source_id: "blog", source_kind: "engineering", weight: 2.0, tags: ["database"]]
  end

  defp titles(section), do: Enum.map(section.items, & &1.title)

  defp item(title, score, days_ago, attrs \\ []) do
    at = DateTime.add(@now, -days_ago * 86_400, :second)

    Map.merge(
      %{
        id: title,
        source_id: "feed",
        source_name: "Feed",
        source_kind: "aggregator",
        title: title,
        url: "https://example.com/#{title}",
        summary: "summary",
        published_at: at,
        collected_at: at,
        score: score,
        tags: []
      },
      Map.new(attrs)
    )
  end
end
