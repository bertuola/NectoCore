defmodule OpenDSC.Management.Resources.Configuration do
  @moduledoc """
  Shared HTTP framing for fixed F10 configuration resources.

  Authentication, authorization, deadlines and auditing remain in `Router`;
  validation, compensation and publication remain in the native manager.
  Reads return the contract's resource body with a strong version ETag.

  ## Configuration

  Reads no environment. Callers supply fixed resource/operation identifiers
  and trusted router options. HTTP input cannot select a provider or operation.
  """

  alias OpenDSC.Management.{Auth, Capabilities, Core, Router}
  alias OpenDSC.Management.Configuration, as: Config

  @required %{
    peers: ~w(peers),
    partners: ~w(partners),
    roles: ~w(roles),
    routes: ~w(routes),
    screening: ~w(partners roles),
    backends: ~w(backends),
    topology: ~w(topology_hiding)
  }

  @doc "Read current operational configuration as a reusable replacement body."
  def operational(conn, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getConfiguration",
      fn _, _, _ ->
        with :ok <- no_query(conn.query_string), do: Config.operational(provider)
      end,
      fn {:ok, %{version: version, fields: fields}}, _ -> {:versioned, version, fields} end,
      options
    )
  end

  @doc "Read Diameter global settings with the source configuration version."
  def global(conn, options \\ []) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      "getGlobalConfiguration",
      fn _, _, _ ->
        with :ok <- no_query(conn.query_string), do: Config.read(:global, provider)
      end,
      fn {:ok, %{version: version, fields: %{"global" => global}}}, _ ->
        {:versioned, version, global}
      end,
      options
    )
  end

  @doc "Replace or merge-patch Diameter global settings using the native audited command."
  def write_global(conn, mode, options \\ []) do
    {name, action, command, body} =
      case mode do
        :replace ->
          {"replaceGlobalConfiguration", :replace_global_configuration, :replace, :json}

        :patch ->
          {"patchGlobalConfiguration", :patch_global_configuration, :patch_configuration,
           :merge_patch}
      end

    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      name,
      fn _, version, global ->
        request =
          case no_query(conn.query_string) do
            :ok -> {:update, version, {:audit, action, {command, %{"global" => global}}}}
            _ -> :invalid_request
          end

        Auth.configuration_command_from_conn(conn, request, provider)
      end,
      &change/2,
      options |> Keyword.put(:body, body) |> Keyword.put(:native_command, true)
    )
  end

  @doc "Replace, apply or merge-patch operational configuration through native audited commands."
  def write_operational(conn, mode, options \\ []) do
    {name, action, command, body} =
      case mode do
        :replace ->
          {"replaceConfiguration", :replace_configuration, :replace_configuration, :json}

        :apply ->
          {"applyConfiguration", :apply_configuration, :replace_configuration, :json}

        :patch ->
          {"patchConfiguration", :patch_configuration, :patch_configuration, :merge_patch}
      end

    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      name,
      fn _, version, fields ->
        request =
          with :ok <- no_query(conn.query_string),
               true <- Config.operational_fields?(fields),
               {:ok, fields} <- Config.native_fields(fields) do
            {:update, version, {:audit, action, {command, fields}}}
          else
            _ -> :invalid_request
          end

        Auth.configuration_command_from_conn(conn, request, provider)
      end,
      &change/2,
      options |> Keyword.put(:body, body) |> Keyword.put(:native_command, true)
    )
  end

  @doc "Retain only trusted provider and cold identifier limits for resource helpers."
  def identifier_options(conn, options) do
    settings = Map.get(conn.private, :management_settings, [])

    Keyword.take(options, [:provider])
    |> Keyword.put(:identifier_max_bytes, Keyword.get(settings, :identifier_max_bytes, 128))
  end

  @doc "Read one fixed resource using the public version-bound F10 helper."
  def show(conn, operation, resource, options) do
    query = conn.query_string
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      operation,
      fn _, _, _ ->
        with :ok <- no_query(query),
             {:ok, result} <- Config.read(resource, provider),
             {:ok, fields} <- Config.public_fields(result.fields),
             do: {:ok, %{result | fields: fields}}
      end,
      fn {:ok, %{version: version, fields: fields}}, _ ->
        {:versioned, version, fields}
      end,
      options
    )
  end

  @doc "Validate only the contract envelope and preserve native F10 validation and change results."
  def replace(conn, operation, resource, options) do
    query = conn.query_string
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      operation,
      fn _actor, version, fields ->
        with :ok <- no_query(query),
             true <- Enum.all?(Map.fetch!(@required, resource), &Map.has_key?(fields, &1)),
             {:ok, fields} <- Config.native_fields(fields) do
          Config.replace_command(resource, version, fields, conn, provider)
        else
          _ -> Auth.configuration_command_from_conn(conn, :invalid_request, provider)
        end
      end,
      &change/2,
      options
      |> Keyword.put(:body, :json)
      |> Keyword.put(:native_command, true)
    )
  end

  @doc "Clear one configuration collection through a fixed native audited command."
  def clear(conn, operation, action, change, options) do
    provider = Keyword.get(options, :provider, Core.Erlang)

    Router.request(
      conn,
      operation,
      fn _, version, _ ->
        request =
          case no_query(conn.query_string) do
            :ok -> {:update, version, {:audit, action, change}}
            _ -> :invalid_request
          end

        Auth.configuration_command_from_conn(conn, request, provider)
      end,
      &change/2,
      Keyword.put(options, :native_command, true)
    )
  end

  @doc "Report the absent owning provider only after the fixed operation's security/audit boundary."
  def unsupported(conn, operation, options) do
    Router.request(
      conn,
      operation,
      fn _, _, _ -> Capabilities.provider(operation) end,
      &change/2,
      options
    )
  end

  @doc "Project only the documented applied-result fields and the native audit correlation."
  def change({:ok, %{outcome: :applied, version: version, persisted: persisted} = result}, id)
      when is_integer(version) and version > 0 and is_boolean(persisted) do
    result |> Map.take([:outcome, :version, :persisted]) |> Map.put(:operation_id, id)
  end

  @doc "Attach a trusted resource location only to a definite creation success."
  def created_result({:audited, {:ok, result}, audit_id}, location),
    do: {:audited, {:ok, Map.put(result, :location, location)}, audit_id}

  def created_result({:ok, result}, location), do: {:ok, Map.put(result, :location, location)}
  def created_result(result, _location), do: result

  @doc "Present a creation location and the shared audited change envelope."
  def created({:ok, %{location: location} = result}, id),
    do: {:created, location, change({:ok, Map.delete(result, :location)}, id)}

  defp no_query(""), do: :ok
  defp no_query(_), do: {:error, :invalid_request}
end
