defmodule HjosugiHub.DigestArchive do
  @moduledoc """
  Finished weekly digests, one JSON file per ISO week.

  The item cache only reaches back a few weeks, so a week is written to the
  archive once it has settled and is served from there afterwards. In the deploy
  workflow the directory is a checkout of the `digest-archive` branch.
  """

  alias HjosugiHub.{Digest, Store}

  # Votes keep coming in for a few days after a week has ended.
  @settle_days 3
  # Weeks further back may have lost items from the cache already.
  @recent_weeks 2

  @file_name ~r/\A\d{4}-W\d{2}\.json\z/

  @doc "Archived weeks, most recent first. Without a directory there are none."
  def read(nil), do: []

  def read(dir) do
    case File.ls(dir) do
      {:ok, names} ->
        names
        |> Enum.filter(&Regex.match?(@file_name, &1))
        |> Enum.sort(:desc)
        |> Enum.map(&(dir |> Path.join(&1) |> File.read!() |> decode()))

      {:error, _reason} ->
        []
    end
  end

  @doc """
  Archived weeks plus finished ones that are still settling, most recent first.
  """
  def weeks(dir, public_items, now, interest_tags) do
    archived = read(dir)
    archived_ids = MapSet.new(archived, & &1.id)

    settling =
      for monday <- finished_mondays(now),
          week = Digest.week(public_items, monday, interest_tags),
          week.items != [] and not MapSet.member?(archived_ids, week.id),
          do: week

    Enum.sort_by(settling ++ archived, & &1.id, :desc)
  end

  @doc "Writes settled weeks that are not archived yet and returns their ids."
  def freeze(dir, public_items, now, interest_tags) do
    today = DateTime.to_date(now)

    for monday <- finished_mondays(now),
        Date.diff(today, monday) >= 7 + @settle_days,
        path = Path.join(dir, Digest.week_id(monday) <> ".json"),
        not File.exists?(path),
        week = Digest.week(public_items, monday, interest_tags),
        week.items != [] do
      Store.write_json(path, week)
      week.id
    end
  end

  defp finished_mondays(now) do
    this_monday = now |> DateTime.to_date() |> Date.beginning_of_week()
    for n <- 1..@recent_weeks, do: Date.add(this_monday, -7 * n)
  end

  defp decode(json) do
    week = JSON.decode!(json)

    %{
      id: Map.fetch!(week, "id"),
      start_date: week |> Map.fetch!("start_date") |> Date.from_iso8601!(),
      end_date: week |> Map.fetch!("end_date") |> Date.from_iso8601!(),
      items: week |> Map.fetch!("items") |> Enum.map(&entry/1)
    }
  end

  # Empty values are left out of the JSON.
  defp entry(item) do
    %{
      rank: Map.fetch!(item, "rank"),
      title: Map.fetch!(item, "title"),
      url: Map.get(item, "url", ""),
      summary: Map.get(item, "summary", ""),
      source_name: Map.get(item, "source_name", ""),
      item_date: Map.fetch!(item, "item_date"),
      score: Map.get(item, "score"),
      score_source: Map.get(item, "score_source"),
      tags: Map.get(item, "tags", []),
      topics: Map.get(item, "topics", []),
      other_feeds: Map.get(item, "other_feeds", []),
      discussions:
        for thread <- Map.get(item, "discussions", []) do
          %{
            source_name: Map.fetch!(thread, "source_name"),
            url: Map.fetch!(thread, "url"),
            comments: Map.get(thread, "comments")
          }
        end
    }
  end
end
