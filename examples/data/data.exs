defmodule DataExample do
  def plan do
    plan = Ternlo.SQL.load(__DIR__)
    queries = plan["queries"]

    {["Database", "String", "Deadline"],
     {"Result", [{"List", [{"Option", ["String"]}]}, "ServiceError"]}} =
      Ternlo.SQL.signature(queries, "article", nil)

    {["Database", "Int", "String", "Deadline"], {"Result", [{"List", ["Int"]}, "ServiceError"]}} =
      Ternlo.SQL.signature(queries, "submit", nil)

    {["Database", "Int", "Deadline"], {"Result", [{"List", ["String"]}, "ServiceError"]}} =
      Ternlo.SQL.signature(queries, "lookup", nil)

    plan |> :json.encode() |> IO.iodata_to_binary() |> :json.decode()
  end

  # The synthetic host authorizes one fixed scope. Never accept request scope.
  def grant(pool, plan, [1, 2] = scope, mode, limit) when mode in [:reader, :writer] do
    names = if mode == :reader, do: ["article"], else: ["submit", "lookup"]
    subset = Map.update!(plan, "queries", &Map.take(&1, names))
    {:ok, :ternlo_db.grant(pool, subset, scope, mode == :writer, limit)}
  end

  def grant(_, _, _, _, _), do: {:error, :Denied}

  def submit(db, id, body, deadline) do
    :ternlo_db.transaction(
      db,
      fn tx ->
        case :ternlo_db.query(tx, "submit", [id, body], deadline) do
          {:ok, [^id]} -> {:ok, :created}
          {:ok, []} -> reconcile(tx, id, body, deadline)
          {:error, _} = error -> error
        end
      end,
      deadline
    )
  end

  # Use a fresh authorized read after OutcomeUnknown. Never retry the write here.
  def reconcile(db, id, body, deadline) do
    case :ternlo_db.query(db, "lookup", [id], deadline) do
      {:ok, [^body]} -> {:ok, :confirmed}
      {:ok, []} -> {:error, :OutcomeUnknown}
      {:ok, [_]} -> {:error, :conflict}
      {:error, _} = error -> error
    end
  end
end
