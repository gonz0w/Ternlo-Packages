defmodule DataExample.Page do
  @moduledoc "Consume a bounded checked result in the fixture's authorized scope."

  defguardp bigint(n)
            when is_integer(n) and n in -9_223_372_036_854_775_808..9_223_372_036_854_775_807

  # Reserve one of the runtime's 100 rows for lookahead.
  def consume([1, 2] = scope, cursor, size, rows) when size in 1..99 do
    case cursor do
      nil ->
        collect(rows, scope, nil, size, [])

      {^scope, t, id} when bigint(t) and bigint(id) ->
        collect(rows, scope, {t, id}, size, [])

      _ ->
        {:error, :invalid_cursor}
    end
  end

  def consume(_, _, _, _), do: {:error, :invalid_request}

  defp collect([], _, _, _, acc), do: {:ok, Enum.reverse(acc), nil}

  defp collect([{site, channel, t, id} = row | rest], [site, channel] = scope, prev, left, acc)
       when bigint(t) and bigint(id) and (is_nil(prev) or {t, id} < prev) do
    case {left, rest} do
      {0, []} ->
        {last_t, last_id} = prev
        {:ok, Enum.reverse(acc), {scope, last_t, last_id}}

      {0, _} ->
        {:error, :invalid_page}

      _ ->
        collect(rest, scope, {t, id}, left - 1, [row | acc])
    end
  end

  defp collect(_, _, _, _, _), do: {:error, :invalid_page}
end
