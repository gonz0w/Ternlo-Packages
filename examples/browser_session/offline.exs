defmodule Packages.OfflineSession do
  @moduledoc "One synthetic coordinator and one private request recipient. No network."
  alias Packages.{OfflineRecipient, SessionHost}
  @freshness :"packages.freshness"

  def open(store) do
    channel = make_ref()
    key = make_ref()
    policy = %{idle_ms: 10_000, absolute_ms: 60_000}
    {:ok, client} = GenServer.start(OfflineRecipient, self())

    case GenServer.start(SessionHost, {self(), key, store, policy, {:offline, client, channel}}) do
      {:ok, owner} ->
        :ok = GenServer.call(client, {:bind, owner, channel})
        {:ok, {owner, key, client}}

      _ ->
        GenServer.stop(client)
        :unavailable
    end
  end

  def close({owner, key, _}), do: SessionHost.close({owner, key})
  def effects({owner, key, _}), do: SessionHost.effects({owner, key})
  def revoke({owner, key, _}), do: SessionHost.revoke({owner, key})

  def setup({owner, key, client} = domain, mode \\ :publish) do
    until = deadline()

    with :ok <- invoke(owner, {key, :issue, until}, until),
         ref = make_ref(),
         {:ready, ^ref} <- invoke(client, {:arm, ref, :deliver, until}, until),
         :ok <- invoke(owner, {key, {:session, ref, :collect}, until}, until),
         false <- mode == :cancel,
         finish = if(mode == :publish, do: :finish, else: :reject_handoff),
         {:cleared, ^ref} <- invoke(client, {finish, ref}, until) do
      :ok
    else
      _ -> discard(domain)
    end
  end

  def greeting({owner, key, client} = domain, input, until \\ deadline())
      when input in [:current, :missing, :wrong, :previous] do
    ref = make_ref()

    with {:ready, ^ref} <- invoke(client, {:arm, ref, input, until}, until),
         result = invoke(owner, {key, {:session, ref, :verify}, until}, until),
         finish = if(result == :no_session, do: :no_session, else: :finish),
         {:cleared, ^ref} <- invoke(client, {finish, ref}, until) do
      case result do
        {:projection, id, observed, stored, times, now} ->
          if is_reference(id) and @freshness.current(observed, stored, "active", times, now) and
               System.monotonic_time(:millisecond) < until, do: :member, else: :guest

        status when status in [:denied, :no_session] ->
          :guest

        _ ->
          discard(domain)
      end
    else
      _ -> discard(domain)
    end
  end

  defp deadline, do: System.monotonic_time(:millisecond) + 2_000

  defp invoke(pid, message, until) do
    case until - System.monotonic_time(:millisecond) do
      left when left in 1..2000 -> GenServer.call(pid, message, left)
      _ -> :unavailable
    end
  catch
    :exit, _ -> :unavailable
  end

  defp discard({_, _, client}) do
    send(client, :discard)
    :unavailable
  end
end
