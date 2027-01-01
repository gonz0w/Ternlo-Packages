defmodule Fixture.Exchange do
  @behaviour :oidcc_http_adapter

  # Private pipes to the single-purpose TLS driver. Never run interactively.
  def send_frame(message) do
    IO.binwrite(:stdio, [:json.encode(message), "\n"])
  end

  def read_frame, do: IO.binread(:stdio, :line) |> :json.decode()

  @impl true
  def request(:post, {url, _, _, body}, _, _, %{endpoint: endpoint}) do
    true = IO.iodata_to_binary(url) == endpoint
    send_frame(%{exchange: IO.iodata_to_binary(body)})
    response = IO.binread(:stdio, :line)
    {:ok, {{~c"HTTP/1.1", 200, ~c"OK"}, [{~c"content-type", ~c"application/json"}], response}}
  end
end

defmodule Fixture.Login do
  alias Fixture.Exchange
  alias Packages.SessionHost, as: Host
  @client "packages"
  @redirect "https://127.0.0.1:1/callback"
  @subject "903e2673-f290-4417-8713-fdb9916825ab"

  defp random, do: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

  defp context(issuer, keys, id \\ @client) do
    base = issuer <> "/protocol/openid-connect"

    {:ok, config} =
      :oidcc_provider_configuration.decode_configuration(%{
        "issuer" => issuer,
        "authorization_endpoint" => base <> "/auth",
        "token_endpoint" => base <> "/token",
        "jwks_uri" => base <> "/certs",
        "scopes_supported" => ["openid"],
        "response_types_supported" => ["code"],
        "grant_types_supported" => ["authorization_code"],
        "subject_types_supported" => ["public"],
        "id_token_signing_alg_values_supported" => ["RS256"],
        "code_challenge_methods_supported" => ["S256"],
        "token_endpoint_auth_methods_supported" => ["none"]
      })

    :oidcc_client_context.from_manual(config, :jose_jwk.from_map(keys), id, :unauthenticated)
  end

  # One caller, one attempt. Even an invalid response consumes it.
  defp begin_attempt(state, issuer, ttl \\ 60) do
    ref = make_ref()
    Process.put(ref, {state, issuer, System.monotonic_time(:second) + ttl})
    ref
  end

  defp callback(ref, query) do
    with {state, issuer, deadline} <- Process.delete(ref),
         true <- System.monotonic_time(:second) < deadline,
         pairs = Enum.to_list(URI.query_decoder(query)),
         %{"state" => ^state, "iss" => ^issuer} = fields <- Map.new(pairs),
         true <- map_size(fields) == length(pairs) do
      case {Map.fetch(fields, "error"), Map.fetch(fields, "code")} do
        {{:ok, "access_denied"}, :error} -> :cancelled
        {:error, {:ok, code}} when byte_size(code) > 0 -> {:ok, code}
        _ -> :denied
      end
    else
      _ -> :denied
    end
  end

  defp check_callbacks do
    query = "state=s&iss=i&code=c"
    ref = begin_attempt("s", "i")
    :cancelled = callback(ref, "state=s&iss=i&error=access_denied")
    :denied = callback(ref, query)
    :denied = callback(begin_attempt("s", "i", 0), query)

    for bad <- [
          "state=s&iss=i",
          "iss=i&code=c",
          "state=x&iss=i&code=c",
          "state=s&iss=x&code=c",
          query <> "&code=c",
          query <> "&error=access_denied"
        ] do
      :denied = callback(begin_attempt("s", "i"), bad)
    end
  end

  defp bind(
         issuer,
         %{
           "iss" => iss,
           "sub" => sub,
           "aud" => aud,
           "azp" => @client,
           "iat" => start,
           "exp" => stop
         },
         now
       )
       when is_binary(iss) and is_binary(sub) and is_binary(aud) and is_integer(start) and
              is_integer(stop) do
    if :"packages.identity".matches(
         {issuer, @subject},
         @client,
         {iss, sub, aud},
         "verified",
         true,
         {start, stop},
         now
       ) == true, do: {:ok, {iss, sub}}, else: :denied
  end

  defp bind(_, _, _), do: :denied

  defp session({issuer, @subject}) when is_binary(issuer) do
    {:ok, host} = Host.open(:memory)

    try do
      :ok = Host.issue(host)
      :ok = Host.collect(host)
      {:ok, old} = Host.verify(host)
      :ok = Host.rotate(host)
      :ok = Host.collect(host)
      :denied = Host.consume(host, old)
      {:ok, fresh} = Host.verify(host)
      :committed = Host.consume(host, fresh)
      :denied = Host.consume(host, fresh)
      :ok = Host.logout(host)
      :denied = Host.verify(host)
    after
      :ok = Host.close(host)
    end
  end

  def run do
    check_callbacks()
    %{"issuer" => issuer, "keys" => keys} = Exchange.read_frame()
    client = context(issuer, keys)
    state = random()

    opts = %{
      redirect_uri: @redirect,
      nonce: random(),
      require_pkce: true,
      pkce_verifier: random(),
      preferred_auth_methods: [:none],
      request_opts: %{
        http_adapter: {Exchange, %{endpoint: issuer <> "/protocol/openid-connect/token"}},
        timeout: 5000
      }
    }

    ref = begin_attempt(state, issuer)
    {:ok, url} = :oidcc_authorization.create_redirect_url(client, Map.put(opts, :state, state))
    Exchange.send_frame(%{authorize: IO.iodata_to_binary(url)})
    {:ok, code} = callback(ref, Exchange.read_frame())

    {:ok, {:oidcc_token, {:oidcc_token_id, raw, claims}, _, _, _}} =
      :oidcc_token.retrieve(code, client, opts)

    {:error, {:missing_claim, {"nonce", _}, _}} =
      :oidcc_token.validate_id_token(raw, client, random())

    {:error, {:missing_claim, {"iss", _}, _}} =
      :oidcc_token.validate_id_token(raw, context(issuer <> "/other", keys), opts.nonce)

    {:error, {:missing_claim, {"aud", _}, _}} =
      :oidcc_token.validate_id_token(raw, context(issuer, keys, "other"), opts.nonce)

    now = System.system_time(:second)

    same_email = Map.put(claims, "email", "sample@example.invalid")
    {:ok, _} = bind(issuer, same_email, now)
    :denied = bind(issuer, Map.put(same_email, "sub", "other"), now)

    for change <- [
          %{"iss" => "other"},
          %{"aud" => "other"},
          %{"azp" => "other"},
          %{"sub" => ""},
          %{"iat" => now + 1}
        ] do
      :denied = bind(issuer, Map.merge(claims, change), now)
    end

    :denied = bind(issuer, claims, claims["exp"])
    {:ok, identity} = bind(issuer, claims, System.system_time(:second))
    session(identity)

    # Exercise the same signed token after actual expiry, without clock overrides.
    remaining = claims["exp"] - System.system_time(:second)
    true = remaining in 0..10
    Process.sleep(1000 * (remaining + 1))
    {:error, :token_expired} = :oidcc_token.validate_id_token(raw, client, opts.nonce)
    Exchange.send_frame(%{done: true})
  end
end

:erlang.process_flag(:sensitive, true)
Logger.configure(level: :none)
{:ok, _} = Application.ensure_all_started(:oidcc)

try do
  false = :jose.crypto_fallback()
  :jose_json_otp = :jose.json_module()
  [] = :telemetry.list_handlers([])
  Fixture.Login.run()
catch
  _, _ ->
    # Report source positions only. Exception values may contain tokens.
    lines = for {Fixture.Login, _, _, info} <- __STACKTRACE__, do: info[:line]
    Fixture.Exchange.send_frame(%{failed: lines})
    System.halt(1)
end
