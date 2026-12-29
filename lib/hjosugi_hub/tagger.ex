defmodule HjosugiHub.Tagger do
  @moduledoc """
  Keyword-based topic tag inference for collected feed items.

  It merges configured seed tags with detected technical topics and returns a
  compact, normalized tag list for display and public data export.

  A topic is detected when the title names it, or when the opening of the text
  keeps coming back to it. A single mention is not enough: long articles touch
  on many topics that they are not about.
  """

  alias HjosugiHub.Util

  @rules [
    {"google-cloud", ["google cloud", "gcp", "bigquery", "cloud run", "spanner", "vertex ai"]},
    {"aws", ["amazon web services", "aws", "lambda", "dynamodb", "s3", "eks", "bedrock"]},
    {"azure", ["microsoft azure", "azure", "cosmos db", "aks"]},
    {"cloud",
     ["cloud infrastructure", "cloud computing", "serverless", "kubernetes", "container"]},
    {"distributed-systems",
     [
       "distributed system",
       "consensus",
       "replication",
       "partition",
       "raft",
       "paxos",
       "fault tolerance",
       "eventual consistency"
     ]},
    {"database",
     [
       "database",
       "postgresql",
       "mysql",
       "sqlite",
       "spanner",
       "dynamodb",
       "query engine"
     ]},
    {"data-engineering",
     [
       "data pipeline",
       "data engineering",
       "stream processing",
       "batch processing",
       "apache kafka",
       "apache flink",
       "spark",
       "warehouse",
       "lakehouse"
     ]},
    {"ai-ml",
     [
       "machine learning",
       "artificial intelligence",
       "llm",
       "large language model",
       "embedding",
       "inference",
       "transformer",
       "rag",
       "agent"
     ]},
    {"security",
     [
       "security",
       "vulnerability",
       "cve",
       "zero trust",
       "authentication",
       "authorization",
       "encryption",
       "cryptography"
     ]},
    {"observability", ["observability", "opentelemetry", "tracing", "metrics", "logging", "sre"]},
    {"developer-tools",
     [
       "developer tools",
       "build system",
       "compiler",
       "runtime",
       "sdk",
       "api design",
       "devex",
       "developer experience"
     ]},
    {"frontend",
     ["frontend", "browser", "javascript", "typescript", "react", "vue", "svelte", "css"]},
    {"career",
     ["engineering career", "interview", "staff engineer", "leadership", "engineering management"]},
    {"日本語", ["日本語", "国内", "開発者向け"]}
  ]

  # Items keep this much of their text, so detecting again from a cached item
  # gives the same topics.
  @text_length 1500
  @min_keywords 2
  @min_mentions 3

  def apply(title, content, seed_tags) do
    [seed_tags, detect(title, content)]
    |> Util.merge_tags()
    |> Enum.take(10)
  end

  @doc "Topics that the title or the text is about."
  def detect(title, content) do
    title = String.downcase(title || "")
    text = (content || "") |> String.slice(0, @text_length) |> String.downcase()

    for {tag, keywords} <- @rules, about?(title, text, keywords), do: tag
  end

  defp about?(title, text, keywords) do
    Enum.any?(keywords, &(mentions(title, &1) > 0)) or repeated?(text, keywords)
  end

  defp repeated?(text, keywords) do
    counts = keywords |> Enum.map(&mentions(text, &1)) |> Enum.reject(&(&1 == 0))

    length(counts) >= @min_keywords or Enum.sum(counts) >= @min_mentions
  end

  defp mentions(text, keyword) do
    [first_word | _] = words = String.split(keyword)

    cond do
      # Most keywords do not occur at all; this is much cheaper than a regex.
      not String.contains?(text, first_word) -> 0
      ascii?(keyword) -> words |> ascii_pattern() |> Regex.scan(text) |> length()
      true -> length(String.split(text, keyword)) - 1
    end
  end

  defp ascii?(string), do: String.match?(string, ~r/\A[\x00-\x7F]+\z/)

  # Whole words only, with an optional plural "s".
  defp ascii_pattern(words) do
    phrase = Enum.map_join(words, "\\s+", &Regex.escape/1)

    Regex.compile!("(?<![A-Za-z0-9])#{phrase}s?(?![A-Za-z0-9])", "u")
  end
end
