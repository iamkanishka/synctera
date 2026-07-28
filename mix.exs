defmodule Synctera.MixProject do
  use Mix.Project

  @version "1.0.0"
  @source_url "https://github.com/synctera-go/synctera-elixir"

  def project do
    [
      app: :synctera,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: description(),
      package: package(),
      name: "Synctera",
      source_url: @source_url,
      docs: docs(),
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: aliases(),
      preferred_cli_env: [verify: :test],
      dialyzer: dialyzer()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto, :inets, :ssl, :public_key]
    ]
  end

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.38", only: :dev, runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp aliases do
    [
      generate: ["cmd python3 scripts/generate.py --spec reference/openapi.json", "format"],
      verify: ["generate", "format --check-formatted", "compile --warnings-as-errors", "test"]
    ]
  end

  defp description do
    "An unofficial, production-grade Elixir client for the Synctera Banking-as-a-Service API. " <>
      "Zero runtime dependencies, generated from Synctera's OpenAPI spec."
  end

  defp package do
    [
      name: "synctera",
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib mix.exs README.md LICENSE CHANGELOG.md .formatter.exs)
    ]
  end

  defp docs do
    [
      main: "readme",
      extras: ["README.md", "CHANGELOG.md"],
      source_ref: "v#{@version}",
      source_url: @source_url
    ]
  end

  defp dialyzer do
    [
      plt_file: {:no_warn, "priv/plts/project.plt"},
      plt_add_apps: [:mix],
      flags: [
        :error_handling,
        :underspecs,
        :no_contracts
      ]
    ]
  end
end
