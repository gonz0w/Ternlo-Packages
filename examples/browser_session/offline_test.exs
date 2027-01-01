ExUnit.start()

defmodule Packages.BrowserSessionTest do
  use ExUnit.Case
  alias Packages.SessionHost, as: Host

  for store <- [:memory, :ets] do
    @store store

    test "#{store}: prior delivery alone cannot authenticate a cookie-less request" do
      {:ok, domain} = Host.open(@store)

      try do
        :ok = Host.issue(domain)
        :ok = Host.collect(domain)
        assert greeting(domain, :missing) == :guest
        assert Host.effects(domain) == 0
        assert greeting(domain, :current) == :member
        assert greeting(domain, :missing) == :guest
        assert Host.effects(domain) == 0
      after
        Host.close(domain)
      end
    end
  end

  # Baseline: the browser-free entry has no request input. Observe its
  # actual result without giving the test access to the private identifier.
  defp greeting(domain, _cookie) do
    case Host.verify(domain) do
      {:ok, _} -> :member
      :denied -> :guest
      other -> other
    end
  end
end
