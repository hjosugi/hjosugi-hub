defmodule HjosugiHub.PublicItem do
  @moduledoc """
  Display fields of the public item maps built by `HjosugiHub.Store.public_items/2`.

  The feeds and the digest show the same fields, so the fallbacks for missing
  values, the tag cleanup, and the comment thread links live here.
  """

  alias HjosugiHub.Util

  def title(item) do
    case Util.trim(Map.get(item, :title)) do
      "" -> "Untitled radar item"
      title -> title
    end
  end

  def url(item), do: Util.trim(Map.get(item, :url))

  @doc "Shortened summary, or an empty string when the source gave none."
  def summary(item) do
    Util.summarize(first_text([Map.get(item, :summary), Map.get(item, :content)]), 500)
  end

  def tags(item), do: Util.merge_tags(Map.get(item, :tags, []))

  @doc "Every feed that carried the item's link, its own feed first."
  def sources(item) do
    case Map.get(item, :sources) do
      [_ | _] = sources -> Enum.map(sources, &source/1)
      _ -> [source(item)]
    end
  end

  @doc "Names of the feeds that carried the link besides the item's own."
  def other_feeds(item) do
    item
    |> sources()
    |> Enum.uniq_by(& &1.source_id)
    |> Enum.reject(&(&1.source_id == Map.get(item, :source_id)))
    |> Enum.map(& &1.source_name)
  end

  @doc "Comment threads about the item, as maps with feed name, URL, and count."
  def discussions(item) do
    for %{discussion_url: url} = source <- sources(item), is_binary(url) and url != "" do
      %{source_name: source.source_name, url: url, comments: source.comments}
    end
  end

  def source_name(source) do
    first_text([Map.get(source, :source_name), Map.get(source, :source_id)])
  end

  defp source(source) do
    %{
      source_id: Map.get(source, :source_id),
      source_name: source_name(source),
      score: Map.get(source, :score),
      discussion_url: Map.get(source, :discussion_url),
      comments: Map.get(source, :comments)
    }
  end

  defp first_text(values), do: values |> Enum.map(&Util.trim/1) |> Enum.find("", &(&1 != ""))
end
