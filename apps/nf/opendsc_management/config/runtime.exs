import Config

settings = [
  {"ENABLED", :enabled, :boolean},
  {"SCHEME", :scheme, :string},
  {"AUTH", :auth, :string},
  {"BIND_ADDRESS", :bind_address, :string},
  {"PORT", :port, :integer},
  {"CERTFILE", :certfile, :string},
  {"KEYFILE", :keyfile, :string},
  {"REQUEST_MAX_BYTES", :request_max_bytes, :integer},
  {"RESPONSE_MAX_BYTES", :response_max_bytes, :integer},
  {"JSON_MAX_DEPTH", :json_max_depth, :integer},
  {"IDENTIFIER_MAX_BYTES", :identifier_max_bytes, :integer},
  {"PAGE_SIZE", :page_size, :integer},
  {"PAGE_MAX_SIZE", :page_max_size, :integer},
  {"CORE_TIMEOUT_MS", :core_timeout_ms, :integer}
]

overrides =
  Enum.flat_map(settings, fn {suffix, key, type} ->
    name = "OPENDSC_MANAGEMENT_" <> suffix

    case System.fetch_env(name) do
      :error ->
        []

      {:ok, value} ->
        parsed =
          case {type, value} do
            {:string, value} ->
              value

            {:boolean, "true"} ->
              true

            {:boolean, "false"} ->
              false

            {:integer, value} ->
              case byte_size(value) <= 16 && Integer.parse(value) do
                {integer, ""} -> integer
                _ -> raise ArgumentError, "invalid management environment setting: " <> name
              end

            _ ->
              raise ArgumentError, "invalid management environment setting: " <> name
          end

        [{key, parsed}]
    end
  end)

config :opendsc_management, overrides
