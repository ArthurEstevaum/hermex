defmodule Hermex.CLI.RenderTest do
  @moduledoc """
  Testes de fumaça da apresentação: garantem que cada caminho renderiza
  sem estourar (`Owl.Table.new/2` não aceita lista vazia, por exemplo) e
  que as ressalvas obrigatórias do CLAUDE.md aparecem na tela.
  """

  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias Hermex.CLI.{Attack, Render}
  alias Hermex.Core.{Report, SessionHeader, Signed}

  describe "verify_report" do
    test "sessão válida mostra o status e as ressalvas" do
      output = capture_io(fn -> Render.verify_report(report(), session()) end)

      assert output =~ "cabeçalho íntegro"
      assert output =~ "sealed"
      assert output =~ "timestamp é autodeclarado"
      assert output =~ "não de quem ela é"
      assert output =~ "Use --alg para fixá-lo"
    end

    test "com --alg a ressalva muda para algoritmo fixado" do
      output = capture_io(fn -> Render.verify_report(report(), session(), pinned_alg?: true) end)

      assert output =~ "Algoritmo fixado por --alg"
      refute output =~ "Use --alg para fixá-lo"
    end

    test "falhas aparecem na tabela" do
      report = %{report() | blocks: [{0, :ok}, {1, :bad_signature}, {2, :audio_mismatch}]}
      output = capture_io(fn -> Render.verify_report(report, session()) end)

      assert output =~ "assinatura inválida"
      assert output =~ "áudio não bate com o hash"
    end

    test "sessão sem nenhum bloco não estoura" do
      report = %{report() | blocks: [], session_status: :unsealed}
      output = capture_io(fn -> Render.verify_report(report, session()) end)

      assert output =~ "nenhum bloco"
      assert output =~ "unsealed"
    end

    test "áudio apensado é denunciado" do
      session = %{session() | extra_audio_bytes: 13}
      output = capture_io(fn -> Render.verify_report(report(), session) end)

      assert output =~ "ÁUDIO APENSADO"
      assert output =~ "13 bytes"
    end

    test "modo só-hash mostra que não há chave" do
      header = %{header() | alg_id: "unsigned", public_key: <<>>}
      session = %{session() | header: %Signed{payload: header, signature: <<>>}}
      output = capture_io(fn -> Render.verify_report(report(), session) end)

      assert output =~ "modo só-hash"
    end

    test "todo status de bloco tem rótulo" do
      blocks =
        Enum.with_index([
          :ok,
          :bad_signature,
          :audio_mismatch,
          :broken_link,
          :wrong_session,
          :out_of_order
        ])
        |> Enum.map(fn {status, index} -> {index, status} end)

      output = capture_io(fn -> Render.verify_report(%{report() | blocks: blocks}, session()) end)

      assert output =~ "elo da cadeia quebrado"
      assert output =~ "bloco de outra sessão"
      assert output =~ "índice fora de ordem"
    end

    test "todo status de sessão tem rótulo" do
      for status <- [:sealed, :unsealed, :seal_mismatch, :truncated] do
        output =
          capture_io(fn ->
            Render.verify_report(%{report() | session_status: status}, session())
          end)

        assert output =~ to_string(status)
      end
    end
  end

  test "clip_report explica o que o primeiro bloco não prova" do
    report = %Report{header_valid?: nil, blocks: [{3, :ok}, {4, :ok}], session_status: nil}
    output = capture_io(fn -> Render.clip_report(report, 3..4) end)

    assert output =~ "blocos 3..4"
    assert output =~ "não tem elo verificável"
  end

  test "recording_chunk mostra índice, tempo e medidor" do
    output = capture_io(fn -> Render.recording_chunk(7, 0.5, 16.0) end)

    assert output =~ "bloco"
    assert output =~ "7"
    assert output =~ "assinado"
    assert output =~ "▇"
  end

  test "attack_results renderiza todos os cenários" do
    output = capture_io(fn -> Attack.run() |> Render.attack_results() end)

    assert output =~ "detectado"
    assert output =~ "passou despercebido"
    assert output =~ "para isso que o selo existe"
  end

  defp report do
    %Report{header_valid?: true, blocks: [{0, :ok}, {1, :ok}], session_status: :sealed}
  end

  defp session do
    %{
      header: %Signed{payload: header(), signature: :crypto.strong_rand_bytes(64)},
      records: [],
      audio_chunks: [],
      seal: nil,
      extra_audio_bytes: 0
    }
  end

  defp header do
    %SessionHeader{
      session_id: :crypto.strong_rand_bytes(16),
      alg_id: "ed25519",
      public_key: :crypto.strong_rand_bytes(32),
      sample_rate: 16_000,
      channels: 1,
      bits_per_sample: 16,
      samples_per_chunk: 32_000,
      started_at_us: 1_700_000_000_000_000
    }
  end
end
