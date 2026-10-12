defmodule Hermex.Core.RecorderStateTest do
  @moduledoc """
  O reducer é testado sem processo, sem microfone e sem disco — é o
  ponto de ter toda a decisão num `(estado, evento) -> {estado, comandos}`.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.{Chain, ChunkRecord, RecorderState, Seal, SessionHeader}

  @chunk_bytes 8
  @now 1_234_567

  describe "blocos" do
    test "áudio insuficiente para um bloco não gera comando" do
      state = state()

      assert {state, []} = RecorderState.handle(state, {:audio, <<1, 2, 3>>}, @now)
      assert {_state, []} = RecorderState.handle(state, {:audio, <<4, 5>>}, @now)
    end

    test "um evento pode completar vários blocos de uma vez" do
      bytes = :binary.copy(<<7>>, @chunk_bytes * 3)

      {state, commands} = RecorderState.handle(state(), {:audio, bytes}, @now)

      assert [
               {:sign_and_store, %ChunkRecord{index: 0}, _},
               {:sign_and_store, %ChunkRecord{index: 1}, _},
               {:sign_and_store, %ChunkRecord{index: 2}, _}
             ] = commands

      assert state.next_index == 3
    end

    test "o bloco 0 encadeia a partir do cabeçalho" do
      header = header()

      {_state, [{:sign_and_store, record, _audio}]} =
        RecorderState.handle(RecorderState.new(header), {:audio, chunk()}, @now)

      assert record.prev_hash == Chain.genesis_prev_hash(header)
    end

    test "cada bloco encadeia a partir do anterior" do
      {_state, commands} =
        RecorderState.handle(state(), {:audio, :binary.copy(<<9>>, @chunk_bytes * 2)}, @now)

      [{:sign_and_store, first, _}, {:sign_and_store, second, _}] = commands

      assert Chain.link_ok?(first, second)
    end

    test "o comando carrega o áudio do bloco, não só o registro" do
      audio = chunk()

      {_state, [{:sign_and_store, record, emitted_audio}]} =
        RecorderState.handle(state(), {:audio, audio}, @now)

      assert emitted_audio == audio
      assert record.audio_hash == :crypto.hash(:sha256, audio)
    end

    property "nenhum byte vira registro antes de completar um bloco" do
      check all(pushes <- StreamData.list_of(StreamData.binary(max_length: 20))) do
        {state, total} =
          Enum.reduce(pushes, {state(), 0}, fn bytes, {state, total} ->
            {state, commands} = RecorderState.handle(state, {:audio, bytes}, @now)
            {state, total + length(commands)}
          end)

        pushed = pushes |> Enum.join() |> byte_size()

        assert total == div(pushed, @chunk_bytes)
        assert state.next_index == total
      end
    end
  end

  describe ":stop" do
    test "sela com o total de blocos e o hash do último registro" do
      {state, [{:sign_and_store, last_record, _}]} =
        RecorderState.handle(state(), {:audio, chunk()}, @now)

      {_state, [{:seal, seal}]} = RecorderState.handle(state, :stop, @now + 1)

      assert %Seal{total_chunks: 1, sealed_at_us: sealed_at} = seal
      assert sealed_at == @now + 1
      assert seal.last_record_hash == Chain.record_hash(last_record)
    end

    test "sessão sem nenhum bloco sela com o hash do cabeçalho" do
      header = header()

      {_state, [{:seal, seal}]} =
        RecorderState.handle(RecorderState.new(header), :stop, @now)

      assert seal.total_chunks == 0
      assert seal.last_record_hash == Chain.genesis_prev_hash(header)
    end

    test "o rabo parcial não vira registro nem entra no selo" do
      {state, []} = RecorderState.handle(state(), {:audio, <<1, 2, 3>>}, @now)
      {_state, [{:seal, seal}]} = RecorderState.handle(state, :stop, @now)

      assert seal.total_chunks == 0
    end

    test "depois de :stop, todo evento é ignorado (não sela duas vezes)" do
      {state, [{:seal, _seal}]} = RecorderState.handle(state(), :stop, @now)

      assert {state, []} = RecorderState.handle(state, :stop, @now)
      assert {_state, []} = RecorderState.handle(state, {:audio, chunk()}, @now)
    end
  end

  defp chunk, do: :binary.copy(<<42>>, @chunk_bytes)

  defp state, do: RecorderState.new(header())

  defp header do
    %SessionHeader{
      session_id: :crypto.strong_rand_bytes(16),
      alg_id: "unsigned",
      public_key: <<>>,
      sample_rate: 8,
      channels: 1,
      bits_per_sample: 16,
      samples_per_chunk: div(@chunk_bytes, 2),
      started_at_us: 0
    }
  end
end
