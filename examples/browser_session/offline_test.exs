ExUnit.start()
Code.require_file("board_test.exs", __DIR__)

defmodule Packages.BrowserSessionTest do
  use ExUnit.Case
  alias Packages.OfflineSession, as: Host

  test "a stale owner marker cannot bind a cancelled request to the next input" do
    {:ok, client} = GenServer.start(Packages.OfflineRecipient, self())
    channel = make_ref()
    owner = self()
    :ok = GenServer.call(client, {:bind, owner, channel})
    monitor = Process.monitor(client)
    current = make_ref()
    late = make_ref()

    assert {:ready, ^current} =
             GenServer.call(
               client,
               {:arm, current, :current, System.monotonic_time(:millisecond) + 2000}
             )

    send(client, {channel, :begin, owner, late, :verify})
    nonce = make_ref()
    send(client, {channel, :present, owner, nonce})
    assert_receive {:DOWN, ^monitor, :process, ^client, :normal}, 1_000
    refute_received {^nonce, _}
  end

  for store <- [:memory, :ets] do
    @store store

    test "#{store}: prior delivery alone cannot authenticate a cookie-less request" do
      {:ok, domain} = Host.open(@store)

      try do
        :ok = Host.setup(domain)
        assert Host.greeting(domain, :missing) == :guest
        assert Host.effects(domain) == 0
        assert Host.greeting(domain, :current) == :member
        assert Host.greeting(domain, :missing) == :guest
        assert Host.effects(domain) == 0
      after
        Host.close(domain)
      end
    end

    test "#{store}: cancellation and failed handoff discard private staging" do
      for fault <- [:cancel, :reject_handoff] do
        {:ok, {owner, _, client} = domain} = Host.open(@store)
        owner_monitor = Process.monitor(owner)
        client_monitor = Process.monitor(client)
        assert Host.setup(domain, fault) == :unavailable
        assert_receive {:DOWN, ^client_monitor, :process, ^client, :normal}, 1_000
        assert_receive {:DOWN, ^owner_monitor, :process, ^owner, :normal}, 1_000
        assert Host.greeting(domain, :current) == :unavailable
      end
    end

    test "#{store}: an exhausted admission cannot acquire a new budget" do
      {:ok, {owner, _, _} = domain} = Host.open(@store)
      :ok = Host.setup(domain)
      monitor = Process.monitor(owner)
      assert Host.greeting(domain, :current, System.monotonic_time(:millisecond)) == :unavailable
      assert_receive {:DOWN, ^monitor, :process, ^owner, :normal}, 1_000
    end

    test "#{store}: wrong and previous inputs fail independently of the current cookie" do
      {:ok, domain} = Host.open(@store)
      :ok = Host.setup(domain)
      assert Host.greeting(domain, :wrong) == :guest
      assert Host.greeting(domain, :current) == :member
      :ok = Host.revoke(domain)
      assert Host.greeting(domain, :current) == :guest
      :ok = Host.setup(domain)
      assert Host.greeting(domain, :previous) == :guest
      assert Host.greeting(domain, :current) == :member
      assert Host.effects(domain) == 0
      :ok = Host.close(domain)
    end
  end
end
