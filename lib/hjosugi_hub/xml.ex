defmodule HjosugiHub.XML do
  @moduledoc """
  Reads an XML document into a small tree for `HjosugiHub.FeedParser`.

  Elements are `{name, attributes, children}` with namespace prefixes removed;
  text children are strings. The tree is built with OTP's SAX parser because
  `:xmerl_scan` takes up to a minute for feeds that carry whole articles as
  escaped HTML, and creates an atom for every name it meets.
  """

  @type element :: {String.t(), [{String.t(), String.t()}], [element() | String.t()]}

  @doc "Returns the root element, or throws `{:invalid_xml, reason}`."
  def parse(xml) do
    options = [
      :skip_external_dtd,
      external_entities: :none,
      event_fun: &event/3,
      event_state: [{"", [], []}]
    ]

    # The XML declaration has to be the very first thing in the document.
    case :xmerl_sax_parser.stream(Regex.replace(~r/\A\s+/, xml, ""), options) do
      {:ok, [{"", [], [root]}], _rest} -> root
      {_error, _location, reason, _tags, _state} -> throw({:invalid_xml, to_string(reason)})
    end
  end

  @doc "Direct child elements with the given name."
  def children({_name, _attributes, children}, name) do
    Enum.filter(children, &match?({^name, _, _}, &1))
  end

  @doc "All elements with the given name below this one, in document order."
  def descendants({_name, _attributes, children}, name) do
    Enum.flat_map(children, fn
      {^name, _, _} = child -> [child | descendants(child, name)]
      {_, _, _} = child -> descendants(child, name)
      _text -> []
    end)
  end

  @doc "Attribute value, or an empty string."
  def attribute({_name, attributes, _children}, name) do
    case List.keyfind(attributes, name, 0) do
      {^name, value} -> value
      nil -> ""
    end
  end

  @doc "Text of the element and everything in it; nested elements act as spaces."
  def text({_name, _attributes, children}) do
    Enum.map_join(children, fn
      {_, _, _} = child -> " " <> text(child) <> " "
      text -> text
    end)
  end

  # The state is the stack of open elements, with their children in reverse.
  defp event({:startElement, _uri, name, _qualified_name, attributes}, _location, stack) do
    attributes =
      for {_uri, _prefix, name, value} <- attributes, do: {to_string(name), to_string(value)}

    [{to_string(name), attributes, []} | stack]
  end

  defp event({:endElement, _uri, _name, _qualified_name}, _location, [element, parent | stack]) do
    {name, attributes, children} = element
    [add_child(parent, {name, attributes, Enum.reverse(children)}) | stack]
  end

  defp event({kind, text}, _location, [parent | stack])
       when kind in [:characters, :ignorableWhitespace] do
    [add_child(parent, to_string(text)) | stack]
  end

  defp event(_event, _location, stack), do: stack

  defp add_child({name, attributes, children}, child), do: {name, attributes, [child | children]}
end
