defmodule Packages.OfflineProof do
  @moduledoc "Separate verifier slot. No session handle, store, or board authority."
  use GenServer
  alias Ternlo.SessionPrimitives, as: P
  alias Packages.OfflineRecipient

  def init(coordinator) do
    :erlang.process_flag(:sensitive, true)
    Process.monitor(coordinator)
    {:ok, %{coordinator: coordinator}}
  end

  def format_status(_), do: %{state: :redacted}

  def handle_call({:bind, owner}, {pid, _}, %{coordinator: pid} = s)
      when not is_map_key(s, :owner) do
    Process.monitor(owner)
    channel = make_ref()
    {:ok, client} = GenServer.start(OfflineRecipient, self())
    Process.monitor(client)
    :ok = GenServer.call(client, {:bind, self(), channel})

    case P.open(client, channel) do
      {:ok, cap} ->
        {:reply, :ok, %{owner: owner, client: client, channel: channel, cap: cap, staged: nil}}

      _ ->
        {:stop, :normal, :unavailable, s}
    end
  end

  def handle_call({:retire, _, _}, {pid, _}, %{owner: pid} = s),
    do: {:stop, :normal, :ok, s}

  def handle_call({command, ref, limit}, {pid, _}, %{owner: pid} = s) do
    deadline = P.deadline(s.cap, limit)

    case run(command, ref, limit, deadline, s) do
      {:ok, reply, next} -> {:reply, reply, next}
      _ -> {:stop, :normal, :unavailable, s}
    end
  catch
    :exit, _ -> {:stop, :normal, :unavailable, s}
  end

  def handle_call(_, _, s), do: {:reply, :denied, s}
  def handle_info({:discard, owner}, %{owner: owner} = s), do: {:stop, :normal, s}
  def handle_info({:DOWN, _, :process, _, _}, s), do: {:stop, :normal, s}
  def handle_info(_, s), do: {:noreply, s}

  defp run(:stage, ref, limit, deadline, %{staged: nil} = s) do
    with {:ok, slot} <- P.stage(s.cap, deadline),
         {:ready, ^ref} <- call(s, {:arm, ref, :deliver, limit}, limit),
         :ok <- begin_exchange(s, ref, :collect),
         :ok <- P.collect(s.cap, slot, deadline) do
      {:ok, {:staged, slot}, %{s | staged: {ref, limit}}}
    end
  end

  defp run(:cancel, ref, limit, _, %{staged: {ref, limit}}), do: :unavailable

  defp run(:reject_handoff, ref, limit, _, %{staged: {ref, limit}} = s) do
    call(s, {:reject_handoff, ref}, limit)
    :unavailable
  end

  defp run(:publish, ref, limit, _, %{staged: {ref, limit}} = s) do
    with {:cleared, ^ref} <- call(s, {:finish, ref}, limit) do
      {:ok, :ok, %{s | staged: nil}}
    end
  end

  defp run({:present, slot, source}, ref, limit, deadline, %{staged: nil} = s)
       when source in [:missing, :current, :previous, :wrong] do
    with {:ready, ^ref} <- call(s, {:arm, ref, source, limit}, limit),
         :ok <- begin_exchange(s, ref, :verify),
         result when result in [:ok, :denied] <- P.present(s.cap, slot, deadline),
         {:cleared, ^ref} <- call(s, {:finish, ref}, limit) do
      {:ok, result, s}
    end
  end

  defp run(_, _, _, _, _), do: :unavailable

  defp begin_exchange(s, ref, action) do
    send(s.client, {s.channel, :begin, self(), ref, action})
    :ok
  end

  defp call(s, action, limit) do
    case limit - System.monotonic_time(:millisecond) do
      ms when ms in 1..2000 -> GenServer.call(s.client, action, ms)
      _ -> :unavailable
    end
  end
end
