defmodule OpenDSC.Management.MixProject do
  use Mix.Project

  def project do
    [
      app: :opendsc_management,
      version: "0.1.0",
      elixir: "== 1.20.5",
      start_permanent: Mix.env() == :prod,
      elixirc_options: [warnings_as_errors: true],
      test_coverage: [summary: [threshold: 80]],
      test_ignore_filters: ["test/test_helper.exs", ~r{^test/support/}],
      aliases: [test: ["test --no-start"]],
      escript: [
        main_module: OpenDSC.Management.CLI,
        name: "opendsc-management",
        path:
          System.get_env("OPENDSC_MANAGEMENT_ESCRIPT_PATH") ||
            "../_build/management/opendsc-management",
        app: nil
      ],
      deps: deps(),
      docs: [main: "OpenDSC.Management.Application"],
      dialyzer: [plt_add_apps: [:opendsc]]
    ]
  end

  def application do
    [
      mod: {OpenDSC.Management.Application, []},
      extra_applications: [:logger, :ssl, :public_key, :telemetry, :opendsc]
    ]
  end

  defp deps do
    [
      {:necto_core, path: "../apps/core/necto_core", manager: :rebar3, override: true},
      {:necto_diameter, path: "../apps/stacks/necto_diameter", manager: :rebar3, override: true},
      {:necto_log, path: "../apps/core/necto_log", manager: :rebar3, override: true},
      {:opendsc, path: "../apps/nf/opendsc", manager: :rebar3, override: true},
      {:opendsc_diameter, path: "../apps/nf/opendsc_diameter", manager: :rebar3, runtime: false},
      {:plug, "== 1.20.4"},
      {:bandit, "== 1.15.0"},
      {:mint, "== 1.11.0"},
      {:telemetry, "== 1.4.2", override: true},
      {:telemetry_metrics, "== 1.2.0"},
      {:telemetry_metrics_prometheus_core, "== 1.2.1"},
      {:dialyxir, "== 1.4.9", only: [:dev, :test], runtime: false},
      {:ex_doc, "== 0.40.4", only: :dev, runtime: false},
      {:mix_audit, "== 2.1.5", only: [:dev, :test], runtime: false},
      {:stream_data, "== 1.4.0", only: :test}
    ]
  end
end
