defmodule HjosugiHub.XMLTest do
  use ExUnit.Case, async: true

  alias HjosugiHub.XML

  test "builds a tree without namespace prefixes" do
    root = XML.parse(~s(<a:feed xmlns:a="urn:a"><a:item x="1">one <b>two</b></a:item></a:feed>))

    assert {"feed", _attributes, _children} = root
    assert [item] = XML.children(root, "item")
    assert XML.attribute(item, "x") == "1"
    assert XML.attribute(item, "missing") == ""
    assert XML.text(item) == "one  two "
    assert [{"b", [], ["two"]}] = XML.descendants(root, "b")
  end

  test "accepts blank lines before the XML declaration" do
    assert {"feed", [], []} = XML.parse(~s(\n  <?xml version="1.0"?><feed/>))
  end

  test "throws on malformed documents" do
    assert {:invalid_xml, reason} = catch_throw(XML.parse("<a><b></a>"))
    assert is_binary(reason)
  end

  test "does not read external entities" do
    path = Path.expand("../../mix.exs", __DIR__)
    xml = ~s(<!DOCTYPE a [<!ENTITY file SYSTEM "file://#{path}">]><a>&file;</a>)

    result = try do: XML.parse(xml), catch: (thrown -> thrown)
    refute inspect(result) =~ "MixProject"
  end

  test "does not expand nested entities without limit" do
    entities =
      for n <- 1..20 do
        ~s(<!ENTITY e#{n} "#{String.duplicate("&e#{n - 1};", 10)}">)
      end

    xml = ~s(<!DOCTYPE a [<!ENTITY e0 "x">#{entities}]><a>&e20;</a>)

    task = Task.async(fn -> try do: XML.parse(xml), catch: (thrown -> thrown) end)
    assert {:ok, {:invalid_xml, _reason}} = Task.yield(task, 5_000) || Task.shutdown(task)
  end

  # :xmerl_scan needed seven seconds for a feed of this size.
  test "reads long escaped articles in linear time" do
    article = String.duplicate("&lt;p&gt;Text &amp;amp; more&lt;/p&gt; ", 10_000)

    {microseconds, root} = :timer.tc(fn -> XML.parse("<item>#{article}</item>") end)

    assert XML.text(root) == String.duplicate("<p>Text &amp; more</p> ", 10_000)
    assert microseconds < 2_000_000
  end
end
