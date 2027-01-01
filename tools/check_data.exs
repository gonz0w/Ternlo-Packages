Code.require_file("../examples/data/data.exs", __DIR__)
Code.require_file("../examples/data/snapshot.exs", __DIR__)
Code.require_file("check_snapshots.exs", __DIR__)
alias DataExample, as: Data

plan = Data.plan()
IO.puts("Checked slug, submission lookup and page signatures")

for scope <- [[2, 2], [1, 3], nil], mode <- [:reader, :writer, :receipt, :pages] do
  {:error, :Denied} = Data.grant(:no_pool, plan, scope, mode, 0)
end

now = System.monotonic_time(:millisecond)
{:ok, reader} = Data.grant(:no_pool, plan, [1, 2], :reader, now + 5000)
{:error, :Denied} = Data.submit(reader, 7, "test", {:deadline, now + 5000})
{:error, :Denied} = Data.reconcile(reader, 7, "test", {:deadline, now + 5000})
{:ok, expired} = Data.grant(:no_pool, plan, [1, 2], :writer, now - 1)
{:error, :TimedOut} = Data.submit(expired, 7, "test", {:deadline, now + 5000})
IO.puts("Denied unauthorized scopes and expired grant before checkout")

if System.argv() != [] do
  [socket] = System.argv()
  {:ok, pool} = :ternlo_db.start_link(String.to_charlist(socket), 1)
  now = fn -> System.monotonic_time(:millisecond) end
  limit = now.() + 5000
  deadline = {:deadline, limit}
  true = :ternlo_db.ready(:ternlo_db.grant(pool, plan, [1, 2], false, limit), limit)
  {:ok, reader} = Data.grant(pool, plan, [1, 2], :reader, limit)
  {:ok, writer} = Data.grant(pool, plan, [1, 2], :writer, limit)

  article = fn slug -> :ternlo_db.query(reader, "article", [slug], deadline) end
  {:ok, [:none]} = article.("welcome")
  {:ok, [some: "Hello"]} = article.("intro")
  {:ok, []} = article.("other")
  {:error, :InvalidRequest} = article.(42)
  {:error, :TimedOut} = :ternlo_db.query(reader, "article", ["intro"], {:deadline, now.() - 1})
  {:ok, [some: "Hello"]} = article.("intro")

  {:error, :Denied} = Data.submit(reader, 7, "test", deadline)

  {:error, :cancelled} =
    :ternlo_db.transaction(
      writer,
      fn tx ->
        {:ok, [7]} = :ternlo_db.query(tx, "submit", [7, "test"], deadline)
        {:error, :cancelled}
      end,
      deadline
    )

  {:error, :OutcomeUnknown} = Data.reconcile(writer, 7, "test", deadline)
  {:ok, :created} = Data.submit(writer, 7, "test", deadline)
  # Model a caller that missed the commit acknowledgement.
  fresh = now.() + 2000
  {:ok, renewed} = Data.grant(pool, plan, [1, 2], :receipt, fresh)
  {:error, :Denied} = Data.submit(renewed, 7, "test", {:deadline, fresh})
  {:ok, :confirmed} = Data.reconcile(renewed, 7, "test", {:deadline, fresh})
  {:ok, :confirmed} = Data.submit(writer, 7, "test", deadline)
  {:error, :conflict} = Data.submit(writer, 7, "changed", deadline)
  {:ok, :confirmed} = Data.reconcile(writer, 7, "test", deadline)
  {0, 1} = GenServer.call(pool, :stats)
  SnapshotChecks.run(pool, plan, limit)
  :ok = GenServer.stop(pool)
  IO.puts("Scope, nulls, denial, deadlines, rollback, reconciliation and pool cleanup passed")
end
