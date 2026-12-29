defmodule HjosugiHub.Discussion do
  @moduledoc """
  Finds the comment thread that aggregator feeds write into an item's text.

  Lobsters entries end with the word "Comments", and Hacker News RSS entries
  with a block of URLs and counts. Neither describes the story, so the
  thread moves to its own fields and only the author's text is kept.
  """

  @patterns [
    # hnrss.org
    ~r/(?:Article URL: \S+\s+)?Comments URL: (?<url>https?:\/\/\S+)(?:\s+Points: \d+)?(?:\s+# Comments: (?<count>\d+))?\s*\z/,
    # Items cached by v0.3.10
    ~r/Comments \((?<count>\d+)\): (?<url>https?:\/\/\S+)\s*\z/,
    # Lobsters, where the link itself is in the <comments> element
    ~r/(?:\A|\s)Comments\z/
  ]

  @doc "Splits cleaned item text into `{text, thread_url, comment_count}`."
  def split(nil), do: {nil, nil, nil}

  def split(text) do
    Enum.find_value(@patterns, {text, nil, nil}, fn pattern ->
      if found = Regex.named_captures(pattern, text) do
        text = pattern |> Regex.replace(text, "") |> String.trim()
        {text, found["url"], count(found["count"])}
      end
    end)
  end

  defp count(missing) when missing in ["", nil], do: nil
  defp count(digits), do: String.to_integer(digits)
end
