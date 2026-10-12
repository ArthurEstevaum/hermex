defmodule Hermex.Core.Seal do
  @moduledoc """
  Selo final de uma sessão: total de blocos e hash do último registro.
  `kind = 0x03`.

  Layout (big-endian, 69 bytes fixos):

  ```
  offset  tam  campo              tipo
  ------  ---  -----------------  --------
       0    4  magic              "HMX1"
       4    1  kind               u8 = 0x03
       5   16  session_id         bytes
      21    8  total_chunks       u64
      29   32  last_record_hash   sha256(último registro codificado)
      61    8  sealed_at_us       u64
  ```

  Sessão sem selo (crash, por exemplo) é `:unsealed`, não inválida — ver
  `Hermex.Core.Report`. Sessão com zero blocos usa a mesma convenção do
  genesis do `ChunkRecord`: `total_chunks = 0` e
  `last_record_hash = sha256(cabeçalho codificado)`.
  """

  alias Hermex.Core.Encoding

  @kind 0x03
  @encoded_size 69

  @enforce_keys [:session_id, :total_chunks, :last_record_hash, :sealed_at_us]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          session_id: <<_::128>>,
          total_chunks: non_neg_integer(),
          last_record_hash: <<_::256>>,
          sealed_at_us: non_neg_integer()
        }

  @type decode_error :: :truncated | :bad_magic | :bad_kind | :trailing_bytes

  @spec encoded_size() :: pos_integer()
  def encoded_size, do: @encoded_size

  @spec encode(t()) :: binary()
  def encode(%__MODULE__{} = s) do
    Encoding.magic() <>
      Encoding.u8(@kind) <>
      s.session_id <>
      Encoding.u64(s.total_chunks) <>
      s.last_record_hash <>
      Encoding.u64(s.sealed_at_us)
  end

  @spec decode(binary()) :: {:ok, t()} | {:error, decode_error()}
  def decode(bin) when is_binary(bin) do
    with {:ok, magic, rest} <- Encoding.take_bytes(bin, 4),
         :ok <- check(magic == Encoding.magic(), :bad_magic),
         {:ok, kind, rest} <- Encoding.take_u8(rest),
         :ok <- check(kind == @kind, :bad_kind),
         {:ok, session_id, rest} <- Encoding.take_bytes(rest, 16),
         {:ok, total_chunks, rest} <- Encoding.take_u64(rest),
         {:ok, last_record_hash, rest} <- Encoding.take_bytes(rest, 32),
         {:ok, sealed_at_us, rest} <- Encoding.take_u64(rest),
         :ok <- check(rest == <<>>, :trailing_bytes) do
      {:ok,
       %__MODULE__{
         session_id: session_id,
         total_chunks: total_chunks,
         last_record_hash: last_record_hash,
         sealed_at_us: sealed_at_us
       }}
    end
  end

  defp check(true, _reason), do: :ok
  defp check(false, reason), do: {:error, reason}
end
