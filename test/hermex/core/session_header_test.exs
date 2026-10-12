defmodule Hermex.Core.SessionHeaderTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.SessionHeader
  import Hermex.Support.Generators, only: [session_header: 0]

  property "decode(encode(h)) == {:ok, h}" do
    check all(header <- session_header()) do
      assert {:ok, ^header} = SessionHeader.decode(SessionHeader.encode(header))
    end
  end

  property "encode(decode(b)) == b para todo b válido" do
    check all(header <- session_header()) do
      bin = SessionHeader.encode(header)
      assert {:ok, decoded} = SessionHeader.decode(bin)
      assert SessionHeader.encode(decoded) == bin
    end
  end

  property "chunk_bytes é derivado, não armazenado" do
    check all(header <- session_header()) do
      expected = header.samples_per_chunk * header.channels * div(header.bits_per_sample, 8)
      assert SessionHeader.chunk_bytes(header) == expected
    end
  end

  property "todo prefixo próprio de um cabeçalho válido é :truncated" do
    check all(header <- session_header()) do
      full = SessionHeader.encode(header)

      for len <- 0..(byte_size(full) - 1) do
        assert {:error, reason} = SessionHeader.decode(binary_part(full, 0, len))
        assert reason in [:truncated, :bad_magic, :bad_kind]
      end
    end
  end

  property "bytes sobrando são rejeitados" do
    check all(header <- session_header(), extra <- StreamData.binary(min_length: 1)) do
      bin = SessionHeader.encode(header) <> extra
      assert {:error, :trailing_bytes} = SessionHeader.decode(bin)
    end
  end

  test "rejeita magic errado" do
    <<_magic::binary-size(4), rest::binary>> = SessionHeader.encode(valid_header())
    assert {:error, :bad_magic} = SessionHeader.decode("XXXX" <> rest)
  end

  test "rejeita kind errado" do
    <<magic::binary-size(4), _kind, rest::binary>> = SessionHeader.encode(valid_header())
    assert {:error, :bad_kind} = SessionHeader.decode(<<magic::binary, 0x02, rest::binary>>)
  end

  test "rejeita format_version desconhecido" do
    <<prefix::binary-size(5), _version::16, rest::binary>> = SessionHeader.encode(valid_header())

    assert {:error, :unsupported_version} =
             SessionHeader.decode(<<prefix::binary, 2::16, rest::binary>>)
  end

  defp valid_header do
    %SessionHeader{
      session_id: :crypto.strong_rand_bytes(16),
      alg_id: "ed25519",
      public_key: :crypto.strong_rand_bytes(32),
      sample_rate: 16_000,
      channels: 1,
      bits_per_sample: 16,
      samples_per_chunk: 32_000,
      started_at_us: 0
    }
  end
end
