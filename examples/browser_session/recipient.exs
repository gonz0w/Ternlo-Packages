defmodule Packages.OfflineRecipient do
  @moduledoc false
  use GenServer

  # The synthetic client keeps its cookie jar private. An armed request
  # owns a single input or delivery slot. Only the client chooses bytes.
  def init(caller) do
    :erlang.process_flag(:sensitive, true)
    Process.monitor(caller)
    {:ok, %{caller: caller, active: nil, current: nil, previous: nil}}
  end

  def format_status(_), do: %{state: :redacted}

  def handle_call({:bind, owner, channel}, {caller, _}, %{caller: caller} = s)
      when not is_map_key(s, :owner) do
    Process.monitor(owner)
    {:reply, :ok, Map.merge(s, %{owner: owner, channel: channel})}
  end

  def handle_call({:arm, ref, purpose, until}, {caller, _}, %{caller: caller, active: nil} = s)
      when is_reference(ref) and purpose in [:deliver, :missing, :wrong, :current, :previous] do
    input =
      case purpose do
        :current -> s.current
        :previous -> s.previous
        :wrong -> <<0::256>>
        _ -> nil
      end

    action = if purpose == :deliver, do: :collect, else: :verify
    {:reply, {:ready, ref}, %{s | active: {:armed, ref, action, until, input}}}
  end

  # A revoked session has no verifier. No challenge was issued.
  def handle_call(
        {:no_session, ref},
        {caller, _},
        %{caller: caller, active: {:armed, ref, :verify, _, _}} = s
      ) do
    {:reply, {:cleared, ref}, %{s | active: nil}}
  end

  def handle_call(
        {:finish, ref},
        {caller, _},
        %{caller: caller, active: {:done, ref, until, output}} = s
      ) do
    if System.monotonic_time(:millisecond) < until do
      next = if output, do: %{s | previous: s.current, current: output}, else: s
      {:reply, {:cleared, ref}, %{next | active: nil}}
    else
      {:stop, :normal, :unavailable, s}
    end
  end

  def handle_call(
        {:reject_handoff, ref},
        {caller, _},
        %{caller: caller, active: {:done, ref, _, _}} = s
      ),
      do: {:stop, :normal, :unavailable, s}

  def handle_call(_, _, s), do: {:stop, :normal, :unavailable, s}

  def handle_info(
        {channel, :begin, owner, ref, action},
        %{channel: channel, owner: owner, active: {:armed, ref, action, until, input}} = s
      ) do
    {:noreply, %{s | active: {:waiting, ref, action, until, input}}}
  end

  def handle_info(
        {channel, :deliver, owner, nonce, <<_::256>> = bytes},
        %{channel: channel, owner: owner, active: {:waiting, ref, :collect, until, nil}} = s
      ) do
    # Acknowledge private staging, not publication. The caller waits for
    # the owner to recheck collection before it sends the finish message.
    send(owner, {nonce, :collected})
    {:noreply, %{s | active: {:done, ref, until, bytes}}}
  end

  def handle_info(
        {channel, :present, owner, nonce},
        %{channel: channel, owner: owner, active: {:waiting, ref, :verify, until, input}} = s
      ) do
    send(owner, {nonce, if(System.monotonic_time(:millisecond) < until, do: input)})
    {:noreply, %{s | active: {:done, ref, until, nil}}}
  end

  # Clearing a verifier on the server does not delete a client's stale cookie.
  def handle_info({channel, :forget, owner}, %{channel: channel, owner: owner} = s),
    do: {:noreply, s}

  # Lost peer, unexpected, late or duplicate challenge. Never re-arm.
  def handle_info(_, s), do: {:stop, :normal, s}
end
