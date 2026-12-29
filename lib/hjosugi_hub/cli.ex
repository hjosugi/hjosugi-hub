defmodule HjosugiHub.CLI do
  @moduledoc """
  Shared command-line helpers for the hub Mix tasks.

  This module centralizes strict option parsing, the legacy `--data` to
  `--cache` compatibility path, and simple environment integer defaults.
  """

  @data_deprecation "warning: --data is deprecated; use --cache instead"

  def parse_options!(args, strict) do
    {opts, _argv, invalid} = OptionParser.parse(args, strict: strict)

    if invalid != [] do
      Mix.raise("invalid options: #{inspect(invalid)}")
    end

    opts
  end

  def cache_path(opts, default) do
    if Keyword.has_key?(opts, :data) do
      Mix.shell().error(@data_deprecation)
    end

    Keyword.get(opts, :cache, Keyword.get(opts, :data, default))
  end

  @doc "Directory of the archived weekly digests."
  def digests_dir(opts), do: Keyword.get(opts, :digests, "digest-archive")

  def env_int(name, default) do
    case System.get_env(name) do
      nil ->
        default

      value ->
        case Integer.parse(value) do
          {integer, ""} -> integer
          _ -> default
        end
    end
  end
end
