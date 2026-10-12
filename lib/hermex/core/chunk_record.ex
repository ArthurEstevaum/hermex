defmodule Hermex.Core.ChunkRecord do
  @moduledoc """
  Registro de um bloco de áudio na cadeia. `kind = 0x02`.

  Layout (big-endian, 101 bytes fixos):

  ```
  offset  tam  campo            tipo
  ------  ---  ---------------  --------
       0    4  magic            "HMX1"
       4    1  kind             u8 = 0x02
       5   16  session_id       bytes
      21    8  index            u64
      29    8  captured_at_us   u64
      37   32  audio_hash       sha256(bytes do áudio do bloco)
      69   32  prev_hash        sha256(registro anterior codificado),
                                 ou sha256(cabeçalho codificado) no bloco 0
  ```

  `prev_hash` encadeia o **registro codificado**, sem tag e sem assinatura:
  a cadeia de hashes e as assinaturas são verificadas independentemente.
  """

  alias Hermex.Core.Encoding

  @kind 0x02
  @encoded_size 101

  @enforce_keys [:session_id, :index, :captured_at_us, :audio_hash, :prev_hash]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          session_id: <<_::128>>,
          index: non_neg_integer(),
          captured_at_us: non_neg_integer(),
          audio_hash: <<_::256>>,
          prev_hash: <<_::256>>
        }

  @type decode_error :: :truncated | :bad_magic | :bad_kind | :trailing_bytes

  @doc "Tamanho em bytes de todo registro codificado."
  @spec encoded_size() :: pos_integer()
  def encoded_size, do: @encoded_size

  @spec encode(t()) :: binary()
  def encode(%__MODULE__{} = r) do
    Encoding.magic() <>
      Encoding.u8(@kind) <>
      r.session_id <>
      Encoding.u64(r.index) <>
      Encoding.u64(r.captured_at_us) <>
      r.audio_hash <>
      r.prev_hash
  end

  @spec decode(binary()) :: {:ok, t()} | {:error, decode_error()}
  def decode(bin) when is_binary(bin) do
    with {:ok, magic, rest} <- Encoding.take_bytes(bin, 4),
         :ok <- check(magic == Encoding.magic(), :bad_magic),
         {:ok, kind, rest} <- Encoding.take_u8(rest),
         :ok <- check(kind == @kind, :bad_kind),
         {:ok, session_id, rest} <- Encoding.take_bytes(rest, 16),
         {:ok, index, rest} <- Encoding.take_u64(rest),
         {:ok, captured_at_us, rest} <- Encoding.take_u64(rest),
         {:ok, audio_hash, rest} <- Encoding.take_bytes(rest, 32),
         {:ok, prev_hash, rest} <- Encoding.take_bytes(rest, 32),
         :ok <- check(rest == <<>>, :trailing_bytes) do
      {:ok,
       %__MODULE__{
         session_id: session_id,
         index: index,
         captured_at_us: captured_at_us,
         audio_hash: audio_hash,
         prev_hash: prev_hash
       }}
    end
  end

  defp check(true, _reason), do: :ok
  defp check(false, reason), do: {:error, reason}
end
