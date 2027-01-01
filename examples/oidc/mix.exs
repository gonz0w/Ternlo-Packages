defmodule OidcExample.MixProject do
  use Mix.Project

  def project do
    [
      app: :oidc_example,
      version: "0.1.0",
      deps: [{:oidcc, "== 3.9.2"}]
    ]
  end
end
