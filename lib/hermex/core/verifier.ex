defmodule Hermex.Core.Verifier do
  @moduledoc """
  Toma um manifesto já decodificado (structs, não mapas soltos) e devolve
  um `Hermex.Core.Report`. Nunca um booleano.

  O `signer` (um módulo que implementa `Hermex.Ports.Signer`) é recebido
  como argumento — nunca escolhido a partir do `alg_id` do próprio
  arquivo. Se o verificador confiasse no `alg_id` lido do manifesto para
  decidir qual adapter usar, um atacante que trocasse `alg_id` por
  `"unsigned"` conseguiria fazer o verificador escolher o adapter que
  sempre aceita — exatamente o ataque de downgrade que esse campo existe
  para impedir. Por isso `header_valid?/3` compara `signer.alg_id()`
  (escolhido por quem está verificando, de fora do arquivo) com o
  `alg_id` do cabeçalho: eles têm que bater.
  """

  alias Hermex.Core.{Chain, Encoding, Report, Signed}

  @doc "Verifica uma sessão inteira: cabeçalho, cada registro e o selo (se houver)."
  @spec verify_session(Signed.t(), [Signed.t()], [binary()], Signed.t() | nil, module()) ::
          Report.t()
  def verify_session(signed_header, signed_records, audio_chunks, signed_seal, signer)
      when length(signed_records) == length(audio_chunks) do
    header = signed_header.payload
    header_valid? = header_valid?(header, signed_header.signature, signer)
    genesis_hash = Chain.genesis_prev_hash(header)

    blocks =
      verify_records(
        header.session_id,
        genesis_hash,
        0,
        header.public_key,
        signer,
        signed_records,
        audio_chunks
      )

    %Report{
      header_valid?: header_valid?,
      blocks: blocks,
      session_status: session_status(header, signed_records, signed_seal, signer)
    }
  end

  @doc """
  Verifica um trecho recortado (blocos i..j) sem precisar do resto da
  sessão: nem cabeçalho, nem selo, nem os outros blocos. `public_key` e
  `session_id` vêm de uma fonte já confiável fora do trecho em si (o
  cabeçalho assinado da sessão original, por exemplo) — nunca de dentro
  dele, pelo mesmo motivo do `alg_id` em `verify_session/5`.

  Como não há cabeçalho nem registro anterior disponíveis, o primeiro
  bloco do trecho não tem seu elo nem seu índice checados contra nada:
  só prova que, a partir dali, os blocos são uma fatia contígua e
  inalterada.
  """
  @spec verify_clip(binary(), <<_::128>>, [Signed.t()], [binary()], module()) :: Report.t()
  def verify_clip(public_key, session_id, signed_records, audio_chunks, signer)
      when length(signed_records) == length(audio_chunks) do
    blocks =
      verify_records(session_id, nil, nil, public_key, signer, signed_records, audio_chunks)

    %Report{header_valid?: nil, blocks: blocks, session_status: nil}
  end

  defp header_valid?(header, signature, signer) do
    signer.alg_id() == header.alg_id and
      signer.verify(header.public_key, Signed.message(header), signature)
  end

  defp verify_records(
         session_id,
         genesis_hash,
         expected_first_index,
         public_key,
         signer,
         signed_records,
         audio_chunks
       ) do
    context = %{
      session_id: session_id,
      genesis_hash: genesis_hash,
      expected_first_index: expected_first_index,
      public_key: public_key,
      signer: signer
    }

    signed_records
    |> Enum.zip(audio_chunks)
    |> Enum.with_index()
    |> Enum.map_reduce(nil, fn {{signed_record, audio}, position}, prev_record ->
      %Signed{payload: record, signature: signature} = signed_record
      status = block_status(record, audio, signature, position, prev_record, context)
      {{record.index, status}, record}
    end)
    |> elem(0)
  end

  defp block_status(record, audio, signature, position, prev_record, context) do
    cond do
      not context.signer.verify(context.public_key, Signed.message(record), signature) ->
        :bad_signature

      record.session_id != context.session_id ->
        :wrong_session

      out_of_order?(record, prev_record, position, context.expected_first_index) ->
        :out_of_order

      broken_link?(record, prev_record, position, context.genesis_hash) ->
        :broken_link

      Encoding.sha256(audio) != record.audio_hash ->
        :audio_mismatch

      true ->
        :ok
    end
  end

  defp out_of_order?(_record, _prev_record, 0, nil), do: false

  defp out_of_order?(record, _prev_record, 0, expected_first_index),
    do: record.index != expected_first_index

  defp out_of_order?(record, prev_record, _position, _expected_first_index),
    do: record.index != prev_record.index + 1

  defp broken_link?(_record, _prev_record, 0, nil), do: false
  defp broken_link?(record, _prev_record, 0, genesis_hash), do: record.prev_hash != genesis_hash

  defp broken_link?(record, prev_record, _position, _genesis_hash),
    do: not Chain.link_ok?(prev_record, record)

  defp session_status(_header, _signed_records, nil, _signer), do: :unsealed

  defp session_status(
         header,
         signed_records,
         %Signed{payload: seal, signature: seal_signature},
         signer
       ) do
    if signer.verify(header.public_key, Signed.message(seal), seal_signature) do
      if seal.total_chunks == length(signed_records) and
           seal.last_record_hash == last_record_hash(header, signed_records) do
        :sealed
      else
        :truncated
      end
    else
      :seal_mismatch
    end
  end

  defp last_record_hash(header, []), do: Chain.genesis_prev_hash(header)

  defp last_record_hash(_header, signed_records) do
    %Signed{payload: last_record} = List.last(signed_records)
    Chain.record_hash(last_record)
  end
end
