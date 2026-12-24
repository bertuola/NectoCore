defmodule OpenDSCBackupCLI.MixProject do
  use Mix.Project

  def project do
    [
      app: :opendsc_backup_cli,
      version: "0.1.0",
      elixir: "~> 1.20.0",
      escript: [
        main_module: OpenDSCBackupCLI,
        name: "opendsc-backup",
        path:
          System.get_env("OPENDSC_BACKUP_ESCRIPT_PATH") || "../../../_build/cli/opendsc-backup",
        app: nil
      ],
      deps: [],
      start_permanent: Mix.env() == :prod
    ]
  end
end
