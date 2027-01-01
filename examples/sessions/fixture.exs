defmodule Packages.SessionFixture do
  @moduledoc "Controlled test domains only. Never loaded by the standalone consumer."
  alias Packages.SessionHost, as: Host

  def open(store, clock \\ :live, policy \\ %{idle_ms: 10_000, absolute_ms: 60_000}) do
    key = make_ref()
    {:ok, pid} = GenServer.start(Host, {self(), key, store, policy, {:fixture, clock}})
    {:ok, {pid, key}}
  end

  defp call({pid, key}, action) do
    GenServer.call(pid, {key, action, System.monotonic_time(:millisecond) + 2000}, 2000)
  end

  def simulate_store_outage(host), do: call(host, :store_down)
  def restore_store(host), do: call(host, :store_up)

  def simulate_provider_outage(host, point) when point in [:stage, :present, :clock],
    do: call(host, {:provider_down, point})

  def restore_provider(host), do: call(host, :provider_up)

  def simulate_lost_ack(host, operation) do
    :ok = call(host, :drop_ack)
    Host.consume(host, operation)
  end
end
