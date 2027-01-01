ExUnit.start()

defmodule Packages.SessionTest do
  use ExUnit.Case
  alias Packages.SessionHost, as: Host
  alias Packages.SessionFixture, as: Fixture

  test "compiled policy sees only a redacted projection in the consumer process" do
    {:ok, host} = Packages.SessionConsumer.open(:memory)
    :ok = Host.issue(host)
    :ok = Host.collect(host)
    parent = self()

    tracer =
      spawn_link(fn ->
        receive do
          {:trace, ^parent, :call, {:"packages.freshness", :current, args}} ->
            send(parent, {:projection, args})

          :stop ->
            :ok
        end
      end)

    predicate = {:"packages.freshness", :current, 5}

    try do
      1 = :erlang.trace_pattern(predicate, true, [])
      1 = :erlang.trace(parent, true, [:call, {:tracer, tracer}])
      {:ok, _} = Host.verify(host)
      assert_receive {:projection, [1, 1, "active", {last, idle, absolute}, now]}, 500
      assert Enum.all?([last, idle, absolute, now], &is_integer/1)
    after
      :erlang.trace(parent, false, [:call])
      :erlang.trace_pattern(predicate, false, [])
      send(tracer, :stop)
    end
  end

  for store <- [:memory, :ets] do
    @store store
    test "#{store}: revoke after a real positive result, before consumption" do
      {:ok, host} = Packages.SessionConsumer.open(@store)
      :ok = Host.issue(host)
      :ok = Host.collect(host)
      {:ok, operation} = Host.verify(host)
      # The store owner is free to commit this between the two calls.
      :ok = Host.revoke(host)
      assert Host.consume(host, operation) == :denied
      assert Host.consume(host, operation) == :denied
      assert Host.effects(host) == 0
    end

    for {action, fault} <- [logout: :present, revoke: :clock] do
      test "#{store}: failed #{action} preserves the committed receipt and retires pending work" do
        {host, committed} = issued(@store)
        assert Host.consume(host, committed) == :committed
        assert Host.receipt(host, committed) == :committed
        {:ok, pending} = Host.verify(host)

        :ok = Fixture.simulate_provider_outage(host, unquote(fault))
        assert Host.unquote(action)(host) == :unavailable
        :ok = Fixture.restore_provider(host)

        assert Host.consume(host, pending) == :denied
        assert Host.receipt(host, pending) == :unknown
        assert Host.receipt(host, committed) == :committed
        assert Host.effects(host) == 1

        {:ok, fresh} = Host.verify(host)
        assert Host.consume(host, fresh) == :committed
        assert Host.consume(host, fresh) == :denied
        assert Host.receipt(host, fresh) == :committed
        assert Host.effects(host) == 2
        :ok = Host.close(host)
      end
    end

    test "#{store}: store outage after verification fences the operation across recovery" do
      {host, op} = issued(@store)
      :ok = Fixture.simulate_store_outage(host)
      assert Host.consume(host, op) == :unavailable
      assert Host.verify(host) == :unavailable
      assert Host.receipt(host, op) == :unavailable

      :ok = Fixture.restore_store(host)
      assert Host.effects(host) == 0
      assert Host.receipt(host, op) == :unknown
      assert Host.consume(host, op) == :denied
      assert Host.effects(host) == 0

      assert {:ok, fresh} = Host.verify(host)
      assert Host.consume(host, fresh) == :committed
      assert Host.consume(host, fresh) == :denied
      assert Host.effects(host) == 1

      # Recovery preserves committed state even if no call observed the outage.
      {:ok, pending} = Host.verify(host)
      :ok = Fixture.simulate_store_outage(host)
      :ok = Fixture.restore_store(host)
      assert Host.consume(host, pending) == :denied
      assert Host.receipt(host, fresh) == :committed
      assert Host.effects(host) == 1
    end

    test "#{store}: custom idle renewal and rotation respect the original absolute limit" do
      policy = %{idle_ms: 4, absolute_ms: 9}
      clock = :atomics.new(1, [])
      {:ok, host} = Fixture.open(@store, {:test, clock}, policy)
      :ok = Host.issue(host)
      :ok = Host.collect(host)
      :atomics.put(clock, 1, 4)
      assert Host.verify(host) == :denied
      :ok = Host.revoke(host)

      :ok = Host.issue(host)
      :ok = Host.collect(host)
      :atomics.put(clock, 1, 7)
      {:ok, op} = Host.verify(host)
      assert Host.consume(host, op) == :committed
      :atomics.put(clock, 1, 10)
      :ok = Host.rotate(host)
      :ok = Host.collect(host)
      :atomics.put(clock, 1, 12)
      assert {:ok, pending} = Host.verify(host)
      :atomics.put(clock, 1, 13)
      assert Host.consume(host, pending) == :denied
      assert Host.verify(host) == :denied
      assert Host.effects(host) == 1
    end

    test "#{store}: recovery respects the exact idle boundary" do
      for recovery <- [9_999, 10_000] do
        clock = :atomics.new(1, [])
        {host, old} = issued(@store, {:test, clock})
        :atomics.put(clock, 1, 9_998)
        :ok = Fixture.simulate_store_outage(host)
        assert Host.consume(host, old) == :unavailable
        :atomics.put(clock, 1, recovery)
        :ok = Fixture.restore_store(host)
        assert Host.consume(host, old) == :denied
        assert Host.effects(host) == 0

        if recovery == 10_000 do
          assert Host.verify(host) == :denied
          assert Host.effects(host) == 0
        else
          assert {:ok, fresh} = Host.verify(host)
          assert Host.consume(host, fresh) == :committed
          assert Host.consume(host, fresh) == :denied
          assert Host.effects(host) == 1
        end

        :ok = Host.close(host)
      end
    end

    test "#{store}: staging outage cannot issue or partially rotate" do
      {:ok, host} = Fixture.open(@store)
      :ok = Fixture.simulate_provider_outage(host, :stage)
      assert Host.issue(host) == :unavailable
      assert Host.collect(host) == :denied
      :ok = Fixture.restore_provider(host)
      :ok = Host.issue(host)
      :ok = Host.collect(host)
      {:ok, old} = Host.verify(host)

      :ok = Fixture.simulate_provider_outage(host, :stage)
      assert Host.rotate(host) == :unavailable
      :ok = Fixture.restore_provider(host)
      assert Host.collect(host) == :denied
      assert Host.consume(host, old) == :denied
      assert Host.effects(host) == 0
      # The original verifier still works after a failed preparation.
      assert {:ok, fresh} = Host.verify(host)
      assert Host.consume(host, fresh) == :committed
      assert Host.effects(host) == 1
    end

    test "#{store}: failed presentation supersedes the prior verification" do
      {host, old} = issued(@store)
      :ok = Fixture.simulate_provider_outage(host, :present)
      assert Host.verify(host) == :unavailable
      :ok = Fixture.restore_provider(host)
      assert Host.consume(host, old) == :denied
      assert Host.receipt(host, old) == :unknown
      assert Host.effects(host) == 0
      assert {:ok, fresh} = Host.verify(host)
      assert Host.consume(host, fresh) == :committed
    end

    test "#{store}: missing time at consumption cannot leave a reusable operation" do
      {host, old} = issued(@store)
      :ok = Fixture.simulate_provider_outage(host, :clock)
      assert Host.consume(host, old) == :unavailable
      :ok = Fixture.restore_provider(host)
      assert Host.consume(host, old) == :denied
      assert Host.receipt(host, old) == :unknown
      assert Host.effects(host) == 0
      assert {:ok, fresh} = Host.verify(host)
      assert Host.consume(host, fresh) == :committed
    end

    test "#{store}: missing time during re-verification clears the old operation" do
      {host, old} = issued(@store)
      :ok = Fixture.simulate_provider_outage(host, :clock)
      assert Host.verify(host) == :unavailable
      :ok = Fixture.restore_provider(host)
      assert Host.consume(host, old) == :denied
      assert Host.effects(host) == 0
    end

    test "#{store}: queued consumption retains its original deadline" do
      {host, old} = issued(@store)
      assert queued_consume(host, old, :expire) == :denied
      assert Host.consume(host, old) == :denied
      assert Host.receipt(host, old) == :unknown
      assert Host.effects(host) == 0
      {:ok, fresh} = Host.verify(host)
      assert queued_consume(host, old, :expire) == :denied
      assert queued_consume(host, fresh, :timely) == :committed
      assert Host.consume(host, fresh) == :denied
      assert Host.effects(host) == 1
    end

    test "#{store}: unchanged authority permits exactly one effect" do
      {:ok, host} = Packages.SessionConsumer.open(@store)
      :ok = Host.issue(host)
      :ok = Host.collect(host)
      {:ok, operation} = Host.verify(host)
      assert Host.consume(host, operation) == :committed
      assert Host.consume(host, operation) == :denied
      assert Host.effects(host) == 1
      assert Host.receipt(host, operation) == :committed
    end

    test "#{store}: uncollected, repeated, foreign and replaced operations fail closed" do
      {:ok, host} = Packages.SessionConsumer.open(@store)
      assert Host.verify(host) == :denied
      :ok = Host.issue(host)
      assert Host.verify(host) == :denied
      assert Host.issue(host) == :denied
      :ok = Host.collect(host)
      assert Host.collect(host) == :denied
      {:ok, old} = Host.verify(host)
      {:ok, replacement} = Host.verify(host)
      assert Host.consume(host, old) == :denied
      assert Task.await(Task.async(fn -> Host.consume(host, replacement) end)) == :denied
      :ok = Host.rotate(host)
      assert Host.consume(host, replacement) == :denied
      assert Host.verify(host) == :denied
      :ok = Host.collect(host)
      {:ok, fresh} = Host.verify(host)
      :ok = Host.logout(host)
      assert Host.consume(host, fresh) == :denied
      assert Host.effects(host) == 0
    end

    test "#{store}: a prior operation cannot cross a store restart" do
      {host, op} = issued(@store)
      :ok = Host.close(host)
      assert Host.consume(host, op) == :unavailable
      {next, current} = issued(@store)
      assert Host.consume(next, op) == :denied
      assert Host.receipt(next, op) == :unknown
      assert Host.consume(next, current) == :committed
    end

    test "#{store}: collection cannot activate pending issuance after absolute expiry" do
      clock = :atomics.new(1, [])
      {:ok, host} = Fixture.open(@store, {:test, clock})
      :ok = Host.issue(host)
      :atomics.put(clock, 1, 60_000)
      assert Host.collect(host) == :denied
      assert Host.verify(host) == :denied
    end

    test "#{store}: stale positive at the exact idle deadline is terminal" do
      clock = :atomics.new(1, [])
      {host, op} = issued(@store, {:test, clock})
      :atomics.put(clock, 1, 10_000)
      assert Host.consume(host, op) == :denied
      assert Host.verify(host) == :denied
      assert Host.effects(host) == 0
    end

    test "#{store}: a regressing clock cannot restore authority" do
      clock = :atomics.new(1, [])
      {host, op} = issued(@store, {:test, clock})
      :atomics.put(clock, 1, 10_000)
      assert Host.verify(host) == :denied
      :atomics.put(clock, 1, 1)
      assert Host.consume(host, op) == :denied
      assert Host.verify(host) == :denied
      assert Host.effects(host) == 0
    end

    test "#{store}: rotation cannot replace a session expiring at commit" do
      clock = :atomics.new(2, [])
      {host, old} = issued(@store, {:test_step, clock})
      # First observation at entry, subsequent observations at the idle deadline.
      :atomics.put(clock, 1, 9_999)
      :atomics.put(clock, 2, 10_000)
      assert Host.rotate(host) == :denied
      assert Host.collect(host) == :denied
      assert Host.verify(host) == :denied
      assert Host.consume(host, old) == :denied
      assert Host.effects(host) == 0
    end

    test "#{store}: timely rotation starts the new idle interval at commit" do
      clock = :atomics.new(2, [])
      {host, old} = issued(@store, {:test_step, clock})
      :atomics.put(clock, 1, 9_998)
      :atomics.put(clock, 2, 9_999)
      :ok = Host.rotate(host)
      :ok = Host.collect(host)
      assert Host.consume(host, old) == :denied

      # Exactly expired if rotation used its entry tick.
      :atomics.put(clock, 1, 19_998)
      :atomics.put(clock, 2, 19_998)
      assert {:ok, fresh} = Host.verify(host)
      assert Host.consume(host, fresh) == :committed
      assert Host.effects(host) == 1
    end

    test "#{store}: renewals and rotation do not extend absolute expiry" do
      clock = :atomics.new(1, [])
      {host, _} = issued(@store, {:test, clock})

      for t <- 9_000..54_000//9_000 do
        :atomics.put(clock, 1, t)
        {:ok, op} = Host.verify(host)
        assert Host.consume(host, op) == :committed
      end

      :ok = Host.rotate(host)
      :ok = Host.collect(host)
      :atomics.put(clock, 1, 60_000)
      assert Host.verify(host) == :denied
      assert Host.effects(host) == 6
    end

    test "#{store}: lost acknowledgement fences resubmission and retains receipt" do
      {host, op} = issued(@store)
      assert Fixture.simulate_lost_ack(host, op) == :unknown
      assert Host.consume(host, op) == :denied
      assert Host.verify(host) == :denied
      assert Host.receipt(host, op) == :committed
      assert Host.effects(host) == 1
    end
  end

  # Hold the owner until the queued request reaches its absolute deadline.
  defp queued_consume({pid, key}, op, mode) do
    :ok = :sys.suspend(pid, 1_000)

    request =
      try do
        budget = if mode == :expire, do: 20, else: 2_000
        limit = System.monotonic_time(:millisecond) + budget
        ref = :gen_server.send_request(pid, {key, {:consume, op}, limit})

        if mode == :expire do
          timer = :erlang.start_timer(limit, self(), :deadline, abs: true)
          assert_receive {:timeout, ^timer, :deadline}, 1_000
          assert System.monotonic_time(:millisecond) >= limit
        end

        ref
      after
        :ok = :sys.resume(pid, 1_000)
      end

    {:reply, result} = :gen_server.receive_response(request, 2_000)
    result
  end

  defp issued(store, clock \\ :live) do
    {:ok, host} = Fixture.open(store, clock)
    :ok = Host.issue(host)
    :ok = Host.collect(host)
    {:ok, op} = Host.verify(host)
    {host, op}
  end
end
