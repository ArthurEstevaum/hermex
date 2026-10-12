defmodule Hermex.CoreBoundaryTest do
  @moduledoc """
  Guarda a regra inviolável do CLAUDE.md: `Hermex.Core.*` nunca chama coisa
  com efeito. Versão barata do que a lib `boundary` faria em compile-time.
  """

  use ExUnit.Case, async: true

  @forbidden ~r/\b(File\.|IO\.|System\.|Port\.|Process\.|:os\.|DateTime\.utc_now)/

  test "nenhum módulo do core referencia efeitos proibidos" do
    offenders =
      Path.wildcard("lib/hermex/core/**/*.ex")
      |> Enum.flat_map(fn path ->
        path
        |> File.read!()
        |> String.split("\n")
        |> Enum.with_index(1)
        |> Enum.filter(fn {line, _n} -> Regex.match?(@forbidden, line) end)
        |> Enum.map(fn {line, n} -> "#{path}:#{n}: #{String.trim(line)}" end)
      end)

    assert offenders == [],
           "efeito proibido encontrado em lib/hermex/core/:\n" <> Enum.join(offenders, "\n")
  end
end
