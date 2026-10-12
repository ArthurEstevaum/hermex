defmodule Hermex.Core.ChunkerTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.Chunker

  property "nem perde nem duplica bytes, para qualquer sequência de pushes" do
    check all(
            chunk_bytes <- StreamData.integer(1..64),
            pushes <- StreamData.list_of(StreamData.binary(max_length: 50))
          ) do
      {final, all_chunks} =
        Enum.reduce(pushes, {Chunker.new(chunk_bytes), []}, fn data, {chunker, acc} ->
          {chunker, chunks} = Chunker.push(chunker, data)
          {chunker, acc ++ chunks}
        end)

      {_final, rest} = Chunker.flush(final)

      assert IO.iodata_to_binary(all_chunks) <> rest == IO.iodata_to_binary(pushes)
    end
  end

  property "todo bloco emitido tem exatamente chunk_bytes" do
    check all(
            chunk_bytes <- StreamData.integer(1..64),
            pushes <- StreamData.list_of(StreamData.binary(max_length: 50))
          ) do
      {_final, chunks} =
        Enum.reduce(pushes, {Chunker.new(chunk_bytes), []}, fn data, {chunker, acc} ->
          {chunker, chunks} = Chunker.push(chunker, data)
          {chunker, acc ++ chunks}
        end)

      assert Enum.all?(chunks, &(byte_size(&1) == chunk_bytes))
    end
  end

  property "a sobra após flush é sempre menor que chunk_bytes" do
    check all(
            chunk_bytes <- StreamData.integer(1..64),
            data <- StreamData.binary(max_length: 500)
          ) do
      {chunker, _chunks} = Chunker.push(Chunker.new(chunk_bytes), data)
      {_final, rest} = Chunker.flush(chunker)
      assert byte_size(rest) < chunk_bytes
    end
  end
end
