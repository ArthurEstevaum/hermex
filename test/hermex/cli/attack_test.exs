defmodule Hermex.CLI.AttackTest do
  @moduledoc """
  Trava a matriz de resultados da demonstração.

  Esta é a regressão de um bug real: o cenário `rewrite_chain` aparecia
  como detectado no modo só-hash porque o atacante simulado mantinha o
  selo antigo. Um atacante que recalcula a cadeia também recalcula o
  selo — isso é de graça. O que ele não consegue é assinar.
  """

  use ExUnit.Case, async: true

  alias Hermex.CLI.Attack

  setup_all do
    %{matrix: Map.new(Attack.run(), &{&1.scenario, {&1.unsigned, &1.signed}})}
  end

  describe "edições desleixadas: os dois modos pegam" do
    test "mutar um byte do áudio", %{matrix: matrix} do
      assert matrix.mutate_byte == {:detected, :detected}
    end

    test "remover um bloco do meio", %{matrix: matrix} do
      assert matrix.remove_block == {:detected, :detected}
    end

    test "trocar dois blocos de lugar", %{matrix: matrix} do
      assert matrix.swap_blocks == {:detected, :detected}
    end
  end

  describe "o que só a assinatura pega" do
    test "reescrever um bloco e recalcular cadeia e selo", %{matrix: matrix} do
      assert matrix.rewrite_chain == {:undetected, :detected}
    end

    test "apagar o fim da sessão e refazer o selo", %{matrix: matrix} do
      assert matrix.truncate_sealed == {:undetected, :detected}
    end
  end

  describe "o que nenhum dos dois pega" do
    test "apagar o fim de uma sessão sem selo", %{matrix: matrix} do
      assert matrix.truncate_unsealed == {:undetected, :undetected}
    end
  end

  test "sessão sem selo é :undetected, não detecção — :unsealed é estado legítimo" do
    report = %Hermex.Core.Report{header_valid?: true, blocks: [], session_status: :unsealed}

    assert Attack.outcome(report) == :undetected
  end

  test "cada cenário tem nome e explicação" do
    for result <- Attack.run() do
      assert is_binary(result.name) and result.name != ""
      assert is_binary(result.explanation) and result.explanation != ""
    end
  end
end
