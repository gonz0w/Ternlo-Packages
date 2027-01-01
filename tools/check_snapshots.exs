defmodule SnapshotChecks do
  alias DataExample.Snapshot

  def run(pool, plan, limit) do
    deadline = {:deadline, limit}
    scope = [1, 2]
    {:ok, grant} = DataExample.grant(pool, plan, scope, :pages, limit)
    {:db, _, %{"queries" => queries}, ^scope, false, _} = grant
    ["page_window"] = Map.keys(queries)
    {:error, :Denied} = DataExample.submit(grant, 7, "test", deadline)
    {:error, :InvalidRequest} = :ternlo_db.query(grant, "page_window", ["bad", 0, 0, 0], deadline)
    {:error, :Denied} = Snapshot.open(pool, plan, 99, limit)

    for {id, expected} <- [{1, []}, {2, [{1, 2, 4, 6}, {1, 2, 3, 7}]}] do
      {:ok, state} = Snapshot.open(pool, plan, id, limit)
      {:ok, ^expected, nil, :done} = Snapshot.read(state, scope, nil, deadline)
    end

    {:ok, start} = Snapshot.open(pool, plan, 3, limit)
    expired = {:deadline, System.monotonic_time(:millisecond) - 1}
    {:error, :TimedOut} = Snapshot.read(start, scope, nil, expired)
    {:ok, first, a, second} = Snapshot.read(start, scope, nil, deadline)
    true = is_reference(a)

    for bad <- [[1, 3], [2, 2]] do
      {:error, :Denied} = Snapshot.read(second, bad, a, deadline)
    end

    for bad <- [nil, make_ref(), {scope, 9, 3}] do
      {:error, :invalid_cursor} = Snapshot.read(second, scope, bad, deadline)
    end

    {:ok, other} = Snapshot.open(pool, plan, 2, limit)
    {:error, :invalid_cursor} = Snapshot.read(other, scope, a, deadline)
    # Simulate a broken projection that skips or loses the promised next row.
    mismatch = %{second | first: {1, 2, 9, 1}}
    missing = %{second | position: {scope, 9, 1}}

    for broken <- [mismatch, missing] do
      {:error, :invalid_page} = Snapshot.read(broken, scope, a, deadline)
    end

    {:ok, middle, b, third} = Snapshot.read(second, scope, a, deadline)
    true = is_reference(b) and a != b
    {:error, :invalid_cursor} = Snapshot.read(third, scope, a, deadline)
    {:ok, last, nil, :done} = Snapshot.read(third, scope, b, deadline)
    [{1, 2, 9, 4}, {1, 2, 9, 3}] = first
    [{1, 2, 9, 2}, {1, 2, 0, 0}] = middle
    [{1, 2, -1, 5}] = last
    {0, 1} = GenServer.call(pool, :stats)

    IO.puts(
      "Checked empty, exact and tied snapshot pages, cursor isolation, deadlines and pool reuse"
    )
  end
end
