defmodule Packages.SessionConsumer do
  @moduledoc "Fixed application entry for the browser-free development fixture."
  alias Packages.SessionHost, as: Host

  def open(store) do
    required = [
      version: 0,
      open: 1,
      issue: 1,
      collect: 1,
      verify: 1,
      consume: 2,
      effects: 1,
      receipt: 2,
      rotate: 1,
      revoke: 1,
      logout: 1,
      close: 1
    ]

    if Code.ensure_loaded?(Host) and
         Enum.all?(required, fn {f, a} -> function_exported?(Host, f, a) end) and
         Host.version() == {:session_host, 1} do
      Host.open(store)
    else
      :unavailable
    end
  end
end
