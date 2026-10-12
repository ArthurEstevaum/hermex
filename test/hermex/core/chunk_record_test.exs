defmodule Hermex.Core.ChunkRecordTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.ChunkRecord
  import Hermex.Support.Generators, only: [chunk_record: 0]

  property "decode(encode(r)) == {:ok, r}" do
    check all(record <- chunk_record()) do
      assert {:ok, ^record} = ChunkRecord.decode(ChunkRecord.encode(record))
    end
  end

  property "encode(decode(b)) == b para todo b válido" do
    check all(record <- chunk_record()) do
      bin = ChunkRecord.encode(record)
      assert {:ok, decoded} = ChunkRecord.decode(bin)
      assert ChunkRecord.encode(decoded) == bin
    end
  end

  property "todo registro codificado tem exatamente encoded_size/0 bytes" do
    check all(record <- chunk_record()) do
      assert byte_size(ChunkRecord.encode(record)) == ChunkRecord.encoded_size()
    end
  end

  property "todo prefixo próprio de um registro válido é :truncated" do
    check all(record <- chunk_record()) do
      full = ChunkRecord.encode(record)

      for len <- 0..(byte_size(full) - 1) do
        assert {:error, reason} = ChunkRecord.decode(binary_part(full, 0, len))
        assert reason in [:truncated, :bad_magic, :bad_kind]
      end
    end
  end

  property "bytes sobrando são rejeitados" do
    check all(record <- chunk_record(), extra <- StreamData.binary(min_length: 1)) do
      bin = ChunkRecord.encode(record) <> extra
      assert {:error, :trailing_bytes} = ChunkRecord.decode(bin)
    end
  end
end
