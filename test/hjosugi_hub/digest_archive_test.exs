defmodule HjosugiHub.DigestArchiveTest do
  use ExUnit.Case, async: true

  alias HjosugiHub.DigestArchive

  @moduletag :tmp_dir

  # Monday to Sunday: W23 is June 1-7, W24 is June 8-14, W25 is June 15-21.
  @w23 ~U[2026-06-03 12:00:00Z]
  @w24 ~U[2026-06-10 12:00:00Z]

  test "archives a week three days after it ended and never changes it", %{tmp_dir: dir} do
    items = [item("first", 10, @w24)]

    assert DigestArchive.freeze(dir, items, ~U[2026-06-17 23:59:59Z], []) == []
    assert DigestArchive.freeze(dir, items, ~U[2026-06-18 00:00:00Z], []) == ["2026-W24"]

    more = [item("second", 20, @w24) | items]
    assert DigestArchive.freeze(dir, more, ~U[2026-06-19 00:00:00Z], []) == []
    assert [%{id: "2026-W24", items: [%{title: "first"}]}] = DigestArchive.read(dir)
  end

  test "skips weeks without ranked items", %{tmp_dir: dir} do
    assert DigestArchive.freeze(dir, [item("unvoted", nil, @w24)], ~U[2026-06-18 00:00:00Z], []) ==
             []

    assert File.ls!(dir) == []
  end

  test "reads back what was ranked", %{tmp_dir: dir} do
    thread = %{discussion_url: "https://news.example.com/1", comments: 3}
    items = [Map.merge(item("PostgreSQL", 10, @w24), thread)]
    now = ~U[2026-06-18 00:00:00Z]

    ranked = DigestArchive.weeks(nil, items, now, ["database"])
    DigestArchive.freeze(dir, items, now, ["database"])

    assert [%{items: [%{topics: ["database"], discussions: [%{comments: 3}]}]}] = ranked
    assert DigestArchive.read(dir) == ranked
  end

  test "lists archived weeks before computed ones of the same id", %{tmp_dir: dir} do
    now = ~U[2026-06-16 00:00:00Z]
    DigestArchive.freeze(dir, [item("frozen", 10, @w23)], now, [])

    items = [item("changed", 10, @w23), item("settling", 10, @w24)]

    assert [%{id: "2026-W24"}, %{id: "2026-W23", items: [%{title: "frozen"}]}] =
             DigestArchive.weeks(dir, items, now, [])
  end

  test "ignores other files and a missing directory", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "README.md"), "# Archive")

    assert DigestArchive.read(dir) == []
    assert DigestArchive.read(Path.join(dir, "missing")) == []
  end

  defp item(title, score, published_at) do
    %{
      id: title,
      source_id: "feed",
      source_name: "Feed",
      source_kind: "aggregator",
      title: title,
      url: "https://example.com/#{title}",
      summary: "",
      published_at: published_at,
      score: score,
      tags: ["feed"]
    }
  end
end
