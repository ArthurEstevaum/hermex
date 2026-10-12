defmodule Hermex.Core.SealTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.Seal
  import Hermex.Support.Generators, only: [session_id: 0, hash: 0]

  def seal do
    gen all(
          session_id <- session_id(),
          total_chunks <- StreamData.integer(0..18_446_744_073_709_551_615),
          last_record_hash <- hash(),
          sealed_at_us <- StreamData.integer(0..18_446_744_073_709_551_615)
        ) do
      %Seal{
        session_id: session_id,
        total_chunks: total_chunks,
        last_record_hash: last_record_hash,
        sealed_at_us: sealed_at_us
      }
    end
  end

  property "decode(encode(s)) == {:ok, s}" do
    check all(s <- seal()) do
      assert {:ok, ^s} = Seal.decode(Seal.encode(s))
    end
  end

  property "todo selo codificado tem exatamente encoded_size/0 bytes" do
    check all(s <- seal()) do
      assert byte_size(Seal.encode(s)) == Seal.encoded_size()
    end
  end

  property "bytes sobrando são rejeitados" do
    check all(s <- seal(), extra <- StreamData.binary(min_length: 1)) do
      assert {:error, :trailing_bytes} = Seal.decode(Seal.encode(s) <> extra)
    end
  end

  property "todo prefixo próprio de um selo válido é :truncated" do
    check all(s <- seal()) do
      full = Seal.encode(s)

      for len <- 0..(byte_size(full) - 1) do
        assert {:error, reason} = Seal.decode(binary_part(full, 0, len))
        assert reason in [:truncated, :bad_magic, :bad_kind]
      end
    end
  end
end
