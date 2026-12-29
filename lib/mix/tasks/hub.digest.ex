defmodule Mix.Tasks.Hub.Digest do
  use Mix.Task

  @shortdoc "Archive finished weekly digests"

  alias HjosugiHub.{CLI, Config, DigestArchive, Store}

  @impl true
  def run(args) do
    Mix.Task.run("app.start")

    opts =
      CLI.parse_options!(args, site: :string, feeds: :string, cache: :string, digests: :string)

    site = Config.site(Keyword.get(opts, :site, "config/site.exs"))
    feeds = Config.feeds(Keyword.get(opts, :feeds, "config/feeds.exs"))
    items = Store.read_items(CLI.cache_path(opts, "radar-cache/items.term"))
    dir = CLI.digests_dir(opts)

    ids =
      DigestArchive.freeze(
        dir,
        Store.public_items(items, Config.public_feeds(feeds)),
        DateTime.utc_now(),
        Map.get(site, :interest_tags, [])
      )

    summary = if ids == [], do: "no new weeks", else: Enum.join(ids, ", ")
    Mix.shell().info("archived digests: dir=#{dir} #{summary}")
  end
end
