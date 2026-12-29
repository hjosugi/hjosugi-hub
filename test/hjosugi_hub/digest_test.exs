defmodule HjosugiHub.DigestTest do
  use ExUnit.Case, async: true

  alias HjosugiHub.Digest

  @now ~U[2026-06-20 12:00:00Z]

  test "ranks the last seven days by votes within their feed" do
    items = [
      item("low", 10, 1),
      item("high", 900, 2),
      item("middle", 50, 7),
      item("last-week", 5, 8),
      item("future", 99, -1)
    ]

    assert items |> last_7_days() |> Enum.map(&{&1.rank, &1.title, &1.score}) ==
             [{1, "high", 900}, {2, "middle", 50}, {3, "low", 10}]
  end

  test "a week runs from Monday to Sunday in UTC" do
    items = [
      item("sunday-before", 10, 0, published_at: ~U[2026-06-14 23:59:59Z]),
      item("monday", 10, 0, published_at: ~U[2026-06-15 00:00:00Z]),
      item("sunday", 20, 0, published_at: ~U[2026-06-21 23:59:59Z]),
      item("monday-after", 10, 0, published_at: ~U[2026-06-22 00:00:00Z])
    ]

    week = Digest.week(items, ~D[2026-06-15], [])

    assert %{id: "2026-W25", start_date: ~D[2026-06-15], end_date: ~D[2026-06-21]} = week
    assert titles(week.items) == ["sunday", "monday"]
  end

  test "names weeks by their ISO year" do
    assert Digest.week_id(~D[2026-12-28]) == "2026-W53"
    assert Digest.week_id(~D[2027-01-03]) == "2026-W53"
    assert Digest.week_id(~D[2027-01-04]) == "2027-W01"
  end

  test "compares votes with the same feed only" do
    items = [
      item("big-low", 500, 1, source_id: "big"),
      item("big-high", 900, 1, source_id: "big"),
      item("small-low", 3, 1, source_id: "small"),
      item("small-high", 9, 1, source_id: "small")
    ]

    assert items |> last_7_days() |> titles() == [
             "big-high",
             "small-high",
             "big-low",
             "small-low"
           ]
  end

  test "ranks unvoted items by followed topics and other feeds, and skips the rest" do
    items = [
      item("no-signal", nil, 1),
      # Tags can come from the feed, so they do not make a topic.
      item("tagged-by-feed", nil, 1, tags: ["database"]),
      item("PostgreSQL topic", nil, 1),
      item("shared", nil, 1, sources: [source("feed", nil), source("other", nil)])
    ]

    ranked = last_7_days(items, ["Database"])

    assert titles(ranked) == ["shared", "PostgreSQL topic"]
    assert Enum.map(ranked, & &1.other_feeds) == [["other"], []]
    assert Enum.map(ranked, & &1.topics) == [[], ["database"]]
  end

  test "uses the votes of whichever feed reported them" do
    sources = [source("blog", nil), source("feed", 700)]

    items = [
      item("low", 10, 1),
      item("shared", nil, 1, source_id: "blog", sources: sources)
    ]

    assert [first, %{title: "low"}] = last_7_days(items)
    assert %{title: "shared", score: 700, score_source: "feed", other_feeds: ["feed"]} = first
  end

  test "links comment threads instead of naming their feeds again" do
    thread = %{discussion_url: "https://news.example.com/1", comments: 12}

    sources = [
      source("feed", 5) |> Map.merge(thread),
      source("forum", nil) |> Map.put(:discussion_url, "https://forum.example.com/1"),
      source("blog", nil)
    ]

    assert [entry] = last_7_days([item("shared", 5, 1, sources: sources)])
    assert entry.other_feeds == ["blog"]

    assert entry.discussions == [
             %{source_name: "feed", url: "https://news.example.com/1", comments: 12},
             %{source_name: "forum", url: "https://forum.example.com/1", comments: nil}
           ]
  end

  test "multiplies by the feed weight and limits items per feed" do
    aggregator = for n <- 1..6, do: item("agg-#{n}", n, 1)
    blog_attrs = [source_id: "blog", source_kind: "engineering", weight: 2.0]
    blog = for n <- 1..3, do: item("Database #{n}", nil, n, blog_attrs)

    assert (aggregator ++ blog) |> last_7_days(["database"]) |> titles() ==
             ["Database 1", "Database 2", "agg-6", "agg-5", "agg-4", "agg-3"]
  end

  defp last_7_days(items, interest_tags \\ []), do: Digest.last_7_days(items, @now, interest_tags)

  defp titles(items), do: Enum.map(items, & &1.title)

  defp source(id, score), do: %{source_id: id, source_name: id, score: score}

  defp item(title, score, days_ago, attrs \\ []) do
    at = DateTime.add(@now, -days_ago * 86_400, :second)

    Map.merge(
      %{
        id: title,
        source_id: "feed",
        source_name: "feed",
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
