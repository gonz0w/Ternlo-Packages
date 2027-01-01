Code.require_file("page.exs", __DIR__)

defmodule DataExample.Snapshot do
  alias DataExample.Page

  # The host retains only its latest state. Only the reference crosses to the consumer.
  def open(pool, plan, id, limit) when id in 1..3 do
    {:ok, %{pool: pool, plan: plan, id: id, limit: limit, cursor: nil, position: nil, first: nil}}
  end

  def open(_, _, _, _), do: {:error, :Denied}

  def read(%{cursor: cursor} = state, scope, cursor, deadline) do
    with {:ok, db} <- DataExample.grant(state.pool, state.plan, scope, :pages, state.limit),
         {:ok, rows} <- :ternlo_db.query(db, "page_window", bounds(state), deadline),
         :ok <- check_overlap(state.first, rows),
         {:ok, page, next} <- Page.consume(scope, state.position, 2, rows) do
      if next do
        ref = make_ref()
        {:ok, page, ref, %{state | cursor: ref, position: next, first: List.last(rows)}}
      else
        {:ok, page, nil, :done}
      end
    end
  end

  def read(_, _, _, _), do: {:error, :invalid_cursor}

  defp bounds(%{id: id, position: nil}), do: [id, 0, 0, 0]
  defp bounds(%{id: id, position: {_, tick, key}}), do: [id, 1, tick, key]

  defp check_overlap(nil, _), do: :ok
  defp check_overlap(first, [first | _]), do: :ok
  defp check_overlap(_, _), do: {:error, :invalid_page}
end
