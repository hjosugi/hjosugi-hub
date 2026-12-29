defmodule HjosugiHub.HackerNewsTest do
  use ExUnit.Case, async: true

  alias HjosugiHub.{HackerNews, Item, Util}

  @now ~U[2026-06-20 12:00:00Z]
  @feed %{
    id: "hacker-news",
    name: "Hacker News",
    url: "https://hnrss.org/frontpage",
    api: "hacker-news",
    kind: "aggregator",
    tags: ["hacker-news"]
  }

  test "request_url asks for stories above the threshold inside the window" do
    feed = Map.merge(@feed, %{min_points: 150, window_hours: 24})
    uri = feed |> HackerNews.request_url(@now) |> URI.parse()
    query = URI.decode_query(uri.query)
    since = DateTime.to_unix(@now) - 24 * 3600

    assert uri.host == "hn.algolia.com"
    assert query["tags"] == "story"
    assert query["numericFilters"] == "points>=150,created_at_i>#{since}"
    assert query["attributesToRetrieve"] =~ "num_comments"
  end

  test "parses a link post with the id its RSS entry had" do
    body =
      body([
        hit(%{
          "url" => "https://example.com/postgres",
          "title" => "Faster PostgreSQL &amp; friends"
        })
      ])

    assert {:ok, [%Item{} = item]} = HackerNews.parse(body, @feed, @now)
    assert item.id == Util.stable_id("hacker-news", "https://news.ycombinator.com/item?id=101")
    assert item.title == "Faster PostgreSQL & friends"
    assert item.url == "https://example.com/postgres"
    assert item.author == "ada"
    assert item.score == 321
    assert item.published_at == ~U[2026-06-20 10:00:00Z]
    assert item.collected_at == @now
    assert item.discussion_url == "https://news.ycombinator.com/item?id=101"
    assert item.comments == 45
    assert item.summary == ""
    assert item.tags == ["database", "hacker-news"]
  end

  test "links text posts and unusable URLs to the discussion" do
    body =
      body([
        hit(%{"story_text" => "<p>What do you <i>use</i>?</p>"}),
        hit(%{"objectID" => "102", "url" => "javascript:alert(1)"})
      ])

    assert {:ok, [text_post, unsafe]} = HackerNews.parse(body, @feed, @now)
    assert text_post.url == "https://news.ycombinator.com/item?id=101"
    assert text_post.discussion_url == text_post.url
    assert text_post.summary == "What do you use ?"
    assert unsafe.url == "https://news.ycombinator.com/item?id=102"
  end

  test "skips incomplete hits and reports unexpected answers" do
    assert {:ok, []} = HackerNews.parse(body([%{"objectID" => "103"}]), @feed, @now)
    assert {:error, _reason} = HackerNews.parse(~s({"message":"rate limited"}), @feed, @now)
    assert {:error, _reason} = HackerNews.parse("<html>", @feed, @now)
  end

  defp body(hits), do: JSON.encode!(%{"hits" => hits})

  defp hit(attrs) do
    Map.merge(
      %{
        "objectID" => "101",
        "title" => "A story",
        "author" => "ada",
        "points" => 321,
        "num_comments" => 45,
        "created_at_i" => DateTime.to_unix(~U[2026-06-20 10:00:00Z])
      },
      attrs
    )
  end
end
