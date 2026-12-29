defmodule HjosugiHub.Digest do
  @moduledoc """
  Weekly ranking behind the /digest/ page.

  Public items are grouped into 7-day windows counted back from the export
  time. An item needs at least one signal to be ranked:

    * votes, as its position among the voted items of the same feed and window,
      because raw points only compare within one feed
    * topics from the site's `:interest_tags`, ignoring the tags its feed puts
      on every item
    * other feeds that carried the same link

  The signals are added up and multiplied by the feed weight. Each window keeps
  the top items with a limit per feed, so one busy feed cannot fill it.
  """

  alias HjosugiHub.{PublicItem, Util}

  @week_count 4
  @items_per_week 10
  @window_seconds 7 * 24 * 60 * 60

  @aggregator_limit 4
  @feed_limit 2

  # An item without votes ranks as if it had an average number of them.
  @neutral_votes 0.5
  @topic_bonus 0.2
  @max_topics 2
  @feed_bonus 0.3
  @max_other_feeds 2

  @doc """
  Non-empty digest windows, most recent first.

  Options: `:interest_tags`, a list of tags, and `:feed_tags`, a map from feed
  id to the tags configured for that feed.
  """
  def sections(public_items, generated_at, opts \\ []) do
    interests = opts |> Keyword.get(:interest_tags, []) |> tag_set()

    feed_tags =
      opts |> Keyword.get(:feed_tags, %{}) |> Map.new(fn {id, t} -> {id, tag_set(t)} end)

    by_window = Enum.group_by(public_items, &window_index(&1, generated_at))

    for index <- 0..(@week_count - 1),
        ranked = by_window |> Map.get(index, []) |> rank(interests, feed_tags),
        ranked != [] do
      end_at = DateTime.add(generated_at, -index * @window_seconds, :second)
      start_at = DateTime.add(end_at, -@window_seconds, :second)

      %{
        index: index,
        label: label(index),
        period: "#{date(start_at)} - #{date(end_at)} UTC",
        items: ranked |> limit_feeds() |> Enum.take(@items_per_week) |> entries()
      }
    end
  end

  @doc "How many items one feed can have in a window, as `{aggregator, other}`."
  def feed_limits, do: {@aggregator_limit, @feed_limit}

  # Which window an item falls in; nil when it is in the future or too old.
  defp window_index(item, generated_at) do
    age = DateTime.diff(generated_at, Util.item_time(item), :second)

    if age >= 0 and age < @week_count * @window_seconds do
      div(age, @window_seconds)
    end
  end

  # Ties fall back to raw score, recency, then stable text keys so the order
  # never depends on the input order.
  defp rank(items, interests, feed_tags) do
    scores = scores_by_feed(items)

    items
    |> Enum.map(&signals(&1, scores, interests, feed_tags))
    |> Enum.filter(&(&1.votes || &1.topics != [] || &1.other_feeds != []))
    |> Enum.sort_by(fn %{item: item} = signals ->
      {
        -rank_score(signals),
        -(Map.get(item, :score) || 0),
        -DateTime.to_unix(Util.item_time(item)),
        String.downcase(PublicItem.title(item)),
        Util.trim(Map.get(item, :source_id)),
        Util.trim(Map.get(item, :id)),
        PublicItem.url(item)
      }
    end)
  end

  defp scores_by_feed(items) do
    for item <- items, source <- sources(item), is_number(source.score), reduce: %{} do
      scores -> Map.update(scores, source.source_id, [source.score], &[source.score | &1])
    end
  end

  defp signals(item, scores, interests, feed_tags) do
    sources = sources(item)

    %{
      item: item,
      votes: votes(sources, scores),
      topics: topics(item, sources, interests, feed_tags),
      other_feeds: other_feeds(item, sources)
    }
  end

  # The best standing among the feeds that carried the link, or nil when none
  # of them reports votes.
  defp votes(sources, scores) do
    sources
    |> Enum.filter(&is_number(&1.score))
    |> Enum.map(&percentile(&1.score, Map.fetch!(scores, &1.source_id)))
    |> Enum.max(fn -> nil end)
  end

  # Share of the feed's items below this one, counting ties as half, so a lone
  # voted item lands in the middle instead of at the top.
  defp percentile(score, scores) do
    below = Enum.count(scores, &(&1 < score))
    equal = Enum.count(scores, &(&1 == score))

    (below + equal / 2) / length(scores)
  end

  defp topics(item, sources, interests, feed_tags) do
    always_present =
      Enum.reduce(sources, MapSet.new(), fn source, acc ->
        MapSet.union(acc, Map.get(feed_tags, source.source_id, MapSet.new()))
      end)

    item
    |> PublicItem.tags()
    |> Enum.filter(&(MapSet.member?(interests, &1) and not MapSet.member?(always_present, &1)))
  end

  defp other_feeds(item, sources) do
    sources
    |> Enum.reject(&(&1.source_id == Map.get(item, :source_id)))
    |> Enum.uniq_by(& &1.source_id)
    |> Enum.map(&source_name/1)
  end

  defp rank_score(%{item: item} = signals) do
    votes = signals.votes || @neutral_votes
    topics = @topic_bonus * min(length(signals.topics), @max_topics)
    feeds = @feed_bonus * min(length(signals.other_feeds), @max_other_feeds)

    (votes + topics + feeds) * weight(item)
  end

  defp limit_feeds(ranked) do
    {kept, _counts} =
      Enum.flat_map_reduce(ranked, %{}, fn %{item: item} = signals, counts ->
        id = Map.get(item, :source_id)
        count = Map.get(counts, id, 0)

        if count < feed_limit(item) do
          {[signals], Map.put(counts, id, count + 1)}
        else
          {[], counts}
        end
      end)

    kept
  end

  defp feed_limit(%{source_kind: "aggregator"}), do: @aggregator_limit
  defp feed_limit(_item), do: @feed_limit

  defp entries(ranked) do
    for {%{item: item} = signals, rank} <- Enum.with_index(ranked, 1) do
      voted = item |> sources() |> Enum.filter(&is_number(&1.score))
      top_voted = Enum.max_by(voted, & &1.score, fn -> nil end)

      %{
        rank: rank,
        title: PublicItem.title(item),
        url: PublicItem.url(item),
        summary: PublicItem.summary(item),
        source_name: source_name(item),
        tags: PublicItem.tags(item),
        item_date: date(Util.item_time(item)),
        score: top_voted && top_voted.score,
        score_source: top_voted && source_name(top_voted),
        topics: signals.topics,
        other_feeds: signals.other_feeds,
        rank_score: rank_score(signals)
      }
    end
  end

  # Grouped items list every feed that carried the link, the item's own included.
  defp sources(item) do
    case Map.get(item, :sources) do
      [_ | _] = sources -> sources
      _ -> [Map.merge(%{source_id: nil, source_name: nil, score: nil}, item)]
    end
  end

  defp source_name(source) do
    case Util.trim(Map.get(source, :source_name)) do
      "" -> Util.trim(Map.get(source, :source_id))
      name -> name
    end
  end

  defp tag_set(tags), do: [tags] |> Util.merge_tags() |> MapSet.new()

  defp weight(%{weight: weight}) when is_number(weight), do: weight
  defp weight(_item), do: 1.0

  defp label(0), do: "Last 7 days"
  defp label(index), do: "#{index * 7 + 1}-#{(index + 1) * 7} days ago"

  defp date(datetime), do: Calendar.strftime(datetime, "%Y-%m-%d")
end
