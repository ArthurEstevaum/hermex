defmodule Hermex.Core.Encoding do
  @moduledoc """
  Primitivas de codificação binária canônica usadas por todo registro assinado.

  Inteiros são big-endian e sem sinal. Campos de tamanho variável levam um
  prefixo de tamanho explícito (nunca um terminador). Nenhuma função aqui
  tem efeito: isso é puro cálculo sobre bytes.
  """

  @magic "HMX1"

  @tags %{
    header: "hermex/v1/header",
    chunk: "hermex/v1/chunk",
    seal: "hermex/v1/seal"
  }

  @type take_result(t) :: {:ok, t, binary()} | {:error, :truncated}

  @doc "Os 4 bytes de framing no início de todo registro Hermex."
  @spec magic() :: <<_::32>>
  def magic, do: @magic

  @doc """
  Prefixo de separação de domínio para a mensagem assinada de cada tipo.

  Os três comprimentos (16, 15, 14 bytes) são diferentes, então nenhuma tag
  é prefixo de outra: concatenar `tag(kind) <> bytes` nunca é ambíguo entre
  os três tipos.
  """
  @spec tag(:header | :chunk | :seal) :: binary()
  def tag(kind), do: Map.fetch!(@tags, kind)

  @doc "SHA-256 de `bin`."
  @spec sha256(binary()) :: <<_::256>>
  def sha256(bin) when is_binary(bin), do: :crypto.hash(:sha256, bin)

  @spec u8(0..255) :: <<_::8>>
  def u8(n) when is_integer(n) and n in 0..255, do: <<n::big-unsigned-integer-size(8)>>

  @spec u16(0..65_535) :: <<_::16>>
  def u16(n) when is_integer(n) and n in 0..65_535,
    do: <<n::big-unsigned-integer-size(16)>>

  @spec u32(0..4_294_967_295) :: <<_::32>>
  def u32(n) when is_integer(n) and n in 0..4_294_967_295,
    do: <<n::big-unsigned-integer-size(32)>>

  @spec u64(0..18_446_744_073_709_551_615) :: <<_::64>>
  def u64(n) when is_integer(n) and n in 0..18_446_744_073_709_551_615,
    do: <<n::big-unsigned-integer-size(64)>>

  @doc "Campo variável com prefixo de tamanho de 1 byte (até 255 bytes)."
  @spec var8(binary()) :: binary()
  def var8(bin) when is_binary(bin) and byte_size(bin) <= 255, do: u8(byte_size(bin)) <> bin

  @doc "Campo variável com prefixo de tamanho de 2 bytes (até 65535 bytes)."
  @spec var16(binary()) :: binary()
  def var16(bin) when is_binary(bin) and byte_size(bin) <= 65_535,
    do: u16(byte_size(bin)) <> bin

  @spec take_u8(binary()) :: take_result(0..255)
  def take_u8(<<n::big-unsigned-integer-size(8), rest::binary>>), do: {:ok, n, rest}
  def take_u8(_), do: {:error, :truncated}

  @spec take_u16(binary()) :: take_result(0..65_535)
  def take_u16(<<n::big-unsigned-integer-size(16), rest::binary>>), do: {:ok, n, rest}
  def take_u16(_), do: {:error, :truncated}

  @spec take_u32(binary()) :: take_result(0..4_294_967_295)
  def take_u32(<<n::big-unsigned-integer-size(32), rest::binary>>), do: {:ok, n, rest}
  def take_u32(_), do: {:error, :truncated}

  @spec take_u64(binary()) :: take_result(0..18_446_744_073_709_551_615)
  def take_u64(<<n::big-unsigned-integer-size(64), rest::binary>>), do: {:ok, n, rest}
  def take_u64(_), do: {:error, :truncated}

  @spec take_bytes(binary(), non_neg_integer()) :: take_result(binary())
  def take_bytes(bin, n) when byte_size(bin) >= n do
    <<head::binary-size(^n), rest::binary>> = bin
    {:ok, head, rest}
  end

  def take_bytes(_bin, _n), do: {:error, :truncated}

  @spec take_var8(binary()) :: take_result(binary())
  def take_var8(bin) do
    with {:ok, len, rest} <- take_u8(bin) do
      take_bytes(rest, len)
    end
  end

  @spec take_var16(binary()) :: take_result(binary())
  def take_var16(bin) do
    with {:ok, len, rest} <- take_u16(bin) do
      take_bytes(rest, len)
    end
  end
end
