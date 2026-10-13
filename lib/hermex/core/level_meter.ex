defmodule Hermex.Core.LevelMeter do
  @moduledoc """
  RMS de um bloco de áudio PCM, normalizado em `0.0..1.0`, para o medidor
  de nível da CLI.

  É só apresentação: nada aqui entra no que é assinado. As amostras são
  little-endian, com sinal, exceto 8 bits, que o ffmpeg entrega como
  `u8` (sem sinal, centrado em 128).
  """

  @doc """
  RMS normalizado do bloco. Bloco vazio (ou sem nenhuma amostra completa)
  vale `0.0`.
  """
  @spec rms(binary(), 8 | 16 | 24 | 32) :: float()
  def rms(audio, 8) do
    normalize(for(<<s::unsigned-integer-size(8) <- audio>>, do: s - 128), 128)
  end

  def rms(audio, 16) do
    normalize(for(<<s::little-signed-integer-size(16) <- audio>>, do: s), 32_768)
  end

  def rms(audio, 24) do
    normalize(for(<<s::little-signed-integer-size(24) <- audio>>, do: s), 8_388_608)
  end

  def rms(audio, 32) do
    normalize(for(<<s::little-signed-integer-size(32) <- audio>>, do: s), 2_147_483_648)
  end

  defp normalize([], _full_scale), do: 0.0

  defp normalize(samples, full_scale) do
    sum_of_squares = Enum.reduce(samples, 0, fn sample, acc -> acc + sample * sample end)
    rms = :math.sqrt(sum_of_squares / length(samples))

    min(rms / full_scale, 1.0)
  end
end
