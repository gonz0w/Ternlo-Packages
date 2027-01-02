defmodule Packages.OfflineSession do
  @moduledoc "One synthetic coordinator and one private request recipient. No network."
  alias Packages.{OfflineRecipient, SessionHost}
  @freshness :"packages.freshness"

  def open(store, clock \\ :live) do
    channel = make_ref()
    key = make_ref()
    policy = %{idle_ms: 45_000, absolute_ms: 60_000}
    {:ok, client} = GenServer.start(OfflineRecipient, self())

    {:ok, proof} = GenServer.start(Packages.OfflineProof, self())

    case GenServer.start(
           SessionHost,
           {self(), key, store, policy, {:offline, client, channel, proof, clock}}
         ) do
      {:ok, owner} ->
        :ok = GenServer.call(proof, {:bind, owner})
        :ok = GenServer.call(client, {:bind, owner, channel})
        {:ok, {owner, key, client}}

      _ ->
        GenServer.stop(proof)
        GenServer.stop(client)
        :unavailable
    end
  end

  def close({owner, key, _} = domain) do
    result = SessionHost.close({owner, key})
    if result == :ok or not Process.alive?(owner), do: Process.delete(fence(domain))
    result
  end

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

  def greeting(domain, input, until \\ deadline()), do: visit(domain, input, :read, until)

  def form(domain, cookie, mode \\ :publish) when mode in [:publish, :cancel, :reject_handoff],
    do: visit(domain, cookie, {:form, mode}, deadline())

  def prepare(domain, cookie, proof, message, until \\ deadline())

  def prepare(domain, cookie, proof, message, until)
      when proof in [:current, :wrong, :missing, :previous] and is_binary(message) and
             byte_size(message) <= 1024,
      do: visit(domain, cookie, {:post, proof, message}, until)

  def prepare(_, _, _, _, _), do: :denied

  def board(domain), do: command(domain, :board)

  def receipt(domain, id, mode \\ :reply) when mode in [:reply, :drop_ack_reply] do
    until = deadline()

    case command(domain, {:reconcile, id}, until) do
      :committed -> acknowledge(domain, id, until, mode)
      status -> status
    end
  end

  def interrupt(domain, :revoke), do: revoke(domain)
  def interrupt(domain, event), do: command(domain, {:interrupt, event})
  def cancel(domain, {id, ref, _}), do: command(domain, {:cancel, id, ref})

  def commit(domain, {id, ref, until}, mode \\ :reply) do
    if pending?(domain) do
      :denied
    else
      # Only the bound coordinator knows whether a definitive reply arrived.
      # An expired queue entry may leave no evidence at the owner.
      Process.put(fence(domain), id)

      case command(domain, {:commit, id, ref}, until) do
        :unknown ->
          :unknown

        :committed when mode == :drop_reply ->
          :unknown

        :committed ->
          acknowledge(domain, id, until)

        status ->
          Process.delete(fence(domain))
          status
      end
    end
  end

  defp fence({owner, key, _}), do: {__MODULE__, owner, key}
  defp pending?(domain), do: Process.get(fence(domain)) != nil

  defp acknowledge(domain, id, until, mode \\ :reply) do
    # Simulate losing the reply after the owner has acknowledged the receipt.
    reply = command(domain, {:acknowledge, id}, until)
    observed = if mode == :drop_ack_reply and reply == :ok, do: :unknown, else: reply

    case observed do
      :ok ->
        if Process.get(fence(domain)) == id, do: Process.delete(fence(domain))
        :committed

      _ ->
        :unknown
    end
  end

  defp command({owner, key, _}, action, until \\ deadline()) do
    case until - System.monotonic_time(:millisecond) do
      left when left in 1..2000 -> GenServer.call(owner, {key, {:board, action}, until}, left)
      _ -> :denied
    end
  catch
    :exit, _ -> :unknown
  end

  defp visit(domain, input, intent, until)
       when input in [:current, :missing, :wrong, :previous] do
    if intent != :read and pending?(domain) do
      :denied
    else
      present(domain, input, intent, until)
    end
  end

  defp present({owner, key, client} = domain, input, intent, until) do
    ref = make_ref()
    purpose = if is_tuple(intent), do: elem(intent, 0), else: intent

    with {:ready, ^ref} <- invoke(client, {:arm, ref, input, until}, until),
         result = invoke(owner, {key, {:visit, ref, purpose}, until}, until),
         finish = if(result in [:no_session, :unavailable], do: :no_session, else: :finish),
         {:cleared, ^ref} <- invoke(client, {finish, ref}, until) do
      case result do
        {:projection, id, observed, stored, times, now} ->
          if is_reference(id) and @freshness.current(observed, stored, "active", times, now) and
               System.monotonic_time(:millisecond) < until do
            case intent do
              :read -> :member
              _ -> command(domain, {:continue, ref, id, intent}, until)
            end
          else
            :guest
          end

        :unavailable ->
          :unavailable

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
