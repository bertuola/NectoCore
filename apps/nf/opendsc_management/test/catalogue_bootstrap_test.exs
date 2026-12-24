defmodule OpenDSC.Management.CatalogueBootstrapTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  alias OpenDSC.Management.TestCatalogueBootstrap

  test "refreshes stale catalogue metadata while preserving other environment" do
    directory =
      Path.join(
        System.tmp_dir!(),
        "catalogue-bootstrap-" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
      )

    File.mkdir!(directory)
    parent = :opendsc_test_catalogue_parent
    child = :opendsc_test_catalogue_child

    on_exit(fn ->
      Application.unload(parent)
      Application.unload(child)
      :code.del_path(String.to_charlist(directory))
      File.rm_rf!(directory)
    end)

    write_spec(directory, child,
      vsn: ~c"new",
      env: [owner: :diameter, event_providers: [:new_child], alarm_providers: [:new_child_alarm]]
    )

    write_spec(directory, parent,
      vsn: ~c"new",
      included_applications: [child],
      env: [
        owner: :platform,
        event_providers: [:new_parent],
        alarm_providers: [:new_parent_alarm]
      ]
    )

    true = :code.add_patha(String.to_charlist(directory))

    :ok =
      :application.load(
        {:application, child,
         [
           vsn: ~c"old",
           env: [
             owner: :diameter,
             event_providers: [:retired_child],
             alarm_providers: [:retired_child_alarm],
             custom: :child_value
           ]
         ]}
      )

    :ok =
      :application.load(
        {:application, parent,
         [
           vsn: ~c"old",
           included_applications: [child],
           env: [
             owner: :platform,
             event_providers: [:retired_parent],
             alarm_providers: [:retired_parent_alarm],
             custom: :parent_value
           ]
         ]}
      )

    warning =
      capture_io(:stderr, fn -> assert :ok = TestCatalogueBootstrap.reload!([parent, child]) end)

    assert Application.spec(parent, :vsn) == ~c"new"
    assert Application.spec(child, :vsn) == ~c"new"
    assert Application.get_env(parent, :owner) == :platform
    assert Application.get_env(child, :owner) == :diameter
    assert Application.get_env(parent, :event_providers) == [:new_parent]
    assert Application.get_env(parent, :alarm_providers) == [:new_parent_alarm]
    assert Application.get_env(child, :event_providers) == [:new_child]
    assert Application.get_env(child, :alarm_providers) == [:new_child_alarm]
    assert Application.get_env(parent, :custom) == :parent_value
    assert Application.get_env(child, :custom) == :child_value
    assert warning =~ "catalogue metadata"
    refute warning =~ "retired_parent"

    Application.put_env(child, :owner, :invalid)

    warning =
      capture_io(:stderr, fn -> assert :ok = TestCatalogueBootstrap.reload!([parent, child]) end)

    assert Application.get_env(child, :owner) == :diameter
    assert warning =~ "catalogue metadata"
  end

  test "does not unload a running application" do
    assert_raise RuntimeError, ~r/running application/, fn ->
      TestCatalogueBootstrap.reload!([:kernel])
    end

    assert Enum.any?(Application.started_applications(), fn {app, _, _} -> app == :kernel end)
  end

  defp write_spec(directory, app, attributes) do
    contents = :io_lib.format(~c"~tp.~n", [{:application, app, attributes}])
    File.write!(Path.join(directory, "#{app}.app"), contents)
  end
end
