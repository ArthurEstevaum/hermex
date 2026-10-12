defmodule Hermex.Core.Chain do
  @moduledoc """
  Encadeamento de registros por hash.

  `Chain` só decide o elo entre registros consecutivos (`prev_hash`). Não
  checa `session_id` nem monotonicidade de `index` — isso é responsabilidade
  do `Hermex.Core.Verifier`, que precisa reportar a causa específica da
  falha (`:wrong_session`, `:out_of_order`, `:broken_link`) em vez de um
  booleano único.
  """

  alias Hermex.Core.{ChunkRecord, Encoding, SessionHeader}

  @doc "`prev_hash` do bloco 0: hash do cabeçalho de sessão codificado."
  @spec genesis_prev_hash(SessionHeader.t()) :: <<_::256>>
  def genesis_prev_hash(%SessionHeader{} = header) do
    Encoding.sha256(SessionHeader.encode(header))
  end

  @doc "Hash de um registro codificado, usado como `prev_hash` do próximo bloco."
  @spec record_hash(ChunkRecord.t()) :: <<_::256>>
  def record_hash(%ChunkRecord{} = record) do
    Encoding.sha256(ChunkRecord.encode(record))
  end

  @doc "Constrói o registro de um bloco a partir do áudio bruto e do `prev_hash`."
  @spec build(<<_::128>>, non_neg_integer(), non_neg_integer(), binary(), <<_::256>>) ::
          ChunkRecord.t()
  def build(session_id, index, captured_at_us, audio, prev_hash) do
    %ChunkRecord{
      session_id: session_id,
      index: index,
      captured_at_us: captured_at_us,
      audio_hash: Encoding.sha256(audio),
      prev_hash: prev_hash
    }
  end

  @doc "Verdadeiro se `record` encadeia corretamente a partir de `prev_record`."
  @spec link_ok?(ChunkRecord.t(), ChunkRecord.t()) :: boolean()
  def link_ok?(%ChunkRecord{} = prev_record, %ChunkRecord{} = record) do
    record.prev_hash == record_hash(prev_record)
  end
end
