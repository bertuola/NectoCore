defmodule OpenDSC.Management.Authorization do
  @moduledoc """
  Deny-by-default role policy for the reviewed management operation inventory.

  Actors come only from current F10 authentication. Capture context is trusted
  adapter/provider metadata, never an identity supplied in client JSON.
  Authorization does not look up resources, invoke providers or imply that an
  unavailable F14/F17 capability exists. F10 rechecks mutation authority.
  """

  alias OpenDSC.Management.{Input, Operations}

  @rank %{viewer: 0, operator: 1, administrator: 2}

  @doc """
  Authorize a current identity without disclosing protected resource existence.

  Operators may start masked captures and stop only their own masked captures.
  Stop authorization requires authoritative `owner_id` and `capture_mode`
  metadata. Credential-changing rollback is additionally checked atomically by
  F10. A successful policy check is not permission to skip durable auditing.
  """
  def authorize(actor, operation, context \\ %{})

  def authorize(%{user_id: user, token_id: token, role: role} = actor, operation, context)
      when role in [:viewer, :operator, :administrator] and is_binary(operation) and
             is_map(context) do
    with {:ok, ^user} <- Input.identifier(user),
         {:ok, ^token} <- Input.identifier(token),
         {:ok, %{minimum_role: minimum}} <- Operations.policy(operation),
         true <- role_allowed?(role, operation, minimum),
         true <- capture_allowed?(actor, operation, context) do
      :ok
    else
      _ -> {:error, :forbidden}
    end
  end

  def authorize(_, _, _), do: {:error, :forbidden}

  defp role_allowed?(:viewer, "getMetrics", :viewer), do: true
  defp role_allowed?(_, "getMetrics", _), do: false
  defp role_allowed?(role, _, minimum), do: @rank[role] >= @rank[minimum]

  defp capture_allowed?(%{role: :administrator}, _, _), do: true

  defp capture_allowed?(_, "startCapture", context),
    do: Map.get(context, :capture_mode, :masked) == :masked

  defp capture_allowed?(%{user_id: user}, "stopCapture", context),
    do: context[:owner_id] == user and context[:capture_mode] == :masked

  defp capture_allowed?(_, _, _), do: true
end
