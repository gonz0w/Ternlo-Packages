Code.require_file("../examples/data/page.exs", __DIR__)
alias DataExample.Page

scope = [1, 2]
a = {1, 2, 9, 4}
b = {1, 2, 9, 3}
c = {1, 2, 9, 2}
d = {1, 2, 8, 5}
{:ok, [], nil} = Page.consume(scope, nil, 2, [])
{:ok, [^a, ^b], {^scope, 9, 3} = cursor} = Page.consume(scope, nil, 2, [a, b, c])
{:ok, [^c, ^d], nil} = Page.consume(scope, cursor, 2, [c, d])

for rows <- [
      [a, b, c, d],
      [b, a],
      [a, b, b],
      [d, a],
      [a, b, {1, 3, 9, 2}],
      [{2, 2, 9, 2}],
      [{1, 2, nil, 1}],
      [{1, 2, 0, 9_223_372_036_854_775_808}],
      [a | :bad]
    ] do
  {:error, :invalid_page} = Page.consume(scope, nil, 2, rows)
end

for row <- [a, b] do
  {:error, :invalid_page} = Page.consume(scope, cursor, 2, [row])
end

for bad <- [{[2, 2], 9, 3}, {[1, 3], 9, 3}, {scope, 9.0, 3}, {scope, 9, nil}, "raw"] do
  {:error, :invalid_cursor} = Page.consume(scope, bad, 2, [])
end

{:error, :invalid_request} = Page.consume([2, 2], nil, 2, [])

for size <- [0, 1.0, 100] do
  {:error, :invalid_request} = Page.consume(scope, nil, size, [])
end

# Fixed ordered snapshots. Overlap each input window by one lookahead row.
snapshot = for id <- 201..1//-1, do: {1, 2, div(id, 7), id}

for size <- [1, 2, 3, 20, 50, 99], count <- 0..200 do
  expected = Enum.take(snapshot, count)

  {actual, nil} =
    Enum.reduce(Enum.chunk_every(expected, size + 1, size, []), {[], nil}, fn window,
                                                                              {acc, previous} ->
      {:ok, page, next} = Page.consume(scope, previous, size, window)

      if length(window) > size do
        {1, 2, t, id} = Enum.at(window, size - 1)
        {^scope, ^t, ^id} = next
      else
        nil = next
      end

      {acc ++ page, next}
    end)

  ^expected = actual
end

IO.puts("Bounded pages, tied continuations, invalid windows and 1206 snapshot traversals passed")
