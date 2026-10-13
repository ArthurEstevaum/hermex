defmodule Hermex.Build.MuslRuntime do
  @moduledoc """
  Garante que `deps/burrito/src/musl-runtime.so` exista antes do build do
  wrapper.

  O `wrapper.zig` faz `@embedFile("musl-runtime.so")` sem condição, mas o
  passo que baixa esse arquivo (`Burrito.Steps.Fetch.FetchMusl`) só casa
  com `erts_source: {:precompiled, _}`. Como fixamos a ERTS por URL, ele
  seria pulado e o zig falharia com `FileNotFound`.

  Em vez de duplicar a URL e o hash do Burrito aqui, roda-se o passo
  oficial deles com um alvo fingido e devolve-se o original — o que
  importa levar adiante é o `extra_build_env` que ele acrescenta.

  Vive no mix.exs de propósito (é código de build, não vai no release) e
  mexe nos structs por atualização de mapa em vez de `%Context{}`: assim
  o módulo não exige o Burrito carregado quando o mix.exs é avaliado
  pela primeira vez, antes de `mix deps.get`.
  """

  def execute(context) do
    target = context.target
    pretend = %{target | erts_source: {:precompiled, version: "fixada-por-url"}}
    updated = Burrito.Steps.Fetch.FetchMusl.execute(%{context | target: pretend})
    %{updated | target: target}
  end
end

defmodule Hermex.MixProject do
  use Mix.Project

  def project do
    [
      app: :hermex,
      version: "0.1.0",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      escript: [main_module: Hermex.CLI],
      releases: releases(),
      deps: deps(),
      dialyzer: [plt_add_apps: [:mix, :ex_unit]]
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger, :crypto],
      mod: {Hermex.Application, []}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Binário único com a ERTS embutida, para rodar em máquina sem Erlang
  # instalado. Outros alvos (darwin, windows) são uma linha a mais aqui,
  # mas exigem cross-compilação e não foram testados.
  #
  # A ERTS embutida é a build musl universal do Burrito, não a do nix: a
  # do nix está ligada à glibc do nix store e, fora daquele ambiente, o
  # loader quebra (`undefined symbol: __nptl_change_stack_perm`). A musl
  # é justamente o que torna o binário portátil entre distros.
  #
  # A versão tem que ser a mesma da OTP que compila o release, porque o
  # passo que troca as NIFs casa diretórios por nome versionado. É para
  # isso que existe o shell `nix develop .#release`, fixado na mesma
  # OTP 28.1.
  @erts_url "https://beam-machine-universal.b-cdn.net/OTP-28.1/linux/x86_64/any/otp_28.1_linux_any_x86_64.tar.gz"

  defp releases do
    [
      hermex: [
        steps: [:assemble, &Burrito.wrap/1],
        burrito: [
          extra_steps: [fetch: [post: [Hermex.Build.MuslRuntime]]],
          targets: [
            linux: [
              os: :linux,
              cpu: :x86_64,
              custom_erts: System.get_env("HERMEX_ERTS") || @erts_url
            ]
          ]
        ]
      ]
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:jason, "~> 1.4"},
      {:owl, "~> 0.12"},
      {:stream_data, "~> 1.1", only: :test},
      {:mox, "~> 1.2", only: :test},
      {:burrito, "~> 1.6", runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false}
    ]
  end
end
