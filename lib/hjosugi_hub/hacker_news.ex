defmodule HjosugiHub.HackerNews do
  @moduledoc """
  Hacker News stories from the Algolia search API.

  The front page RSS feed only holds what is on the front page at the moment it
  is fetched, so a daily run misses most popular stories, and the points it
  records stop at that moment. Asking for every recent story above a point
  threshold finds the ones between two runs and refreshes the points of stories
  that are already cached.

  Items get the same ids as the RSS feed's, so both update the same cache entry.
  """

  alias HjosugiHub.{Item, Store, Tagger, Util}

  @api_url "https://hn.algolia.com/api/v1/search_by_date"
  @max_hits 1000
  @fields "title,url,author,points,num_comments,created_at_i,story_text"
  @default_min_points 200
  # Points keep rising for a day or two, so look back over several daily runs.
  @default_window_hours 72

  @doc "Search URL for stories inside the feed's window and above its threshold."
  def request_url(feed, now \\ DateTime.utc_now()) do
    since = DateTime.to_unix(now) - Map.get(feed, :window_hours, @default_window_hours) * 3600
    min_points = Map.get(feed, :min_points, @default_min_points)

    query =
      URI.encode_query(
        tags: "story",
        hitsPerPage: @max_hits,
        attributesToRetrieve: @fields,
        attributesToHighlight: "",
        numericFilters: "points>=#{min_points},created_at_i>#{since}"
      )

    @api_url <> "?" <> query
  end

  def parse(body, feed, now \\ DateTime.utc_now()) do
    case Elixir.JSON.decode(body) do
      {:ok, %{"hits" => hits}} when is_list(hits) ->
        {:ok, hits |> Enum.map(&item(&1, feed, now)) |> Enum.reject(&is_nil/1)}

      {:ok, _other} ->
        {:error, ":unexpected_search_response"}

      {:error, reason} ->
        {:error, inspect(reason)}
    end
  end

  defp item(%{"objectID" => id, "title" => title} = hit, feed, now)
       when is_binary(id) and is_binary(title) do
    discussion_url = "https://news.ycombinator.com/item?id=#{id}"
    title = Util.clean_text(title)
    # Only text posts come with text; link posts are just a title and a URL.
    content = Util.clean_text(Map.get(hit, "story_text"))

    %Item{
      id: Util.stable_id(feed.id, discussion_url),
      source_id: feed.id,
      source_name: feed.name,
      source_kind: Map.get(feed, :kind, "aggregator"),
      title: title,
      url: story_url(Map.get(hit, "url")) || discussion_url,
      author: Util.clean_text(Map.get(hit, "author")),
      image: "",
      summary: Util.summarize(content),
      content: Util.summarize(content, 1500),
      published_at: hit |> Map.get("created_at_i") |> published_at(now),
      collected_at: now,
      score: count(Map.get(hit, "points")),
      discussion_url: discussion_url,
      comments: count(Map.get(hit, "num_comments")),
      tags: Tagger.apply(title, content, [Map.get(feed, :tags, [])])
    }
  end

  defp item(_hit, _feed, _now), do: nil

  defp story_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host} when scheme in ["http", "https"] and is_binary(host) -> url
      _ -> nil
    end
  end

  defp story_url(_url), do: nil

  defp published_at(seconds, now) when is_integer(seconds) do
    case DateTime.from_unix(seconds) do
      {:ok, datetime} -> Store.clamp_published_at(datetime, now)
      _ -> now
    end
  end

  defp published_at(_seconds, now), do: now

  defp count(value) when is_integer(value) and value >= 0, do: value
  defp count(_value), do: nil
end
