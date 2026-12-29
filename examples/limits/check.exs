# Serialized, bounded in-memory adapter for synthetic callers only.
defmodule WindowStore do
  def take(store, namespace, key, now, quota, window)
      when namespace in [:account, :network] and is_integer(key) and
             is_integer(now) and is_integer(quota) and is_integer(window) do
    if :"packages.limits".valid_key(key) do
      Agent.get_and_update(store, fn {last, rows} = state ->
        id = {namespace, key}
        live = Map.reject(rows, fn {_, {_, expiry}} -> expiry <= now end)

        if now < last or (map_size(live) >= 2 and not Map.has_key?(live, id)) do
          {{"paused", 0}, state}
        else
          {count, expiry} = Map.get(live, id, {0, 0})

          {status, retry, used, until} =
            :"packages.limits".consume(now, quota, window, count, expiry)

          case status do
            "paused" -> {{"paused", 0}, state}
            _ -> {{status, retry}, {now, Map.put(live, id, {used, until})}}
          end
        end
      end)
    else
      {"paused", 0}
    end
  catch
    :exit, _ -> {"paused", 0}
  end

  def take(_, _, _, _, _, _), do: {"paused", 0}
end

{:ok, store} = Agent.start(fn -> {0, %{}} end)
take = fn scope, key, tick -> WindowStore.take(store, scope, key, tick, 3, 10) end

results =
  1..12
  |> Task.async_stream(fn _ -> take.(:account, 17, 5) end, max_concurrency: 12)
  |> Enum.frequencies()

%{{:ok, {"allow", 0}} => 3, {:ok, {"limited", 10}} => 9} = results
{"allow", 0} = take.(:network, 17, 5)
{"paused", 0} = take.(:account, 18, 5)
{"paused", 0} = take.(:account, "synthetic", 5)
{"paused", 0} = take.(:account, 17, 4)
{"limited", 1} = take.(:account, 17, 14)
{"allow", 0} = take.(:account, 18, 15)
{15, %{{:account, 18} => {1, 25}}} = Agent.get(store, & &1)
1 = Agent.get(store, fn {_, rows} -> map_size(rows) end)
Agent.stop(store)
{"paused", 0} = take.(:account, 17, 16)
IO.puts("Concurrent quota, namespaces, redaction, expiry, capacity and unavailable store passed")
