defmodule Packages.SessionHost do
  @moduledoc """
  Browser-free development adapter. Each domain binds one trusted local
  caller to a private recipient, one store and a fixed protected counter.
  Keep the handle local. Always close it when the session domain is retired.
  """
  use GenServer
  alias Ternlo.SessionPrimitives, as: P
  @freshness :"packages.freshness"
  @defaults %{idle_ms: 10_000, absolute_ms: 60_000}
  @opaque domain :: {pid(), reference()}
  @type policy :: %{idle_ms: pos_integer(), absolute_ms: pos_integer()}

  def version, do: {:session_host, 1}

  @doc "Open a private domain. Policy durations are elapsed milliseconds."
  @spec open(:memory | :ets, policy()) :: {:ok, domain()} | :denied | :unavailable
  def open(store, policy \\ @defaults) do
    key = make_ref()

    case GenServer.start(__MODULE__, {self(), key, store, policy, :live}) do
      {:ok, pid} -> {:ok, {pid, key}}
      {:error, :denied} -> :denied
      _ -> :unavailable
    end
  end

  defp compatible? do
    required = [
      version: 0,
      open: 2,
      now: 1,
      deadline: 2,
      stage: 2,
      collect: 3,
      present: 3,
      invalidate: 1
    ]

    Code.ensure_loaded?(P) and
      Enum.all?(required, fn {f, a} -> function_exported?(P, f, a) end) and
      P.version() == version() and Code.ensure_loaded?(@freshness) and
      function_exported?(@freshness, :current, 5)
  end

  for action <- [:issue, :collect, :rotate, :revoke, :logout, :effects, :close] do
    def unquote(action)(host), do: call(host, unquote(action))
  end

  # Generated code runs in the consumer process. The owner alone has
  # the credential, the real record and the right to commit the counter.
  def verify(host) do
    case call(host, :verify) do
      {:projection, id, observed, stored, times, now} ->
        if @freshness.current(observed, stored, "active", times, now) == true and is_reference(id),
          do: {:ok, id},
          else: :denied

      error ->
        error
    end
  end

  def consume(host, operation) when is_reference(operation), do: call(host, {:consume, operation})
  def consume(_, _), do: :denied

  def receipt(host, operation) when is_reference(operation), do: call(host, {:receipt, operation})
  def receipt(_, _), do: :denied

  # This client is bound to one launcher process. On an ambiguous result
  # it can only inspect the original receipt or dispose of the domain.
  defp call({pid, key}, action)
       when is_pid(pid) and node(pid) == node() and pid != self() and is_reference(key) do
    cond do
      not Process.alive?(pid) ->
        :unavailable

      Process.get({__MODULE__, key}) == :unknown and
        action not in [:effects, :close] and not match?({:receipt, _}, action) ->
        :denied

      true ->
        reply =
          GenServer.call(pid, {key, action, System.monotonic_time(:millisecond) + 2000}, 2000)

        if reply == :unknown and not match?({:receipt, _}, action), do: quarantine(key)
        if action == :close, do: Process.delete({__MODULE__, key})
        reply
    end
  catch
    :exit, _ -> quarantine(key)
  end

  defp call(_, _), do: :denied

  defp quarantine(key) do
    Process.put({__MODULE__, key}, :unknown)
    :unknown
  end

  @impl true
  def init({caller, key, store, %{idle_ms: idle, absolute_ms: absolute} = policy, mode})
      when store in [:memory, :ets] and map_size(policy) == 2 and
             is_integer(idle) and is_integer(absolute) and idle > 0 and idle <= absolute do
    if compatible?() do
      start_domain(caller, key, store, policy, mode)
    else
      {:stop, :unavailable}
    end
  end

  def init(_), do: {:stop, :denied}

  # A separate, explicitly selected test domain can bind a private local
  # recipient at startup. A running domain can never switch recipients.
  defp start_domain(caller, key, store, policy, {:offline, recipient, channel, proof, clock})
       when is_pid(recipient) and node(recipient) == node() and recipient != caller and
              is_reference(channel) and is_pid(proof) and node(proof) == node() and
              proof != recipient do
    with {:ok, s} <- bind_domain(caller, key, store, policy, :offline, recipient, channel) do
      state =
        Map.merge(s, %{
          proof: proof,
          proof_monitor: Process.monitor(proof),
          clock: clock
        })

      row =
        Map.merge(load(s), %{
          entries: [],
          permission: 1,
          form: nil,
          grant: nil,
          attempt: nil,
          unresolved: nil
        })

      {:ok, save(state, row)}
    end
  end

  defp start_domain(caller, key, store, policy, mode)
       when mode == :live or
              (is_tuple(mode) and tuple_size(mode) == 2 and elem(mode, 0) == :fixture) do
    channel = make_ref()
    owner = self()

    recipient =
      spawn_link(fn ->
        :erlang.process_flag(:sensitive, true)
        transport(owner, channel, Process.monitor(owner), nil)
      end)

    bind_domain(caller, key, store, policy, mode, recipient, channel)
  end

  defp start_domain(_, _, _, _, _), do: {:stop, :denied}

  defp bind_domain(caller, key, store, policy, mode, recipient, channel) do
    :erlang.process_flag(:sensitive, true)
    monitor = Process.monitor(caller)
    recipient_monitor = if mode == :offline, do: Process.monitor(recipient)

    case P.open(recipient, channel) do
      {:ok, cap} ->
        db = if store == :ets, do: :ets.new(:sessions, [:private]), else: :memory

        state = %{
          caller: caller,
          key: key,
          monitor: monitor,
          cap: cap,
          mode: mode,
          db: db,
          policy: policy,
          recipient: recipient,
          recipient_monitor: recipient_monitor,
          channel: channel
        }

        {:ok, save(state, %{session: nil, pending: nil, receipt: nil, effects: 0, generation: 0})}

      _ ->
        {:stop, :unavailable}
    end
  end

  # The transport holds the delivered bytes, never an index into the provider.
  defp transport(owner, channel, monitor, token) do
    receive do
      {^channel, :deliver, ^owner, nonce, <<_::256>> = bytes} ->
        send(owner, {nonce, :collected})
        transport(owner, channel, monitor, bytes)

      {^channel, :present, ^owner, nonce} ->
        send(owner, {nonce, token})
        transport(owner, channel, monitor, token)

      {^channel, :forget, ^owner} ->
        transport(owner, channel, monitor, nil)

      {:DOWN, ^monitor, :process, ^owner, _} ->
        :ok
    end
  end

  @impl true
  def format_status(_), do: %{state: :redacted}
  @impl true
  def handle_info({:DOWN, m, :process, _, _}, %{monitor: m} = s), do: {:stop, :normal, s}

  def handle_info({:DOWN, m, :process, pid, _}, %{recipient_monitor: m, recipient: pid} = s),
    do: {:stop, :normal, s}

  def handle_info({:DOWN, m, :process, pid, _}, %{proof_monitor: m, proof: pid} = s),
    do: {:noreply, %{s | proof: nil}}

  def handle_info(_, s), do: {:noreply, s}

  @impl true
  def handle_call({key, action, limit}, {caller, _}, %{caller: caller, key: key} = s) do
    if action == :close do
      {:stop, :normal, :ok, s}
    else
      deadline = P.deadline(s.cap, limit)
      now = admission_time(s, action)

      cond do
        not is_integer(deadline) or not is_integer(now) ->
          reject_request(action, s, :unavailable)

        now >= deadline or not Process.alive?(caller) ->
          reject_request(action, s, :denied)

        s.mode == :offline and action == {:board, {:interrupt, :restore}} ->
          online = Map.drop(s, [:offline, :fault])
          {:reply, :ok, save(online, clear_form(load(online)))}

        s.mode == :offline and match?(%{offline: true}, s) ->
          {:reply, :unavailable, s}

        s.mode == :offline and match?({:board, _}, action) ->
          {:board, command} = action
          board(command, s, load(s), limit)

        true ->
          request(action, s, deadline)
      end
    end
  end

  def handle_call(_, _, s), do: {:reply, :denied, s}

  defp admission_time(%{mode: :offline} = s, {:board, {:interrupt, :restore}}), do: P.now(s.cap)
  defp admission_time(%{fault: :clock}, action) when action != :provider_up, do: :unavailable
  defp admission_time(s, _), do: P.now(s.cap)

  # A spent request cannot be retried with a fresh deadline. A delayed
  # duplicate must never cancel a newer verification. Offline recovery
  # already drops pending authority before the store reopens.
  defp reject_request({:consume, id}, s, reason) do
    case load(s) do
      %{pending: {^id, _, _, _, _}} = row -> discard_pending(s, row, reason)
      _ -> {:reply, reason, s}
    end
  end

  defp reject_request(action, s, :unavailable)
       when action in [:verify, :rotate, :logout, :revoke] do
    case load(s) do
      :unavailable -> {:reply, :unavailable, s}
      row -> discard_pending(s, row, :unavailable)
    end
  end

  defp reject_request(_, s, reason), do: {:reply, reason, s}

  defp discard_pending(s, %{pending: nil}, reason), do: {:reply, reason, s}
  defp discard_pending(s, row, reason), do: {:reply, reason, save(s, %{row | pending: nil})}

  # The primitive nonce carries no request ID. This marker and the one
  # following challenge are sent by the same owner, in that order.
  defp request({:session, ref, :collect}, %{mode: :offline} = s, deadline)
       when is_reference(ref) do
    send(s.recipient, {s.channel, :begin, self(), ref, :collect})
    dispatch(:collect, load(s), s, deadline)
  end

  defp request({:visit, ref, purpose}, %{mode: :offline} = s, deadline)
       when is_reference(ref) and purpose in [:read, :form, :post] do
    # An expired commit may never reach the owner. Retire its authority
    # on the next admission without disturbing an unresolved receipt.
    now = System.monotonic_time(:millisecond)

    s =
      case load(s) do
        %{attempt: {_, _, limit, _, _}} = stale when limit <= now -> save(s, clear_form(stale))
        _ -> s
      end

    row = load(s)

    if match?(%{status: :active}, row.session) do
      send(s.recipient, {s.channel, :begin, self(), ref, :verify})
      {:reply, result, next} = dispatch(:verify, row, s, deadline)

      grant =
        case result do
          {:projection, id, generation, _, _, _}
          when is_reference(id) and purpose != :read and is_nil(row.attempt) and
                 is_nil(row.unresolved) ->
            {ref, id, purpose, generation, deadline}

          _ ->
            nil
        end

      {:reply, result, save(next, %{load(next) | grant: grant})}
    else
      {:reply, :no_session, s}
    end
  end

  # A greeting may inspect membership, never authorize the counter.
  defp request(action, %{mode: :offline} = s, _)
       when action not in [:issue, :revoke, :effects],
       do: {:reply, :denied, s}

  # The synthetic outage is outside the row. Recovery reopens the same store.
  defp request(:store_up, %{offline: true, mode: {:fixture, _}} = s, _) do
    online = Map.delete(s, :offline)
    # Drop pre-outage authority before any queued call can see the reopened row.
    {:reply, :ok, save(online, %{load(online) | pending: nil})}
  end

  defp request(action, s, deadline) do
    case load(s) do
      :unavailable -> {:reply, :unavailable, s}
      row -> dispatch(action, row, s, deadline)
    end
  end

  defp save(%{db: :memory} = s, row), do: Map.put(s, :row, row)

  defp save(s, row) do
    true = :ets.insert(s.db, {:state, row})
    s
  end

  defp load(%{offline: true}), do: :unavailable
  defp load(%{db: :memory} = s), do: s.row
  defp load(s), do: :ets.lookup_element(s.db, :state, 2)

  # Observe time even on a denial. Rollback cannot resurrect expired state.
  defp tick(s) do
    now =
      case s.mode do
        :live ->
          P.now(s.cap)

        :offline ->
          case s.clock do
            :live -> P.now(s.cap)
            {:test, clock} -> :atomics.get(clock, 1)
          end

        {:fixture, :live} ->
          P.now(s.cap)

        {:fixture, {:test, clock}} ->
          :atomics.get(clock, 1)

        {:fixture, {:test_step, clock}} ->
          :atomics.exchange(clock, 1, :atomics.get(clock, 2))
      end

    previous = Process.get(:last_session_tick, 0)

    if is_integer(now) and is_integer(previous) and now >= previous do
      Process.put(:last_session_tick, now)
      now
    else
      Process.put(:last_session_tick, :invalid)
      -1
    end
  end

  defp within_lifetime?(session, now) do
    session.last <= now and now < session.idle and now < session.absolute
  end

  defp current?(%{status: :active} = session, now), do: within_lifetime?(session, now)
  defp current?(_, _), do: false

  defp forget(s), do: send(s.recipient, {s.channel, :forget, self()})

  defp clear_session(s, row) do
    forget(s)
    :ok = P.invalidate(s.cap)
    row = if s.mode == :offline, do: clear_form(row), else: row
    save(s, %{row | session: nil, pending: nil})
  end

  # Fixed faults replace only the selected provider result in this synthetic domain.
  defp stage(%{fault: :stage}, _), do: :unavailable
  defp stage(s, deadline), do: P.stage(s.cap, deadline)

  defp present(%{fault: :present}, _, _), do: :unavailable
  defp present(s, slot, deadline), do: P.present(s.cap, slot, deadline)

  defp dispatch({:provider_down, point}, _, %{mode: {:fixture, _}} = s, _)
       when point in [:stage, :present, :clock],
       do: {:reply, :ok, Map.put(s, :fault, point)}

  defp dispatch(:provider_up, _, %{mode: {:fixture, _}} = s, _),
    do: {:reply, :ok, Map.delete(s, :fault)}

  defp dispatch(:store_down, _, %{mode: {:fixture, _}} = s, _),
    do: {:reply, :ok, Map.put(s, :offline, true)}

  defp dispatch(:drop_ack, _, %{mode: {:fixture, _}} = s, _),
    do: {:reply, :ok, Map.put(s, :drop_ack, true)}

  defp dispatch(:effects, row, s, _), do: {:reply, row.effects, s}

  defp dispatch({:receipt, id}, row, s, _) do
    {:reply, if(is_reference(id) and row.receipt == id, do: :committed, else: :unknown), s}
  end

  defp dispatch(:revoke, row, s, _) do
    {:reply, :ok, clear_session(s, row)}
  end

  defp dispatch(action, row, s, deadline) when action in [:issue, :rotate] do
    now = tick(s)

    permission =
      cond do
        now < 0 ->
          :denied

        action == :issue and row.session == nil ->
          :ok

        action == :rotate and current?(row.session, now) ->
          present(s, row.session.slot, deadline)

        true ->
          :denied
      end

    with :ok <- permission,
         {:ok, slot} <- stage(s, deadline) do
      forget(s)
      # The serialized owner keeps the original row stable across both waits.
      # Successful staging replaces its verifier, so a late commit must clear both.
      committed_at = tick(s)

      if committed_at >= 0 and (action == :issue or current?(row.session, committed_at)) and
           Process.alive?(s.caller) and P.now(s.cap) < deadline do
        absolute =
          if action == :issue, do: committed_at + s.policy.absolute_ms, else: row.session.absolute

        session = %{
          slot: slot,
          status: :pending,
          generation: row.generation + 1,
          last: committed_at,
          idle: min(committed_at + s.policy.idle_ms, absolute),
          absolute: absolute,
          delivery: deadline
        }

        {:reply, :ok,
         save(s, %{row | session: session, generation: row.generation + 1, pending: nil})}
      else
        {:reply, :denied, clear_session(s, row)}
      end
    else
      :unavailable -> discard_pending(s, row, :unavailable)
      error -> {:reply, error, s}
    end
  end

  defp dispatch(:collect, %{session: %{status: :pending} = session} = row, s, deadline) do
    limit = min(session.delivery, deadline)

    with true <- within_lifetime?(session, tick(s)),
         :ok <- P.collect(s.cap, session.slot, limit),
         true <- within_lifetime?(session, tick(s)) and P.now(s.cap) < limit do
      {:reply, :ok, save(s, %{row | session: %{session | status: :active}})}
    else
      error ->
        {:reply, if(error == false, do: :denied, else: error), clear_session(s, row)}
    end
  end

  defp dispatch(action, %{session: %{status: :active} = session} = row, s, deadline)
       when action in [:verify, :logout] do
    case present(s, session.slot, deadline) do
      :ok when action == :logout ->
        dispatch(:revoke, row, s, deadline)

      :ok ->
        now = tick(s)
        times = {session.last, session.idle, session.absolute}

        {id, pending} =
          if current?(session, now) and session.generation == row.generation and
               P.now(s.cap) < deadline do
            id = make_ref()
            {id, {id, session.slot, row.generation, deadline, now}}
          else
            {nil, nil}
          end

        pending = if s.mode == :offline, do: nil, else: pending
        view = {:projection, id, session.generation, row.generation, times, now}
        {:reply, view, save(s, %{row | pending: pending})}

      error ->
        discard_pending(s, row, error)
    end
  end

  # One fixed effect. No provider calls or application callbacks between
  # the commit checks and replacement of the complete row.
  defp dispatch(
         {:consume, id},
         %{
           pending: {id, slot, generation, until, seen},
           generation: generation,
           session: %{slot: slot} = session
         } = row,
         s,
         deadline
       ) do
    now = tick(s)

    if now >= seen and current?(session, now) and Process.alive?(s.caller) and
         P.now(s.cap) < min(until, deadline) do
      renewed = %{session | last: now, idle: min(now + s.policy.idle_ms, session.absolute)}
      next = %{row | session: renewed, pending: nil, receipt: id, effects: row.effects + 1}
      committed = save(s, next)
      # Exercise the real caller quarantine after a completed fixture write.
      case committed do
        %{drop_ack: true} -> {:reply, :unknown, Map.delete(committed, :drop_ack)}
        _ -> {:reply, :committed, committed}
      end
    else
      {:reply, :denied, save(s, %{row | pending: nil})}
    end
  end

  defp dispatch(_, _, s, _), do: {:reply, :denied, s}

  # Fixed offline composition. Only this owner can replace the board row.
  defp clear_form(row), do: %{row | form: nil, attempt: nil, grant: nil}

  defp board({:interrupt, :store_down}, s, _, _),
    do: {:reply, :ok, Map.put(s, :offline, true)}

  defp board({:interrupt, :provider_down}, s, _, _),
    do: {:reply, :ok, Map.put(s, :fault, :clock)}

  defp board(:board, s, row, _), do: {:reply, Enum.reverse(row.entries), s}

  defp board({:interrupt, :permission}, s, row, _),
    do: {:reply, :ok, save(s, %{row | permission: row.permission + 1})}

  # Leave the prepared row intact so commit must detect the loss.
  defp board({:interrupt, :proof_loss}, s, _, limit) do
    {:reply, proof_call(s, :retire, make_ref(), limit), %{s | proof: nil}}
  end

  # Looking up a receipt cannot prove its reply reached the coordinator.
  defp board({:reconcile, id}, s, %{receipt: {id, _}}, _) when is_reference(id),
    do: {:reply, :committed, s}

  defp board({:acknowledge, id}, s, %{receipt: {id, _}} = row, _) when is_reference(id),
    do: {:reply, :ok, save(s, %{row | unresolved: nil})}

  defp board({:reconcile, _}, s, _, _), do: {:reply, :unknown, s}

  defp board({:cancel, id, ref}, s, %{attempt: {id, ref, _, _, _}} = row, _),
    do: {:reply, :ok, save(s, clear_form(row))}

  defp board({:cancel, id, ref}, s, %{receipt: {id, ref}}, _) when is_reference(id),
    do: {:reply, :committed, s}

  defp board(
         {:continue, ref, op, intent},
         s,
         %{
           grant: {ref, op, purpose, generation, deadline},
           generation: generation,
           attempt: nil,
           unresolved: nil,
           permission: 1
         } = row,
         limit
       ) do
    row = %{row | grant: nil}
    s = save(s, row)

    if deadline == P.deadline(s.cap, limit) and live?(s, row, limit, tick(s)) do
      case {purpose, intent} do
        {:form, {:form, mode}} when mode in [:publish, :cancel, :reject_handoff] ->
          stage_form(s, row, ref, limit, mode)

        {:post, {:post, input, text}} ->
          prepare_post(s, row, ref, limit, input, text)

        _ ->
          {:reply, :denied, s}
      end
    else
      {:reply, :denied, s}
    end
  end

  defp board(
         {:commit, id, ref},
         s,
         %{attempt: {id, ref, limit, text, slot}, form: %{id: id, slot: slot}, unresolved: nil} =
           row,
         limit
       ) do
    now = tick(s)

    if valid_form?(s, row, limit, now) do
      session = %{
        row.session
        | last: now,
          idle: min(now + s.policy.idle_ms, row.session.absolute)
      }

      next = %{
        clear_form(row)
        | entries: [text | row.entries],
          effects: row.effects + 1,
          session: session,
          receipt: {id, ref},
          unresolved: id
      }

      {:reply, :committed, save(s, next)}
    else
      {:reply, :denied, save(s, clear_form(row))}
    end
  end

  defp board(_, s, _, _), do: {:reply, :denied, s}

  defp live?(s, row, limit, now) do
    current?(row.session, now) and row.permission == 1 and
      Process.alive?(s.caller) and Process.alive?(s.recipient) and
      is_pid(s.proof) and Process.alive?(s.proof) and System.monotonic_time(:millisecond) < limit
  end

  defp valid_form?(s, row, limit, now) do
    form = row.form

    form != nil and form.owner == s.proof and form.generation == row.generation and
      form.permission == row.permission and now < form.expires and live?(s, row, limit, now)
  end

  defp stage_form(s, row, ref, limit, mode) do
    # Never restore an old slot after attempting replacement.
    row = clear_form(row)
    s = save(s, row)

    with {:staged, slot} <- proof_call(s, :stage, ref, limit),
         now = tick(s),
         true <- live?(s, row, limit, now),
         :ok <- proof_call(s, mode, ref, limit),
         true <- live?(s, row, limit, tick(s)) do
      form = %{
        id: make_ref(),
        owner: s.proof,
        slot: slot,
        generation: row.generation,
        permission: row.permission,
        expires: min(now + 30_000, min(row.session.idle, row.session.absolute))
      }

      {:reply, {:ok, form.id}, save(s, %{row | form: form})}
    else
      _ -> retire_proof(s, row)
    end
  end

  defp prepare_post(s, row, ref, limit, input, text) do
    with true <- valid_form?(s, row, limit, tick(s)),
         :ok <- proof_call(s, {:present, row.form.slot, input}, ref, limit),
         true <-
           is_binary(text) and byte_size(text) <= 1024 and String.valid?(text) and
             String.trim(text) != "" and length(String.to_charlist(text)) <= 120,
         true <- row.effects < 32,
         true <- valid_form?(s, row, limit, tick(s)) do
      id = row.form.id

      {:reply, {:ok, {id, ref, limit}},
       save(s, %{row | attempt: {id, ref, limit, text, row.form.slot}})}
    else
      :unavailable -> retire_proof(s, row)
      _ -> {:reply, :denied, s}
    end
  end

  defp proof_call(s, command, ref, limit) do
    case limit - System.monotonic_time(:millisecond) do
      left when left in 1..2000 -> GenServer.call(s.proof, {command, ref, limit}, left)
      _ -> :unavailable
    end
  catch
    :exit, _ -> :unavailable
  end

  defp retire_proof(s, row) do
    # A pending handoff may outlive the deadline. Never reuse that owner.
    if is_pid(s.proof), do: send(s.proof, {:discard, self()})
    {:reply, :unavailable, save(%{s | proof: nil}, clear_form(row))}
  end
end
