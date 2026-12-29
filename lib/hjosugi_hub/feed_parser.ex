defmodule HjosugiHub.FeedParser do
  @moduledoc """
  RSS and Atom parser that turns feed XML into normalized items.

  It extracts links, authors, categories, dates, score hints, and content from
  feed documents, while leaving HTTP retrieval to `HjosugiHub.Fetcher`.
  """

  alias HjosugiHub.{Discussion, Item, Store, Tagger, Util, XML}

  def parse(body, feed, now \\ DateTime.utc_now()) do
    # Sites that move their feed often answer the old URL with an HTML page and
    # status 200; say so instead of reporting its first XML mistake.
    if html_page?(body), do: throw(:html_page_not_feed)

    document = XML.parse(body)
    feed_element = document |> elements("feed") |> List.first()
    rss_items = rss_item_elements(document)

    items =
      cond do
        feed_element ->
          feed_element |> XML.children("entry") |> Enum.map(&atom_item(&1, feed, now))

        rss_items != [] ->
          Enum.map(rss_items, &rss_item(&1, feed, now))

        true ->
          throw(:unsupported_feed)
      end

    {:ok, Enum.reject(items, &is_nil/1)}
  rescue
    error -> {:error, Exception.message(error)}
  catch
    reason -> {:error, inspect(reason)}
    :exit, reason -> {:error, inspect(reason)}
  end

  defp rss_item(item, feed, now) do
    title = item |> element_text("title") |> Util.clean_text()
    raw_content = first([element_text(item, "encoded"), element_text(item, "description")])
    text = Util.clean_text(raw_content)
    score = extract_score(feed, text)
    thread_url = resolve_url(feed.url, element_text(item, "comments"))
    {content, discussion_url, comments} = split_discussion(feed, text, thread_url)
    link = resolve_url(feed.url, element_text(item, "link"))
    image = thumbnail_url(item, feed.url)
    raw_id = first([element_text(item, "guid"), link, title])

    if raw_id == "" do
      nil
    else
      published_at =
        first([element_text(item, "pubDate"), element_text(item, "date")]) |> Util.parse_date() ||
          now

      published_at = Store.clamp_published_at(published_at, now)

      author =
        first([element_text(item, "creator"), element_text(item, "author")]) |> Util.clean_text()

      categories = item |> elements_text("category") |> Enum.map(&Util.clean_text/1)
      tags = Tagger.apply(title, content, [Map.get(feed, :tags, []), categories])

      %Item{
        id: Util.stable_id(feed.id, raw_id),
        source_id: feed.id,
        source_name: feed.name,
        source_kind: Map.get(feed, :kind, "rss"),
        title: title,
        url: link,
        author: author,
        image: image,
        summary: Util.summarize(content),
        content: Util.summarize(content, 1500),
        published_at: published_at,
        collected_at: now,
        score: score,
        discussion_url: discussion_url,
        comments: comments,
        tags: tags
      }
    end
  end

  defp atom_item(entry, feed, now) do
    title = entry |> element_text("title") |> Util.clean_text()
    raw_content = first([element_text(entry, "content"), element_text(entry, "summary")])
    text = Util.clean_text(raw_content)
    score = extract_score(feed, text)
    {content, discussion_url, comments} = split_discussion(feed, text, "")
    link = atom_link(entry, feed.url)
    image = thumbnail_url(entry, feed.url)
    raw_id = first([element_text(entry, "id"), link, title])

    if raw_id == "" do
      nil
    else
      published_at =
        first([element_text(entry, "published"), element_text(entry, "updated")])
        |> Util.parse_date() ||
          now

      published_at = Store.clamp_published_at(published_at, now)

      author =
        entry
        |> XML.children("author")
        |> List.first()
        |> author_name()

      categories =
        entry
        |> XML.children("category")
        |> Enum.map(&attr(&1, "term"))
        |> Enum.reject(&(&1 == ""))

      tags = Tagger.apply(title, content, [Map.get(feed, :tags, []), categories])

      %Item{
        id: Util.stable_id(feed.id, raw_id),
        source_id: feed.id,
        source_name: feed.name,
        source_kind: Map.get(feed, :kind, "atom"),
        title: title,
        url: link,
        author: author,
        image: image,
        summary: Util.summarize(content),
        content: Util.summarize(content, 1500),
        published_at: published_at,
        collected_at: now,
        score: score,
        discussion_url: discussion_url,
        comments: comments,
        tags: tags
      }
    end
  end

  # Crowd signal where aggregator feeds expose it in item descriptions. Other
  # feeds carry article text, where "up 3 points" is prose and not a vote count.
  defp extract_score(%{kind: "aggregator"}, text) do
    Enum.find_value(score_patterns(), fn pattern ->
      case Regex.run(pattern, text) do
        [_, digits] -> String.to_integer(digits)
        _ -> nil
      end
    end)
  end

  defp extract_score(_feed, _text), do: nil

  defp score_patterns do
    [
      ~r/\bpoints:\s*(\d+)\b(?!,)/i,
      ~r/(?<![\w,])(\d+)\b(?!,)\s+points?\b/i,
      ~r/(?<![\w,])(\d+)\b(?!,)\s+comments?\b/i
    ]
  end

  # Blogs have comment sections too, but only an aggregator's thread is a
  # discussion of somebody else's page.
  defp split_discussion(%{kind: "aggregator"}, text, thread_url) do
    {content, found_url, comments} = Discussion.split(text)
    {content, if(thread_url == "", do: found_url, else: thread_url), comments}
  end

  defp split_discussion(_feed, text, _thread_url), do: {text, nil, nil}

  defp atom_link(entry, base_url) do
    links = XML.children(entry, "link")

    preferred =
      Enum.find(links, fn tag ->
        rel = attr(tag, "rel")
        rel == "" or rel == "alternate"
      end) || List.first(links)

    href =
      case preferred do
        nil -> element_text(entry, "link")
        tag -> attr(tag, "href")
      end

    resolve_url(base_url, href)
  end

  defp author_name(nil), do: ""
  defp author_name(author), do: author |> element_text("name") |> Util.clean_text()

  defp thumbnail_url(element, base_url) do
    element
    |> XML.descendants("thumbnail")
    |> Enum.map(&attr(&1, "url"))
    |> Enum.find_value(fn url ->
      case resolve_url(base_url, url) do
        "" -> nil
        resolved -> resolved
      end
    end) || ""
  end

  defp html_page?(body) do
    Regex.match?(~r/\A(?:\xEF\xBB\xBF)?\s*<(?:!doctype\s+html|html[\s>])/i, to_string(body))
  end

  defp rss_item_elements(document) do
    channel_items =
      document |> elements("channel") |> Enum.flat_map(&XML.children(&1, "item"))

    if channel_items == [], do: elements(document, "item"), else: channel_items
  end

  # The document element itself or anything below it.
  defp elements({name, _, _} = document, name), do: [document]
  defp elements(document, name), do: XML.descendants(document, name)

  defp element_text(nil, _tag), do: ""
  defp element_text(element, tag), do: element |> elements_text(tag) |> first()

  defp elements_text(element, tag), do: element |> XML.children(tag) |> Enum.map(&XML.text/1)

  defp attr(nil, _name), do: ""
  defp attr(element, name), do: element |> XML.attribute(name) |> Util.clean_text()

  defp first(values) do
    values
    |> Enum.map(&String.trim/1)
    |> Enum.find("", &(&1 != ""))
  end

  defp resolve_url(_base_url, nil), do: ""

  defp resolve_url(base_url, raw_url) do
    raw_url = String.trim(raw_url || "")

    if raw_url == "" do
      ""
    else
      uri = URI.parse(raw_url)

      cond do
        uri.scheme in ["http", "https"] and is_binary(uri.host) ->
          URI.to_string(uri)

        is_nil(uri.scheme) ->
          base_url |> URI.parse() |> URI.merge(raw_url) |> URI.to_string()

        true ->
          ""
      end
    end
  rescue
    _ -> ""
  end
end
