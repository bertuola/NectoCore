defmodule OpenDSC.Management.DependencyInventoryTest do
  use ExUnit.Case, async: true

  @tooling Path.expand("../../config/tooling.lock", __DIR__)

  test "every locked package has matching provenance and an explicit inventory scope" do
    assert {:ok, [tooling]} = @tooling |> String.to_charlist() |> :file.consult()
    packages = tooling.management.packages
    locked = Mix.Dep.Lock.read()

    assert tooling.management.core_dependency == %{
             name: :opendsc,
             path: ~c"../apps/nf/opendsc",
             manager: :rebar3
           }

    assert tooling.management.application == %{name: :opendsc_management, version: ~c"0.1.0"}

    assert tooling.management.elixir_runtime == %{
             version: ~c"1.20.5",
             source_repository: ~c"https://github.com/elixir-lang/elixir.git",
             source_ref: ~c"v1.20.5",
             source_revision: ~c"4a28692668bef879029291b7ff329a84a1f933bb"
           }

    assert List.to_string(tooling.management.elixir_runtime.version) == System.version()
    assert System.otp_release() == "29"

    assert {:opendsc, options} =
             Enum.find(Mix.Project.config()[:deps], fn {name, _opts} -> name == :opendsc end)

    assert options == [path: "../apps/nf/opendsc", manager: :rebar3, override: true]

    assert Enum.sort(Map.keys(locked)) == Enum.sort(Enum.map(packages, & &1.name))

    for package <- packages do
      assert package.scope in [:runtime, :type_checking, :documentation, :audit, :test]

      assert {:hex, _, version, _, _, _, "hexpm", checksum} = Map.fetch!(locked, package.name)
      assert version == List.to_string(package.version)
      assert checksum == List.to_string(package.checksum)
    end

    for package <- tooling.runtime_packages do
      assert Enum.any?(packages, fn item ->
               item.name == package.name and item.scope == :runtime and
                 item.version == package.version and item.checksum == package.checksum
             end)
    end
  end

  test "runtime dependency closure excludes development audit codecs" do
    assert {:ok, [tooling]} = @tooling |> String.to_charlist() |> :file.consult()
    packages = Map.new(tooling.management.packages, &{&1.name, &1})
    locked = Mix.Dep.Lock.read()

    for {name, %{scope: :runtime}} <- packages do
      {:hex, _, _, _, _, dependencies, _, _} = Map.fetch!(locked, name)

      for {dependency, _, options} <- dependencies,
          not Keyword.fetch!(options, :optional) do
        assert %{scope: :runtime} = Map.fetch!(packages, dependency)
      end
    end

    assert %{scope: :audit} = Map.fetch!(packages, :jason)
    assert %{scope: :audit} = Map.fetch!(packages, :yaml_elixir)
  end
end
