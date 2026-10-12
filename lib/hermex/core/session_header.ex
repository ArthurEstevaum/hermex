defmodule Hermex.Core.SessionHeader do
  @moduledoc """
  Cabeçalho de sessão: os parâmetros assinados no início de toda gravação.

  `kind = 0x01`. Layout (big-endian, campos de tamanho fixo exceto onde
  marcado):

  ```
  offset  tam  campo              tipo
  ------  ---  -----------------  --------
       0    4  magic              "HMX1"
       4    1  kind               u8 = 0x01
       5    2  format_version     u16
       7   16  session_id         bytes
      23  1+L  alg_id             var8   ("ed25519" | "unsigned")
       -  2+M  public_key         var16  (32 bytes, ou 0 em modo unsigned)
       -    4  sample_rate        u32
       -    1  channels           u8
       -    1  bits_per_sample    u8
       -    4  samples_per_chunk  u32
       -    8  started_at_us      u64
  ```

  `format_version` versiona este conjunto de campos; `magic` identifica o
  framing e não muda entre versões.
  """

  alias Hermex.Core.Encoding

  @kind 0x01
  @format_version 1

  @enforce_keys [
    :session_id,
    :alg_id,
    :public_key,
    :sample_rate,
    :channels,
    :bits_per_sample,
    :samples_per_chunk,
    :started_at_us
  ]
  defstruct @enforce_keys ++ [format_version: @format_version]

  @type t :: %__MODULE__{
          format_version: pos_integer(),
          session_id: <<_::128>>,
          alg_id: binary(),
          public_key: binary(),
          sample_rate: pos_integer(),
          channels: pos_integer(),
          bits_per_sample: 8 | 16 | 24 | 32,
          samples_per_chunk: pos_integer(),
          started_at_us: non_neg_integer()
        }

  @type decode_error ::
          :truncated
          | :bad_magic
          | :bad_kind
          | :unsupported_version
          | :trailing_bytes
          | :invalid_sample_rate
          | :invalid_channels
          | :invalid_bits_per_sample
          | :invalid_samples_per_chunk

  @doc "Bytes por bloco de áudio, derivados dos parâmetros do cabeçalho (nunca armazenados)."
  @spec chunk_bytes(t()) :: pos_integer()
  def chunk_bytes(%__MODULE__{} = h) do
    h.samples_per_chunk * h.channels * div(h.bits_per_sample, 8)
  end

  @doc "Codifica o cabeçalho no layout canônico."
  @spec encode(t()) :: binary()
  def encode(%__MODULE__{} = h) do
    Encoding.magic() <>
      Encoding.u8(@kind) <>
      Encoding.u16(h.format_version) <>
      h.session_id <>
      Encoding.var8(h.alg_id) <>
      Encoding.var16(h.public_key) <>
      Encoding.u32(h.sample_rate) <>
      Encoding.u8(h.channels) <>
      Encoding.u8(h.bits_per_sample) <>
      Encoding.u32(h.samples_per_chunk) <>
      Encoding.u64(h.started_at_us)
  end

  @doc "Decodifica e valida um cabeçalho. Rejeita bytes sobrando."
  @spec decode(binary()) :: {:ok, t()} | {:error, decode_error()}
  def decode(bin) when is_binary(bin) do
    with {:ok, magic, rest} <- Encoding.take_bytes(bin, 4),
         :ok <- check(magic == Encoding.magic(), :bad_magic),
         {:ok, kind, rest} <- Encoding.take_u8(rest),
         :ok <- check(kind == @kind, :bad_kind),
         {:ok, version, rest} <- Encoding.take_u16(rest),
         :ok <- check(version == @format_version, :unsupported_version),
         {:ok, session_id, rest} <- Encoding.take_bytes(rest, 16),
         {:ok, alg_id, rest} <- Encoding.take_var8(rest),
         {:ok, public_key, rest} <- Encoding.take_var16(rest),
         {:ok, sample_rate, rest} <- Encoding.take_u32(rest),
         :ok <- check(sample_rate > 0, :invalid_sample_rate),
         {:ok, channels, rest} <- Encoding.take_u8(rest),
         :ok <- check(channels > 0, :invalid_channels),
         {:ok, bits_per_sample, rest} <- Encoding.take_u8(rest),
         :ok <- check(bits_per_sample in [8, 16, 24, 32], :invalid_bits_per_sample),
         {:ok, samples_per_chunk, rest} <- Encoding.take_u32(rest),
         :ok <- check(samples_per_chunk > 0, :invalid_samples_per_chunk),
         {:ok, started_at_us, rest} <- Encoding.take_u64(rest),
         :ok <- check(rest == <<>>, :trailing_bytes) do
      {:ok,
       %__MODULE__{
         format_version: version,
         session_id: session_id,
         alg_id: alg_id,
         public_key: public_key,
         sample_rate: sample_rate,
         channels: channels,
         bits_per_sample: bits_per_sample,
         samples_per_chunk: samples_per_chunk,
         started_at_us: started_at_us
       }}
    end
  end

  defp check(true, _reason), do: :ok
  defp check(false, reason), do: {:error, reason}
end
