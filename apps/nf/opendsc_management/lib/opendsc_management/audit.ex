defmodule OpenDSC.Management.Audit do
  @moduledoc """
  Management result adapter for the core-owned durable audit transaction.

  Only trusted server context and a zero-argument provider effect belong here;
  anonymous denials use a null identity. Request JSON cannot supply callbacks
  or identities. The core
  owns admission, synchronization, deadlines and uncertain recovery. A returned
  `{:audited, original_result, operation_id}` confirms a definite synchronized
  outcome, not provider success. Original results, including persistence flags
  and approved one-time token delivery, are not rewritten or logged.

  ## Configuration

  This module reads no application environment. Trusted callers may set
  `timeout_ms` to 100..300000 (default 5000) and inject a core provider in tests.
  Authorization belongs to the common operation boundary, not this transport.
  """

  alias OpenDSC.Management.Core

  @doc "Execute a trusted effect through synchronized core admission and preserve definite results."
  def execute(actor, operation, version, effect, options \\ []) when is_function(effect, 0) do
    config = Keyword.validate!(options, timeout_ms: 5000, provider: Core.Erlang)
    timeout = config[:timeout_ms]

    unless is_integer(timeout) and timeout >= 100 and timeout <= 300_000 do
      raise ArgumentError, "invalid management audit timeout"
    end

    context = %{
      actor_id: actor.user_id,
      actor_role: actor.role,
      operation: operation,
      version: version
    }

    Core.execute_audit(
      context,
      fn ->
        original = effect.()
        {original, classification(original), version(original, version)}
      end,
      timeout,
      config[:provider]
    )
  end

  @doc "Classify a provider result for the allowlisted audit/general envelope without retaining its payload."
  def classification(:ok), do: :success
  def classification({:ok, _}), do: :success

  def classification({:error, reason})
      when reason in [:authorization_denied, :authentication_failed, :unauthenticated, :forbidden],
      do: :denied

  def classification({:error, reason}) when reason in [:uncertain, :core_timeout, :timeout],
    do: :uncertain

  def classification({:error, %{reason: reason}})
      when reason in [:uncertain, :core_timeout, :timeout],
      do: :uncertain

  def classification({:error, %{outcome: outcome}})
      when outcome in [:uncertain, :restoration_failed],
      do: :uncertain

  def classification({:error, _}), do: :failed
  def classification(_), do: :uncertain

  defp version({_, %{version: version}}, _) when is_integer(version) and version > 0,
    do: version

  defp version(_, previous), do: previous
end
