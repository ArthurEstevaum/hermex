defmodule Hermex.Core.EncodingTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.Encoding

  describe "tags" do
    test "nenhuma tag é prefixo de outra" do
      tags = for kind <- [:header, :chunk, :seal], do: Encoding.tag(kind)

      for a <- tags, b <- tags, a != b do
        refute String.starts_with?(a, b), "#{inspect(b)} é prefixo de #{inspect(a)}"
      end
    end
  end

  describe "u8/u16/u32/u64 roundtrip" do
    property "take_u8(u8(n)) == {:ok, n, rest}" do
      check all(n <- integer(0..255), rest <- binary()) do
        assert {:ok, ^n, ^rest} = Encoding.take_u8(Encoding.u8(n) <> rest)
      end
    end

    property "take_u16(u16(n)) == {:ok, n, rest}" do
      check all(n <- integer(0..65_535), rest <- binary()) do
        assert {:ok, ^n, ^rest} = Encoding.take_u16(Encoding.u16(n) <> rest)
      end
    end

    property "take_u32(u32(n)) == {:ok, n, rest}" do
      check all(n <- integer(0..4_294_967_295), rest <- binary()) do
        assert {:ok, ^n, ^rest} = Encoding.take_u32(Encoding.u32(n) <> rest)
      end
    end

    property "take_u64(u64(n)) == {:ok, n, rest}" do
      check all(n <- integer(0..18_446_744_073_709_551_615), rest <- binary()) do
        assert {:ok, ^n, ^rest} = Encoding.take_u64(Encoding.u64(n) <> rest)
      end
    end
  end

  describe "var8/var16 roundtrip" do
    property "take_var8(var8(bin)) == {:ok, bin, rest}" do
      check all(bin <- binary(max_length: 255), rest <- binary()) do
        assert {:ok, ^bin, ^rest} = Encoding.take_var8(Encoding.var8(bin) <> rest)
      end
    end

    property "take_var16(var16(bin)) == {:ok, bin, rest}" do
      check all(bin <- binary(max_length: 300), rest <- binary()) do
        assert {:ok, ^bin, ^rest} = Encoding.take_var16(Encoding.var16(bin) <> rest)
      end
    end
  end

  describe "truncamento" do
    property "take_u64 nunca aceita menos de 8 bytes" do
      check all(bin <- binary(max_length: 7)) do
        assert {:error, :truncated} = Encoding.take_u64(bin)
      end
    end

    property "take_bytes(bin, n) com bin curto é sempre :truncated" do
      check all(
              n <- positive_integer(),
              bin <- binary(max_length: 50)
            ) do
        if byte_size(bin) < n do
          assert {:error, :truncated} = Encoding.take_bytes(bin, n)
        end
      end
    end

    property "todo prefixo próprio da codificação de u64 é truncado" do
      check all(n <- integer(0..18_446_744_073_709_551_615)) do
        full = Encoding.u64(n)

        for len <- 0..7 do
          assert {:error, :truncated} = Encoding.take_u64(binary_part(full, 0, len))
        end
      end
    end
  end
end
