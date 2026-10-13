defmodule Hermex.Core.WavTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.Wav

  @format %{sample_rate: 16_000, channels: 1, bits_per_sample: 16}

  test "cabeçalho conferido byte a byte contra o layout RIFF" do
    # 16 kHz, mono, 16 bits, 4 bytes de áudio.
    # block_align = 1 * 2 = 2; byte_rate = 16000 * 2 = 32000 = 0x7D00
    esperado =
      "RIFF" <>
        <<40, 0, 0, 0>> <>
        "WAVE" <>
        "fmt " <>
        <<16, 0, 0, 0>> <>
        <<1, 0>> <>
        <<1, 0>> <>
        <<0x80, 0x3E, 0, 0>> <>
        <<0x00, 0x7D, 0, 0>> <>
        <<2, 0>> <>
        <<16, 0>> <>
        "data" <>
        <<4, 0, 0, 0>>

    assert Wav.header(@format, 4) == esperado
  end

  test "os campos de tamanho são little-endian" do
    header = Wav.header(@format, 0x01020304)

    assert binary_part(header, 4, 4) == <<0x28, 0x03, 0x02, 0x01>>
    assert binary_part(header, 40, 4) == <<0x04, 0x03, 0x02, 0x01>>
  end

  test "estéreo 8 bits tem block_align 2 e byte_rate correto" do
    header = Wav.header(%{sample_rate: 8_000, channels: 2, bits_per_sample: 8}, 0)

    # byte_rate = 8000 * 2 * 1 = 16000 = 0x3E80
    assert binary_part(header, 32, 2) == <<2, 0>>
    assert binary_part(header, 28, 4) == <<0x80, 0x3E, 0, 0>>
  end

  property "o cabeçalho tem sempre 44 bytes" do
    check all(
            sample_rate <- StreamData.integer(1..192_000),
            channels <- StreamData.integer(1..8),
            bits <- StreamData.member_of([8, 16, 24, 32]),
            data_size <- StreamData.integer(0..100_000)
          ) do
      format = %{sample_rate: sample_rate, channels: channels, bits_per_sample: bits}

      assert byte_size(Wav.header(format, data_size)) == Wav.header_size()
    end
  end

  property "encode acrescenta só o cabeçalho e preserva o áudio" do
    check all(pcm <- StreamData.binary(max_length: 500)) do
      wav = Wav.encode(pcm, @format) |> IO.iodata_to_binary()

      assert byte_size(wav) == Wav.header_size() + byte_size(pcm)
      assert binary_part(wav, Wav.header_size(), byte_size(pcm)) == pcm
      assert Wav.header(@format, byte_size(pcm)) == binary_part(wav, 0, Wav.header_size())
    end
  end

  property "encode aceita iodata sem achatar antes" do
    check all(parts <- StreamData.list_of(StreamData.binary(max_length: 50))) do
      wav = Wav.encode(parts, @format) |> IO.iodata_to_binary()
      juntos = IO.iodata_to_binary(parts)

      assert byte_size(wav) == Wav.header_size() + byte_size(juntos)
      assert binary_part(wav, Wav.header_size(), byte_size(juntos)) == juntos
    end
  end

  test "payload maior que o limite do formato é rejeitado" do
    assert_raise FunctionClauseError, fn ->
      Wav.header(@format, Wav.max_data_size() + 1)
    end
  end
end
