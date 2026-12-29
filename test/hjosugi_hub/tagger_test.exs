defmodule HjosugiHub.TaggerTest do
  use ExUnit.Case, async: true

  alias HjosugiHub.Tagger

  test "adds deterministic tags from title and content" do
    tags = Tagger.apply("Vector database platform", "RAG and embeddings for search", ["seed"])
    assert "ai-ml" in tags
    assert "database" in tags
    assert "seed" in tags
  end

  test "does not match ascii keywords inside larger words" do
    tags = Tagger.apply("Storage layer", "Pragmatic notes about durable storage", [])

    refute "ai-ml" in tags
  end

  test "matches ascii multi-word phrases with flexible whitespace" do
    tags = Tagger.apply("Model serving with a large   language\nmodel", "", [])

    assert "ai-ml" in tags
  end

  test "ignores a topic that the text only mentions" do
    assert Tagger.detect("Six habits of calm teams", "One team moved to PostgreSQL.") == []
    assert Tagger.detect("Six habits", "PostgreSQL here, PostgreSQL there.") == []
  end

  test "detects a topic that the text keeps coming back to" do
    several = "We put a cache in front of PostgreSQL and moved cold rows to SQLite."
    repeated = "PostgreSQL 19 is out. PostgreSQL gets faster, and PostgreSQL gets smaller."

    assert "database" in Tagger.detect("What we changed", several)
    assert "database" in Tagger.detect("Release notes", repeated)
  end

  test "matches plurals and handles missing text" do
    assert "database" in Tagger.detect("Databases at the edge", nil)
    assert Tagger.detect(nil, nil) == []
  end

  test "matches Japanese keywords without word separators" do
    tags = Tagger.apply("新しい日本語記事", "国内の開発者向け情報", [])

    assert "日本語" in tags
  end
end
