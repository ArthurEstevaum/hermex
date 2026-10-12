defmodule Hermex.Core.ChainTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.{Chain, ChunkRecord}
  import Hermex.Support.Generators, only: [session_header: 0]

  defp build_chain(header, n) do
    genesis = Chain.genesis_prev_hash(header)

    Enum.reduce(0..(n - 1), {genesis, []}, fn i, {prev_hash, acc} ->
      record = Chain.build(header.session_id, i, i, <<i::32>>, prev_hash)
      {Chain.record_hash(record), acc ++ [record]}
    end)
    |> elem(1)
  end

  property "cadeias construídas por build/5 encadeiam corretamente" do
    check all(header <- session_header(), n <- StreamData.integer(1..20)) do
      records = build_chain(header, n)

      assert hd(records).prev_hash == Chain.genesis_prev_hash(header)

      records
      |> Enum.zip(tl(records))
      |> Enum.each(fn {prev, curr} -> assert Chain.link_ok?(prev, curr) end)
    end
  end

  property "mutar qualquer byte de um registro anterior quebra o elo" do
    check all(
            header <- session_header(),
            n <- StreamData.integer(2..10),
            pos <- StreamData.integer(5..(ChunkRecord.encoded_size() - 1)),
            delta <- StreamData.integer(1..255)
          ) do
      records = build_chain(header, n)
      [first, second | _] = records

      mutated = flip_byte(first, pos, delta)

      refute Chain.link_ok?(mutated, second)
    end
  end

  defp flip_byte(%ChunkRecord{} = record, pos, delta) do
    bin = ChunkRecord.encode(record)
    <<before::binary-size(^pos), byte, rest::binary>> = bin
    flipped = Bitwise.bxor(byte, delta)
    {:ok, mutated} = ChunkRecord.decode(<<before::binary, flipped, rest::binary>>)
    mutated
  end
end
