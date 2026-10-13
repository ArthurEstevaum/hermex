defmodule Hermex.Core.Wav do
  @moduledoc """
  Embrulha PCM bruto num WAV canônico de 44 bytes de cabeçalho, para que
  a gravação possa ser ouvida em qualquer player.

  **Atenção à endianness:** WAV é little-endian, ao contrário de todo o
  formato assinado do Hermex, que é big-endian. São convenções alheias
  convivendo no mesmo projeto.

  Nada aqui entra no que é assinado: o WAV é um empacotamento de saída,
  e o acréscimo do cabeçalho faz o arquivo deixar de ser byte a byte
  igual ao áudio que foi verificado.

  O áudio que o ffmpeg produz já é diretamente compatível: `u8` casa com
  o PCM de 8 bits sem sinal do WAV, e `s16le`/`s24le`/`s32le` casam com
  os de 16/24/32 bits com sinal.
  """

  @header_size 44

  # Campos de tamanho são u32, e o ChunkSize ainda soma 36 ao payload.
  @max_data_size 4_294_967_295 - 36

  @typedoc "Parâmetros de formato, iguais aos campos de mesmo nome do `SessionHeader`."
  @type format :: %{
          sample_rate: pos_integer(),
          channels: pos_integer(),
          bits_per_sample: 8 | 16 | 24 | 32
        }

  @doc "Tamanho do cabeçalho, sempre 44 bytes para PCM."
  @spec header_size() :: pos_integer()
  def header_size, do: @header_size

  @doc "Maior payload de áudio que cabe num WAV."
  @spec max_data_size() :: pos_integer()
  def max_data_size, do: @max_data_size

  @doc "Cabeçalho RIFF/WAVE para um payload de `data_size` bytes."
  @spec header(format(), non_neg_integer()) :: binary()
  def header(%{} = format, data_size)
      when is_integer(data_size) and data_size >= 0 and data_size <= @max_data_size do
    %{sample_rate: sample_rate, channels: channels, bits_per_sample: bits_per_sample} = format

    block_align = channels * div(bits_per_sample, 8)
    byte_rate = sample_rate * block_align

    <<
      "RIFF",
      36 + data_size::little-unsigned-integer-size(32),
      "WAVE",
      "fmt ",
      # tamanho do bloco fmt para PCM
      16::little-unsigned-integer-size(32),
      # 1 = PCM sem compressão
      1::little-unsigned-integer-size(16),
      channels::little-unsigned-integer-size(16),
      sample_rate::little-unsigned-integer-size(32),
      byte_rate::little-unsigned-integer-size(32),
      block_align::little-unsigned-integer-size(16),
      bits_per_sample::little-unsigned-integer-size(16),
      "data",
      data_size::little-unsigned-integer-size(32)
    >>
  end

  @doc """
  WAV completo: cabeçalho + o PCM, sem copiar o áudio (devolve iodata).
  """
  @spec encode(iodata(), format()) :: iodata()
  def encode(pcm, %{} = format) do
    # `:erlang.iolist_size/1`, não `IO.iodata_length/1`: são a mesma
    # coisa, mas o core não pode tocar no módulo IO nem para uma função
    # pura — ver Hermex.CoreBoundaryTest.
    [header(format, :erlang.iolist_size(pcm)), pcm]
  end
end
