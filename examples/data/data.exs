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

    {["Database", "Int", "Int", "Int", "Int", "Deadline"],
     {"Result", [{"List", [{"#tuple", ["Int", "Int", "Int", "Int"]}]}, "ServiceError"]}} =
      Ternlo.SQL.signature(queries, "page_window", nil)

    plan |> :json.encode() |> IO.iodata_to_binary() |> :json.decode()
  end

  # The synthetic host authorizes one fixed scope. Never accept request scope.
  @operations %{
    pages: ["page_window"],
    reader: ["article"],
    writer: ["submit", "lookup"],
    receipt: ["lookup"]
  }
  def grant(pool, plan, [1, 2] = scope, mode, limit) when is_map_key(@operations, mode) do
    names = Map.fetch!(@operations, mode)
    subset = Map.update!(plan, "queries", &Map.take(&1, names))
    {:ok, :ternlo_db.grant(pool, subset, scope, mode == :writer, limit)}
  end

  def grant(_, _, _, _, _), do: {:error, :Denied}

  # Reject narrower plans before the pinned runtime resolves a query name.
  def submit(
        {:db, _, %{"queries" => %{"submit" => _, "lookup" => _}}, _, true, _} = db,
        id,
        body,
        deadline
      ) do
    :ternlo_db.transaction(
      db,
      fn tx ->
        case :ternlo_db.query(tx, "submit", [id, body], deadline) do
          {:ok, [^id]} -> {:ok, :created}
          {:ok, []} -> lookup(tx, id, body, deadline)
          {:error, _} = error -> error
        end
      end,
      deadline
    )
  end

  def submit(_, _, _, _), do: {:error, :Denied}

  # Use a fresh authorized read after OutcomeUnknown. Never retry the write here.
  def reconcile({:db, _, %{"queries" => %{"lookup" => _}}, _, _, _} = db, id, body, deadline),
    do: lookup(db, id, body, deadline)

  def reconcile(_, _, _, _), do: {:error, :Denied}

  defp lookup(db, id, body, deadline) do
    case :ternlo_db.query(db, "lookup", [id], deadline) do
      {:ok, [^body]} -> {:ok, :confirmed}
      {:ok, []} -> {:error, :OutcomeUnknown}
      {:ok, [_]} -> {:error, :conflict}
      {:error, _} = error -> error
    end
  end
end
