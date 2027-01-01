ExUnit.start()

defmodule SessionConsumerTest do
  use ExUnit.Case
  alias Packages.SessionHost, as: Sessions

  test "unknown stores and malformed lifetime policies are rejected" do
    assert Sessions.open(:unknown) == :denied

    for invalid <- [
          {:test, :clock},
          %{idle_ms: 0, absolute_ms: 60},
          %{idle_ms: 60, absolute_ms: 59},
          %{idle_ms: 1.5, absolute_ms: 60},
          %{idle_ms: 10, absolute_ms: 60, clock: :live},
          %{idle_ms: 10}
        ] do
      assert Sessions.open(:memory, invalid) == :denied
    end
  end

  test "malformed handles and operation IDs fail closed" do
    assert Sessions.verify(nil) == :denied
    assert Sessions.issue({:unknown, :key}) == :denied
    {:ok, domain} = Sessions.open(:memory)
    assert Sessions.consume(domain, nil) == :denied
    assert Sessions.receipt(domain, nil) == :denied
    :ok = Sessions.close(domain)
  end

  for store <- [:memory, :ets] do
    @store store
    test "#{store}: custom idle expiry denies both pending consumption and fresh verification" do
      policy = %{idle_ms: 500, absolute_ms: 5_000}
      {:ok, domain} = Sessions.open(@store, policy)

      try do
        started = System.monotonic_time(:millisecond)
        :ok = Sessions.issue(domain)
        :ok = Sessions.collect(domain)
        {:ok, timely} = Sessions.verify(domain)
        :committed = Sessions.consume(domain, timely)
        1 = Sessions.effects(domain)

        {:ok, pending} = Sessions.verify(domain)
        observed = System.monotonic_time(:millisecond)
        Process.sleep(policy.idle_ms + 100)
        assert System.monotonic_time(:millisecond) - observed > policy.idle_ms

        # A new verification replaces the pending operation, so consume first.
        :denied = Sessions.consume(domain, pending)
        :denied = Sessions.verify(domain)
        1 = Sessions.effects(domain)

        # Even counting setup, stay clear of the 2 s operation and 5 s absolute limits.
        assert System.monotonic_time(:millisecond) - started < 1_500
      after
        Sessions.close(domain)
      end
    end

    test "#{store}: an application domain rejects fixture commands" do
      {:ok, {pid, key} = domain} = Sessions.open(@store)

      for action <- [:store_down, :store_up, {:provider_down, :stage}, :provider_up, :drop_ack] do
        assert GenServer.call(pid, {key, action, System.monotonic_time(:millisecond) + 2000}) ==
                 :denied
      end

      assert Sessions.issue(domain) == :ok
      assert Sessions.collect(domain) == :ok
      assert {:ok, op} = Sessions.verify(domain)
      assert Sessions.consume(domain, op) == :committed
      assert Sessions.close(domain) == :ok
      assert Sessions.verify(domain) == :unavailable
    end

    test "#{store}: caller exit retires its domain" do
      parent = self()

      caller =
        spawn_link(fn ->
          {:ok, domain} = Sessions.open(@store)
          :ok = Sessions.issue(domain)
          :ok = Sessions.collect(domain)
          send(parent, {:opened, domain})

          receive do
            :finish -> :ok
          after
            2_000 -> :ok
          end
        end)

      assert_receive {:opened, {pid, _} = domain}, 1_000
      monitor = Process.monitor(pid)
      assert Sessions.verify(domain) == :denied
      send(caller, :finish)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :normal}, 1_000
      assert Sessions.verify(domain) == :unavailable
    end

    test "#{store}: independent domains need no example module or fault controls" do
      refute Code.ensure_loaded?(Packages.SessionConsumer)
      refute Code.ensure_loaded?(Packages.SessionFixture)
      refute function_exported?(Sessions, :simulate_store_outage, 1)
      refute function_exported?(Sessions, :simulate_provider_outage, 2)
      {:ok, a} = Sessions.open(@store, %{idle_ms: 5_000, absolute_ms: 30_000})
      {:ok, b} = Sessions.open(@store)

      try do
        for domain <- [a, b] do
          assert Sessions.issue(domain) == :ok
          assert Sessions.collect(domain) == :ok
        end

        assert {:ok, first} = Sessions.verify(a)
        assert {:ok, second} = Sessions.verify(b)
        assert Sessions.consume(b, first) == :denied
        assert Sessions.consume(a, second) == :denied
        assert Sessions.rotate(a) == :ok
        assert Sessions.collect(a) == :ok
        assert Sessions.consume(a, first) == :denied
        assert Sessions.consume(b, second) == :committed
        assert Sessions.receipt(a, second) == :unknown
        assert Sessions.receipt(b, second) == :committed

        assert {:ok, rotated} = Sessions.verify(a)
        assert Sessions.logout(a) == :ok
        assert Sessions.consume(a, rotated) == :denied
        assert Sessions.verify(a) == :denied
        assert Sessions.effects(a) == 0
        assert {:ok, pending} = Sessions.verify(b)
        assert Sessions.revoke(b) == :ok
        assert Sessions.consume(b, pending) == :denied
        assert Sessions.effects(b) == 1
        assert Sessions.receipt(b, second) == :committed
      after
        Sessions.close(a)
        Sessions.close(b)
      end
    end
  end
end
