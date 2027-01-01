defmodule Packages.OfflineBoardTest do
  use ExUnit.Case
  alias Packages.OfflineSession, as: Web

  test "a later POST gets a new call budget without renewing the proof" do
    domains =
      for store <- [:memory, :ets] do
        {:ok, d} = Web.open(store)
        :ok = Web.setup(d)
        {:ok, _} = Web.form(d, :current)
        d
      end

    after_get = System.monotonic_time(:millisecond) + 2_001
    timer = :erlang.start_timer(after_get, self(), :post, abs: true)
    assert_receive {:timeout, ^timer, :post}, 4_000
    assert System.monotonic_time(:millisecond) >= after_get

    for d <- domains do
      {:ok, ticket} = Web.prepare(d, :current, :current, "later")
      assert Web.commit(d, ticket) == :committed
      assert Web.board(d) == ["later"]
      Web.close(d)
    end
  end

  for store <- [:memory, :ets] do
    @store store

    test "#{store}: form and session have independent slots and a single atomic effect" do
      {d, clock} = opened(@store)
      assert Web.form(d, :missing) == :guest
      assert {:ok, id} = Web.form(d, :current)
      assert Web.greeting(d, :current) == :member
      assert Web.prepare(d, :missing, :current, "hello") == :guest

      for proof <- [:missing, :wrong] do
        assert Web.prepare(d, :current, proof, "hello") == :denied
      end

      assert Web.board(d) == []
      :atomics.put(clock, 1, 2_001)
      assert {:ok, ticket} = Web.prepare(d, :current, :current, "hello")
      assert Web.board(d) == []
      assert Web.commit(d, ticket) == :committed
      assert Web.commit(d, ticket) == :denied
      assert Web.prepare(d, :current, :current, "another") == :denied
      assert Web.board(d) == ["hello"]
      assert Web.effects(d) == 1
      assert Web.receipt(d, id) == :committed
    end

    test "#{store}: new form replaces the old proof and exact expiry is terminal" do
      {d, clock} = opened(@store)
      {:ok, old} = Web.form(d, :current)
      {:ok, fresh} = Web.form(d, :current)
      refute old == fresh
      assert Web.prepare(d, :current, :previous, "old") == :denied
      :atomics.put(clock, 1, 29_999)
      assert {:ok, ticket} = Web.prepare(d, :current, :current, "new")
      :atomics.put(clock, 1, 30_000)
      assert Web.commit(d, ticket) == :denied
      assert Web.prepare(d, :current, :current, "new") == :denied
      assert Web.greeting(d, :current) == :member
      assert Web.board(d) == []
    end

    test "#{store}: cancellation, revocation and owner loss between prepare and commit" do
      for event <- [:cancel, :revoke, :permission, :proof_loss, :store_down, :provider_down] do
        {d, _} = opened(@store)
        {:ok, id} = Web.form(d, :current)
        {:ok, ticket} = Web.prepare(d, :current, :current, "never")
        :ok = if event == :cancel, do: Web.cancel(d, ticket), else: Web.interrupt(d, event)
        assert Web.commit(d, ticket) in [:unavailable, :denied]

        if event in [:store_down, :provider_down] do
          assert Web.form(d, :current) == :unavailable
          assert Web.board(d) == :unavailable
          assert Web.interrupt(d, :restore) == :ok
          assert Web.prepare(d, :current, :current, "never") == :denied
        end

        assert Web.commit(d, ticket) in [:unavailable, :denied]
        assert Web.board(d) == []
        assert Web.receipt(d, id) == :unknown
        Web.close(d)
      end
    end

    test "#{store}: invalid data cannot mutate and another domain cannot use the ticket" do
      {d, _} = opened(@store)
      {other, _} = opened(@store)
      {:ok, id} = Web.form(d, :current)

      for invalid <- [" ", <<255>>, String.duplicate("雪", 121), String.duplicate("a", 1025)] do
        assert Web.prepare(d, :current, :current, invalid) == :denied
      end

      {:ok, ticket} = Web.prepare(d, :current, :current, "雪")
      assert Web.commit(other, ticket) == :denied
      assert Web.board(other) == []
      assert Web.receipt(other, id) == :unknown
      assert Web.commit(d, ticket) == :committed
      assert Web.board(d) == ["雪"]
    end

    test "#{store}: only the bound request and original deadline can commit" do
      {d, _} = opened(@store)
      {:ok, id} = Web.form(d, :current)
      text = String.duplicate("雪", 120)
      {:ok, {^id, ref, until} = ticket} = Web.prepare(d, :current, :current, text)
      assert Web.commit(d, {id, make_ref(), until}) == :denied
      assert Web.commit(d, {id, ref, until - 1}) == :denied
      assert Web.cancel(d, {id, make_ref(), until}) == :denied
      assert Web.board(d) == []
      assert Web.commit(d, ticket) == :committed
      assert Web.board(d) == [text]
    end

    test "#{store}: queue expiry terminally releases a prepared submission" do
      {d, _} = opened(@store)
      {owner, key, _} = d
      {:ok, id} = Web.form(d, :current)
      until = System.monotonic_time(:millisecond) + 250
      {:ok, {^id, ref, ^until} = ticket} = Web.prepare(d, :current, :current, "late", until)
      :ok = :sys.suspend(owner, 1_000)

      request =
        try do
          request = :gen_server.send_request(owner, {key, {:board, {:commit, id, ref}}, until})
          timer = :erlang.start_timer(until, self(), :resume, abs: true)
          assert_receive {:timeout, ^timer, :resume}, 1_000
          request
        after
          :ok = :sys.resume(owner, 1_000)
        end

      assert {:reply, :denied} = :gen_server.receive_response(request, 1000)
      assert Web.commit(d, ticket) == :denied
      assert Web.receipt(d, id) == :unknown
      assert Web.board(d) == []
      assert {:ok, _} = Web.form(d, :current)
    end

    test "#{store}: a commit timeout is not a confirmed queue denial" do
      {{owner, _, _} = d, _} = opened(@store)
      {:ok, previous} = Web.form(d, :current)
      {:ok, first} = Web.prepare(d, :current, :current, "first")
      assert Web.commit(d, first) == :committed
      {:ok, id} = Web.form(d, :current)
      until = System.monotonic_time(:millisecond) + 250
      {:ok, ticket} = Web.prepare(d, :current, :current, "late", until)
      :ok = :sys.suspend(owner, 1_000)

      try do
        assert Web.commit(d, ticket) == :unknown
      after
        :ok = :sys.resume(owner, 1_000)
      end

      assert Web.receipt(d, id) == :unknown
      assert Web.receipt(d, previous) == :committed
      assert Web.commit(d, ticket) == :denied
      assert Web.greeting(d, :current) == :member
      assert Web.form(d, :current) == :denied
      assert Web.prepare(d, :current, :current, "retry") == :denied
      assert Web.board(d) == ["first"]
      :ok = Web.close(d)
    end

    test "#{store}: abandoning the reconciliation reply cannot release the receipt" do
      {{owner, key, _} = d, _} = opened(@store)
      {:ok, id} = Web.form(d, :current)
      {:ok, {^id, ref, until}} = Web.prepare(d, :current, :current, "first")
      :ok = :sys.suspend(owner, 1_000)

      try do
        # Exercise the owner directly so the coordinator's local restriction
        # cannot mask an early release by the receipt lookup.
        commit = :gen_server.send_request(owner, {key, {:board, {:commit, id, ref}}, until})
        assert :timeout = :gen_server.receive_response(commit, 0)
        lookup = :gen_server.send_request(owner, {key, {:board, {:reconcile, id}}, until})
        assert :timeout = :gen_server.receive_response(lookup, 0)
      after
        :ok = :sys.resume(owner, 1_000)
      end

      # A read from the same coordinator runs after the abandoned lookup.
      assert Web.board(d) == ["first"]
      assert Web.form(d, :current) == :denied
      assert Web.receipt(d, id) == :committed
      {:ok, _} = Web.form(d, :current)
      {:ok, next} = Web.prepare(d, :current, :current, "second")
      assert Web.commit(d, next) == :committed
      assert Web.board(d) == ["first", "second"]
    end

    test "#{store}: a lost acknowledgement reply keeps the coordinator blocked" do
      {{owner, key, _} = d, _} = opened(@store)
      {:ok, id} = Web.form(d, :current)
      {:ok, ticket} = Web.prepare(d, :current, :current, "first")
      assert Web.commit(d, ticket, :drop_reply) == :unknown

      # Split receipt lookup from acknowledgement to abandon only the latter reply.
      until = System.monotonic_time(:millisecond) + 2_000
      lookup = {key, {:board, {:reconcile, id}}, until}
      assert GenServer.call(owner, lookup, 1_000) == :committed
      :ok = :sys.suspend(owner, 1_000)

      try do
        ack = :gen_server.send_request(owner, {key, {:board, {:acknowledge, id}}, until})
        assert :timeout = :gen_server.receive_response(ack, 0)
      after
        :ok = :sys.resume(owner, 1_000)
      end

      # Only the owner has cleared its restriction. Give it a valid proof so
      # a missing proof cannot explain the coordinator's refusal to prepare.
      assert_owner_accepts_form(d)
      assert Web.form(d, :current) == :denied

      {other, _} = opened(@store)
      {:ok, unrelated} = Web.form(other, :current)
      {:ok, separate} = Web.prepare(other, :current, :current, "unrelated")
      assert Web.commit(other, separate) == :committed
      assert Web.receipt(other, unrelated) == :committed
      assert Web.receipt(d, unrelated) == :unknown
      :ok = Web.close(other)

      assert Web.form(d, :current) == :denied
      assert Web.prepare(d, :current, :current, "retry") == :denied
      assert Web.commit(d, ticket) == :denied
      assert Web.board(d) == ["first"]
      assert Web.effects(d) == 1

      assert Web.receipt(d, id) == :committed
      {:ok, fresh} = Web.form(d, :current)
      refute fresh == id
      {:ok, next} = Web.prepare(d, :current, :current, "second")
      assert Web.commit(d, next) == :committed
      assert Web.commit(d, next) == :denied
      assert Web.board(d) == ["first", "second"]
      assert Web.effects(d) == 2
      :ok = Web.close(d)
    end

    test "#{store}: previously issued proof cannot cross a new session" do
      {d, _} = opened(@store)
      {:ok, _} = Web.form(d, :current)
      :ok = Web.revoke(d)
      :ok = Web.setup(d)
      assert Web.prepare(d, :current, :current, "old") == :denied
      {:ok, _} = Web.form(d, :current)
      assert Web.prepare(d, :current, :previous, "old") == :denied
      assert Web.prepare(d, :previous, :current, "old") == :guest
      assert Web.board(d) == []
    end

    test "#{store}: new proof cannot extend idle or absolute expiry" do
      {d, clock} = opened(@store)
      :atomics.put(clock, 1, 40_000)
      {:ok, _} = Web.form(d, :current)
      :atomics.put(clock, 1, 45_000)
      assert Web.prepare(d, :current, :current, "late") == :guest
      assert Web.board(d) == []

      {d, clock} = opened(@store)
      :atomics.put(clock, 1, 40_000)
      {:ok, _} = Web.form(d, :current)
      {:ok, ticket} = Web.prepare(d, :current, :current, "valid")
      :committed = Web.commit(d, ticket)
      {:ok, _} = Web.form(d, :current)
      :atomics.put(clock, 1, 59_999)
      {:ok, late} = Web.prepare(d, :current, :current, "late")
      :atomics.put(clock, 1, 60_000)
      assert Web.commit(d, late) == :denied
      assert Web.board(d) == ["valid"]
    end

    test "#{store}: failed replacement cannot restore the prior proof" do
      for fault <- [:cancel, :reject_handoff] do
        {d, _} = opened(@store)
        {:ok, id} = Web.form(d, :current)
        assert Web.form(d, :current, fault) == :unavailable
        assert Web.prepare(d, :current, :current, "old") == :denied
        assert Web.receipt(d, id) == :unknown
        assert Web.board(d) == []
        Web.close(d)
      end
    end

    test "#{store}: recovery preserves unresolved evidence and blocks supersession" do
      for fault <- [:store_down, :provider_down] do
        {d, _} = opened(@store)
        {:ok, id} = Web.form(d, :current)
        {:ok, ticket} = Web.prepare(d, :current, :current, "first")
        assert Web.form(d, :current) == :denied
        assert Web.commit(d, ticket, :drop_reply) == :unknown
        :ok = Web.interrupt(d, fault)
        assert Web.receipt(d, id) == :unavailable
        :ok = Web.interrupt(d, :restore)
        assert Web.form(d, :current) == :denied
        assert Web.receipt(d, id) == :committed
        {:ok, _} = Web.form(d, :current)
        {:ok, next} = Web.prepare(d, :current, :current, "second")
        assert Web.cancel(d, ticket) == :committed
        assert Web.commit(d, next) == :committed
        assert Web.board(d) == ["first", "second"]
        Web.close(d)
      end
    end

    test "#{store}: lost reply fences writes until the exact receipt reconciles" do
      {d, _} = opened(@store)
      {:ok, id} = Web.form(d, :current)
      {:ok, ticket} = Web.prepare(d, :current, :current, "once")
      assert Web.commit(d, ticket, :drop_reply) == :unknown
      assert Web.cancel(d, {id, make_ref(), elem(ticket, 2)}) == :denied
      assert Web.cancel(d, ticket) == :committed
      assert Web.greeting(d, :current) == :member
      assert Web.receipt(d, make_ref()) == :unknown
      assert Web.form(d, :current) == :denied
      assert Web.commit(d, ticket) == :denied
      assert Web.receipt(d, id) == :committed
      assert {:ok, _} = Web.form(d, :current)
      assert Web.receipt(d, id) == :committed
      assert Web.board(d) == ["once"]
    end
  end

  # Ordered after the abandoned acknowledgement, this owner-only probe
  # succeeds only if the receipt no longer blocks a form grant.
  defp assert_owner_accepts_form({owner, key, client}) do
    ref = make_ref()
    until = System.monotonic_time(:millisecond) + 2_000
    {:ready, ^ref} = GenServer.call(client, {:arm, ref, :current, until}, 1_000)

    {:projection, op, observed, stored, times, now} =
      GenServer.call(owner, {key, {:visit, ref, :form}, until}, 1_000)

    {:cleared, ^ref} = GenServer.call(client, {:finish, ref}, 1_000)
    assert :"packages.freshness".current(observed, stored, "active", times, now)
    action = {:continue, ref, op, {:form, :publish}}
    {:ok, _} = GenServer.call(owner, {key, {:board, action}, until}, 1_000)
  end

  defp opened(store) do
    clock = :atomics.new(1, [])
    {:ok, d} = Web.open(store, {:test, clock})
    :ok = Web.setup(d)
    {d, clock}
  end
end
