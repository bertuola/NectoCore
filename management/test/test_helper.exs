ExUnit.start()

Code.require_file("support/catalogue_bootstrap.exs", __DIR__)
:ok = OpenDSC.Management.TestCatalogueBootstrap.reload!([:opendsc, :opendsc_diameter])

:ok = :opendsc_assembly_app.register_catalogues()
ExUnit.after_suite(fn _ -> :ok = :necto_core_log.clear_table() end)

Code.require_file("support/services.exs", __DIR__)
Code.require_file("support/certificates.exs", __DIR__)
