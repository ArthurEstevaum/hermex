defmodule Hermex.CLI.Attack do
  @moduledoc """
  Cenários de adulteração rodados nos dois modos — só-hash (`Unsigned`) e
  assinado — para mostrar exatamente o que cada um pega.

  Os dois cenários que importam são os últimos: reescrever um bloco e
  recalcular a cadeia inteira (só a assinatura pega) e apagar o fim da
  sessão sem selo (ninguém pega, e é para isso que o selo existe).
  """

  alias Hermex.Adapters.Signer.{Ed25519File, Unsigned}
  alias Hermex.Core.{Chain, Report, Seal, SessionHeader, Signed, Verifier}

  @chunks 5

  @type outcome :: :detected | :undetected

  @type result :: %{
          scenario: atom(),
          name: String.t(),
          explanation: String.t(),
          unsigned: outcome(),
          signed: outcome(),
          unsigned_report: Report.t(),
          signed_report: Report.t()
        }

  @scenarios [
    {:mutate_byte, "Mutar um byte do áudio de um bloco",
     "O hash do áudio não bate mais com o que o registro declara."},
    {:remove_block, "Remover um bloco do meio",
     "Os índices deixam de ser consecutivos, o elo seguinte quebra e a conta do selo não fecha."},
    {:swap_blocks, "Trocar dois blocos de lugar", "A cadeia de hashes não fecha na nova ordem."},
    {:rewrite_chain, "Reescrever um bloco e recalcular a cadeia e o selo",
     "Tudo volta a ficar consistente, porque recalcular hash não exige segredo nenhum. Só a assinatura denuncia — e é o único cenário que o modo só-hash não pega."},
    {:truncate_sealed, "Apagar os últimos blocos e refazer o selo",
     "Sem assinatura, o selo é uma alegação que qualquer um reescreve; assinado, ele é o que prova onde a sessão terminava."},
    {:truncate_unsealed, "Apagar os últimos blocos (sessão sem selo)",
     "Nada detecta: sem selo não há nada que ateste onde a sessão terminava."}
  ]

  @doc "Roda todos os cenários nos dois modos."
  @spec run() :: [result()]
  def run do
    Enum.map(@scenarios, fn {scenario, name, explanation} ->
      unsigned_report = run_scenario(scenario, Unsigned, Unsigned.new())
      signed_report = run_scenario(scenario, Ed25519File, Ed25519File.generate())

      %{
        scenario: scenario,
        name: name,
        explanation: explanation,
        unsigned: outcome(unsigned_report),
        signed: outcome(signed_report),
        unsigned_report: unsigned_report,
        signed_report: signed_report
      }
    end)
  end

  @doc """
  O que conta como detecção nesta demonstração.

  `:unsealed` **não** conta: uma sessão sem selo é um estado legítimo
  (um crash, por exemplo), reportado honestamente como tal — não é uma
  acusação de adulteração. É justamente por isso que o cenário
  `truncate_unsealed` passa despercebido nos dois modos.
  """
  @spec outcome(Report.t()) :: outcome()
  def outcome(%Report{} = report) do
    broken? =
      report.header_valid? == false or
        Enum.any?(report.blocks, fn {_index, status} -> status != :ok end) or
        report.session_status in [:seal_mismatch, :truncated]

    if broken?, do: :detected, else: :undetected
  end

  defp run_scenario(scenario, signer, key) do
    session = build_session(signer, key)
    {records, audio, seal} = tamper(scenario, session, signer, key)

    Verifier.verify_session(session.signed_header, records, audio, seal, signer)
  end

  defp tamper(:mutate_byte, session, _signer, _key) do
    audio =
      List.update_at(session.audio_chunks, 2, fn <<first, rest::binary>> ->
        <<Bitwise.bxor(first, 0xFF), rest::binary>>
      end)

    {session.signed_records, audio, session.signed_seal}
  end

  defp tamper(:remove_block, session, _signer, _key) do
    {List.delete_at(session.signed_records, 2), List.delete_at(session.audio_chunks, 2),
     session.signed_seal}
  end

  defp tamper(:swap_blocks, session, _signer, _key) do
    {swap(session.signed_records, 1, 2), swap(session.audio_chunks, 1, 2), session.signed_seal}
  end

  # O atacante reescreve o bloco 2 e recalcula tudo que é calculável: os
  # elos a partir dali e o selo. O que ele não consegue é assinar, então
  # reaproveita as assinaturas originais sobre o conteúdo novo. É aí que
  # os dois modos se separam.
  defp tamper(:rewrite_chain, session, _signer, _key) do
    audio = List.update_at(session.audio_chunks, 2, fn _ -> forged_audio() end)
    records = rebuild_chain(session.header, audio)

    signed_records =
      session.signed_records
      |> Enum.zip(records)
      |> Enum.map(fn {%Signed{signature: signature}, record} ->
        %Signed{payload: record, signature: signature}
      end)

    {signed_records, audio, reseal(session, records)}
  end

  defp tamper(:truncate_sealed, session, _signer, _key) do
    records = Enum.take(session.signed_records, 3)
    audio = Enum.take(session.audio_chunks, 3)

    {records, audio, reseal(session, Enum.map(records, & &1.payload))}
  end

  defp tamper(:truncate_unsealed, session, _signer, _key) do
    {Enum.take(session.signed_records, 3), Enum.take(session.audio_chunks, 3), nil}
  end

  defp build_session(signer, key) do
    session_id = :crypto.strong_rand_bytes(16)

    header = %SessionHeader{
      session_id: session_id,
      alg_id: signer.alg_id(),
      public_key: signer.public_key(key),
      sample_rate: 16_000,
      channels: 1,
      bits_per_sample: 16,
      samples_per_chunk: 8,
      started_at_us: 0
    }

    audio_chunks = Enum.map(0..(@chunks - 1), &:binary.copy(<<&1>>, 16))
    records = rebuild_chain(header, audio_chunks)
    last_hash = Chain.record_hash(List.last(records))

    seal = %Seal{
      session_id: session_id,
      total_chunks: @chunks,
      last_record_hash: last_hash,
      sealed_at_us: 0
    }

    %{
      header: header,
      signed_header: sign(signer, key, header),
      signed_records: Enum.map(records, &sign(signer, key, &1)),
      audio_chunks: audio_chunks,
      signed_seal: sign(signer, key, seal)
    }
  end

  # O selo refeito pelo atacante: conteúdo coerente com os blocos que
  # ele deixou, mas carregando a assinatura original — a única que ele
  # tem.
  defp reseal(session, records) do
    seal = %Seal{
      session_id: session.header.session_id,
      total_chunks: length(records),
      last_record_hash: last_record_hash(session.header, records),
      sealed_at_us: 0
    }

    %Signed{payload: seal, signature: session.signed_seal.signature}
  end

  defp last_record_hash(header, []), do: Chain.genesis_prev_hash(header)
  defp last_record_hash(_header, records), do: Chain.record_hash(List.last(records))

  defp rebuild_chain(header, audio_chunks) do
    audio_chunks
    |> Enum.with_index()
    |> Enum.map_reduce(Chain.genesis_prev_hash(header), fn {audio, index}, prev_hash ->
      record = Chain.build(header.session_id, index, index, audio, prev_hash)
      {record, Chain.record_hash(record)}
    end)
    |> elem(0)
  end

  defp sign(signer, key, payload) do
    %Signed{payload: payload, signature: signer.sign(key, Signed.message(payload))}
  end

  defp forged_audio, do: :binary.copy(<<0xAA>>, 16)

  defp swap(list, i, j) do
    a = Enum.at(list, i)
    b = Enum.at(list, j)
    list |> List.replace_at(i, b) |> List.replace_at(j, a)
  end
end
