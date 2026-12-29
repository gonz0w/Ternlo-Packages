# Run in the pinned compiler with Mix. No connection or database process.
alias Ternlo.SQL

scope = ~w(site_id channel_id)
columns = %{"site_id" => "bigint", "channel_id" => "bigint", "id" => "bigint"}

articles = %{
  "key" => scope ++ ["slug"],
  "columns" =>
    Map.merge(columns, %{"slug" => "text", "summary" => "text?", "published" => "bigint"})
}

comments = %{
  "key" => scope ++ ["id"],
  "columns" => Map.merge(columns, %{"posted" => "bigint", "body" => "text"})
}

schema = %{"scope" => scope, "tables" => %{"articles" => articles, "comments" => comments}}
where = "site_id = $1 AND channel_id = $2"
article = "SELECT summary FROM public.articles WHERE #{where} AND slug = $3"
page = "SELECT id FROM public.comments WHERE #{where}"

insert = """
INSERT INTO public.comments (site_id, channel_id, id, posted, body)
VALUES ($1, $2, $3, $4, $5) ON CONFLICT (site_id, channel_id, id) DO NOTHING RETURNING id
"""

read = SQL.parse(article <> " LIMIT 1", schema)

{["Database", "String", "Deadline"],
 {"Result", [{"List", [{"Option", ["String"]}]}, "ServiceError"]}} =
  SQL.signature(%{"article" => read}, "article", nil)

%{op: "read", results: ["bigint"]} = SQL.parse(page <> " ORDER BY id DESC LIMIT 20", schema)
%{op: "insert"} = write = SQL.parse(insert, schema)
IO.puts("Accepted scoped nullable slug, first page and insert")

for {sql, expected} <- [
      {article <> " AND published <= $4 LIMIT 1", "unsupported statement"},
      {page <> " ORDER BY posted DESC, id DESC LIMIT 20", "unsupported statement"},
      {page <> " AND id < $3 ORDER BY id DESC LIMIT 20", "unsupported statement"},
      {page <> " LIMIT 101", "limit outside 1..100"},
      {"SELECT id FROM public.comments WHERE site_id = $1 LIMIT 1",
       "bind both scope columns first"}
    ] do
  try do
    SQL.parse(sql, schema)
    raise "Unexpected acceptance of synthetic query"
  rescue
    e in Mix.Error ->
      true = e.message == "S9001 " <> expected
      IO.puts(e.message)
  end
end

# Direct writes require a transaction. This denial occurs before pool checkout.
plan = %{"queries" => %{"add" => Map.new(write, fn {k, v} -> {Atom.to_string(k), v} end)}}
deadline = :erlang.monotonic_time(:millisecond) + 1000
grant = :ternlo_db.grant(:no_pool, plan, [1, 2], false, deadline)
{:error, :Denied} = :ternlo_db.query(grant, "add", [3, 4, "example"], {:deadline, deadline})
IO.puts("Direct insert denied on a read-only handle")
