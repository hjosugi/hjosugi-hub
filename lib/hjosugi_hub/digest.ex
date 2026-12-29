defmodule HjosugiHub.Digest do
  @moduledoc """
  Ranks the radar items of a period for the digest pages.

  An item needs at least one signal to be ranked:

    * votes, as its position among the voted items of the same feed and period,
      because raw points only compare within one feed
    * topics from the site's `:interest_tags` that its title or text is about
    * other feeds that carried the same link

  The signals are added up and multiplied by the feed weight. Each period keeps
  the top items with a limit per feed, so one busy feed cannot fill it.

  `HjosugiHub.DigestArchive` stores the sections of finished weeks.
  """

  alias HjosugiHub.{PublicItem, Tagger, Util}

  @items_per_section 10
  @day_seconds 24 * 60 * 60

  @aggregator_limit 4
  @feed_limit 2

  # An item without votes ranks as if it had an average number of them.
  @neutral_votes 0.5
  @topic_bonus 0.2
  @max_topics 2
  @feed_bonus 0.3
  @max_other_feeds 2

  @doc "The seven days before `now`."
  def last_7_days(public_items, now, interest_tags) do
    entries(public_items, DateTime.add(now, -7 * @day_seconds, :second), now, interest_tags)
  end

  @doc """
  The ISO week (Monday to Sunday, UTC) that starts on `monday`, as a map with
  its `:id`, first and last day, and ranked `:items`.
  """
  def week(public_items, %Date{} = monday, interest_tags) do
    start_at = DateTime.new!(monday, ~T[00:00:00], "Etc/UTC")
    end_at = DateTime.add(start_at, 7 * @day_seconds, :second)

    %{
      id: week_id(monday),
      start_date: monday,
      end_date: Date.add(monday, 6),
      items: entries(public_items, start_at, end_at, interest_tags)
    }
  end

  @doc ~S(Identifier of the ISO week a date falls in, such as "2026-W52".)
  def week_id(date) do
    {year, week} = date |> Date.to_erl() |> :calendar.iso_week_number()
    "#{year}-W#{week |> Integer.to_string() |> String.pad_leading(2, "0")}"
  end

  @doc "How many items one feed can have in a section, as `{aggregator, other}`."
  def feed_limits, do: {@aggregator_limit, @feed_limit}

  defp entries(public_items, start_at, end_at, interest_tags) do
    interests = [interest_tags] |> Util.merge_tags() |> MapSet.new()

    public_items
    |> Enum.filter(&in_period?(Util.item_time(&1), start_at, end_at))
    |> rank(interests)
    |> limit_feeds()
    |> Enum.take(@items_per_section)
    |> Enum.with_index(1)
    |> Enum.map(&entry/1)
  end

  defp in_period?(time, start_at, end_at) do
    DateTime.compare(time, start_at) != :lt and DateTime.compare(time, end_at) == :lt
  end

  # Ties fall back to raw score, recency, then stable text keys so the order
  # never depends on the input order.
  defp rank(items, interests) do
    scores = scores_by_feed(items)

    items
    |> Enum.map(&signals(&1, scores, interests))
    |> Enum.filter(&(&1.votes || &1.topics != [] || &1.other_feeds != []))
    |> Enum.sort_by(fn %{item: item} = signals ->
      {
        -rank_score(signals),
        -(signals.score || 0),
        -DateTime.to_unix(Util.item_time(item)),
        String.downcase(PublicItem.title(item)),
        Util.trim(Map.get(item, :source_id)),
        Util.trim(Map.get(item, :id)),
        PublicItem.url(item)
      }
    end)
  end

  defp scores_by_feed(items) do
    for item <- items, source <- voted_sources(item), reduce: %{} do
      scores -> Map.update(scores, source.source_id, [source.score], &[source.score | &1])
    end
  end

  # Votes count from the feed where the item stands best, which is not always
  # the feed it is listed under.
  defp signals(item, scores, interests) do
    best =
      item
      |> voted_sources()
      |> Enum.map(&{percentile(&1.score, Map.fetch!(scores, &1.source_id)), &1})
      |> Enum.max_by(&elem(&1, 0), fn -> {nil, %{score: nil, source_name: nil}} end)

    {votes, source} = best

    %{
      item: item,
      votes: votes,
      score: source.score,
      score_source: source.source_name,
      topics: topics(item, interests),
      other_feeds: PublicItem.other_feeds(item)
    }
  end

  defp voted_sources(item), do: item |> PublicItem.sources() |> Enum.filter(&is_number(&1.score))

  # Share of the feed's items below this one, counting ties as half, so a lone
  # voted item lands in the middle instead of at the top.
  defp percentile(score, scores) do
    below = Enum.count(scores, &(&1 < score))
    equal = Enum.count(scores, &(&1 == score))

    (below + equal / 2) / length(scores)
  end

  # Detected from the item itself: its `:tags` also hold the ones its feed puts
  # on every item, which say nothing about this one.
  defp topics(item, interests) do
    item
    |> Map.get(:title)
    |> Tagger.detect(Map.get(item, :content) || Map.get(item, :summary))
    |> Enum.filter(&MapSet.member?(interests, &1))
    |> Enum.sort()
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

  defp entry({%{item: item} = signals, rank}) do
    discussions = PublicItem.discussions(item)
    discussed_on = Enum.map(discussions, & &1.source_name)

    %{
      rank: rank,
      title: PublicItem.title(item),
      url: PublicItem.url(item),
      summary: PublicItem.summary(item),
      source_name: PublicItem.source_name(item),
      item_date: Calendar.strftime(Util.item_time(item), "%Y-%m-%d"),
      score: signals.score,
      score_source: signals.score_source,
      tags: PublicItem.tags(item),
      topics: signals.topics,
      # Feeds with a comment thread are already named by the link to it.
      other_feeds: signals.other_feeds -- discussed_on,
      discussions: discussions
    }
  end

  defp weight(%{weight: weight}) when is_number(weight), do: weight
  defp weight(_item), do: 1.0
end
