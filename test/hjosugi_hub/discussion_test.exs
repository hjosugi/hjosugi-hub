defmodule HjosugiHub.DiscussionTest do
  use ExUnit.Case, async: true

  alias HjosugiHub.Discussion

  @thread "https://news.ycombinator.com/item?id=101"

  test "splits the block that hnrss.org appends" do
    block =
      "Article URL: https://example.com/a Comments URL: #{@thread} Points: 186 # Comments: 42"

    assert Discussion.split(block) == {"", @thread, 42}

    text_post = "What do you use? Comments URL: #{@thread} Points: 9 # Comments: 0"
    assert Discussion.split(text_post) == {"What do you use?", @thread, 0}
  end

  test "splits the comment line of earlier versions" do
    assert Discussion.split("Comments (45): #{@thread}") == {"", @thread, 45}
    assert Discussion.split("Ask me. Comments (1): #{@thread}") == {"Ask me.", @thread, 1}
  end

  test "drops the Lobsters placeholder and keeps other text" do
    assert Discussion.split("Comments") == {"", nil, nil}
    assert Discussion.split("By the author. Comments") == {"By the author.", nil, nil}
    assert Discussion.split("Comments are closed.") == {"Comments are closed.", nil, nil}
    assert Discussion.split(nil) == {nil, nil, nil}
  end
end
