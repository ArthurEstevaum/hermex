defmodule Hermex.Core.Signed do
  @moduledoc """
  Um payload (cabeçalho, registro ou selo) junto da sua assinatura.

  Os structs de conteúdo nunca carregam `signature`, para que `encode/1`
  jamais possa incluir ou esquecer a assinatura por acidente. `message/1`
  monta exatamente os bytes que o `Hermex.Ports.Signer` assina e verifica:
  `tag(kind) <> encode(payload)`.
  """

  alias Hermex.Core.{ChunkRecord, Encoding, Seal, SessionHeader}

  @type payload :: SessionHeader.t() | ChunkRecord.t() | Seal.t()

  @enforce_keys [:payload, :signature]
  defstruct @enforce_keys

  @type t :: %__MODULE__{payload: payload(), signature: binary()}

  @doc "Bytes assinados/verificados para um payload, com a tag de domínio correta."
  @spec message(payload()) :: binary()
  def message(%SessionHeader{} = header) do
    Encoding.tag(:header) <> SessionHeader.encode(header)
  end

  def message(%ChunkRecord{} = record) do
    Encoding.tag(:chunk) <> ChunkRecord.encode(record)
  end

  def message(%Seal{} = seal) do
    Encoding.tag(:seal) <> Seal.encode(seal)
  end
end
