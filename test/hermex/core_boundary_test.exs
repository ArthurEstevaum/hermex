defmodule Hermex.CoreBoundaryTest do
  @moduledoc """
  Guarda a regra inviolável do CLAUDE.md: `Hermex.Core.*` nunca chama
  nada com efeito.

  A checagem é na tabela de imports do BEAM compilado, não no texto do
  fonte: grep em código-fonte acusa menções em `@moduledoc` e em strings
  (foi o que aconteceu com o `RecorderState`, cuja documentação explica
  justamente que ele *não* chama `DateTime.utc_now/0`). O que importa é
  o que o módulo realmente chama depois de compilado.

  `:crypto` e `:erlang` não estão na lista: são determinísticos e sem
  efeito, e `Encoding.sha256/1` depende do primeiro.
  """

  use ExUnit.Case, async: true

  @forbidden_modules [File, IO, System, Port, Process, Application, :os, :file, :io]
  @forbidden_mfas [{DateTime, :utc_now, 0}, {DateTime, :utc_now, 1}]

  test "nenhum módulo do core chama efeito proibido" do
    offenders =
      core_modules()
      |> Enum.flat_map(fn module -> Enum.map(imports(module), &{module, &1}) end)
      |> Enum.filter(fn {_module, mfa} -> forbidden?(mfa) end)
      |> Enum.map(fn {module, {called, fun, arity}} ->
        "#{inspect(module)} chama #{inspect(called)}.#{fun}/#{arity}"
      end)

    assert offenders == [],
           "efeito proibido em Hermex.Core.*:\n" <> Enum.join(offenders, "\n")
  end

  test "a checagem está de fato olhando os módulos do core" do
    modules = core_modules()

    assert Hermex.Core.RecorderState in modules
    assert Hermex.Core.Verifier in modules
    assert Enum.count(modules) >= 10
  end

  defp core_modules do
    {:ok, modules} = :application.get_key(:hermex, :modules)
    Enum.filter(modules, &String.starts_with?(inspect(&1), "Hermex.Core."))
  end

  defp imports(module) do
    case :beam_lib.chunks(:code.which(module), [:imports]) do
      {:ok, {^module, [imports: imports]}} -> imports
      _ -> flunk("não consegui ler a tabela de imports de #{inspect(module)}")
    end
  end

  defp forbidden?({called, fun, arity}) do
    called in @forbidden_modules or {called, fun, arity} in @forbidden_mfas
  end
end
