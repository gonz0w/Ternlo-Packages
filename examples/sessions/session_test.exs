ExUnit.start()

defmodule Packages.SessionTest do
  use ExUnit.Case
  alias Packages.SessionHost, as: Host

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

    test "#{store}: store outage after verification fences the operation across recovery" do
      {host, op} = issued(@store)
      :ok = Host.simulate_store_outage(host)
      assert Host.consume(host, op) == :unavailable
      assert Host.verify(host) == :unavailable
      assert Host.receipt(host, op) == :unavailable

      :ok = Host.restore_store(host)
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
      :ok = Host.simulate_store_outage(host)
      :ok = Host.restore_store(host)
      assert Host.consume(host, pending) == :denied
      assert Host.receipt(host, fresh) == :committed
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
      {:ok, host} = Host.open(@store, {:test, clock})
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
      assert Host.simulate_lost_ack(host, op) == :unknown
      assert Host.consume(host, op) == :denied
      assert Host.verify(host) == :denied
      assert Host.receipt(host, op) == :committed
      assert Host.effects(host) == 1
    end
  end

  defp issued(store, clock \\ :live) do
    {:ok, host} = Host.open(store, clock)
    :ok = Host.issue(host)
    :ok = Host.collect(host)
    {:ok, op} = Host.verify(host)
    {host, op}
  end
end
