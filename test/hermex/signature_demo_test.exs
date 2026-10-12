defmodule Hermex.SignatureDemoTest do
  @moduledoc """
  O ponto central do projeto: um atacante que edita um bloco e recalcula
  a cadeia de hashes inteira a partir dali (para que os elos continuem
  internamente consistentes) passa despercebido no modo `Unsigned` — a
  cadeia por si só não prova nada — e é detectado em todo modo assinado,
  porque recalcular hashes não produz uma assinatura válida sem a chave
  privada.
  """

  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Hermex.Adapters.Signer.{Composite, Ed25519File, MlDsa65, Unsigned}
  alias Hermex.Core.{Chain, SessionHeader, Signed}

  @chunks 5
  @tamper_index 2

  test "Unsigned: a reescrita passa despercebida" do
    header = header()
    key = Unsigned.new()

    original = sign_all(Unsigned, key, chain(header, &original_audio/1))
    forged = tampered_but_resigned(original, header)

    assert verify_all(Unsigned, Unsigned.public_key(key), forged)
  end

  test "Ed25519File: a reescrita é detectada", %{tmp_dir: tmp} do
    header = header()
    key = Ed25519File.load_or_generate(Path.join(tmp, "ed25519.key"))

    original = sign_all(Ed25519File, key, chain(header, &original_audio/1))
    forged = tampered_but_resigned(original, header)

    refute verify_all(Ed25519File, Ed25519File.public_key(key), forged)
  end

  test "MlDsa65: a reescrita é detectada", %{tmp_dir: tmp} do
    header = header()
    key = MlDsa65.load_or_generate(Path.join(tmp, "mldsa65.key"))

    original = sign_all(MlDsa65, key, chain(header, &original_audio/1))
    forged = tampered_but_resigned(original, header)

    refute verify_all(MlDsa65, MlDsa65.public_key(key), forged)
  end

  test "Composite: a reescrita é detectada", %{tmp_dir: tmp} do
    header = header()

    key =
      Composite.load_or_generate(Path.join(tmp, "ed25519.key"), Path.join(tmp, "mldsa65.key"))

    original = sign_all(Composite, key, chain(header, &original_audio/1))
    forged = tampered_but_resigned(original, header)

    refute verify_all(Composite, Composite.public_key(key), forged)
  end

  defp original_audio(i), do: "áudio original #{i}"
  defp forged_audio(@tamper_index), do: "áudio forjado pelo atacante"
  defp forged_audio(i), do: original_audio(i)

  defp chain(header, audio_fun) do
    genesis = Chain.genesis_prev_hash(header)

    {_prev_hash, records} =
      Enum.reduce(0..(@chunks - 1), {genesis, []}, fn i, {prev_hash, acc} ->
        record = Chain.build(header.session_id, i, i, audio_fun.(i), prev_hash)
        {Chain.record_hash(record), [record | acc]}
      end)

    Enum.reverse(records)
  end

  defp sign_all(signer, key, records) do
    Enum.map(records, fn record ->
      %Signed{payload: record, signature: signer.sign(key, Signed.message(record))}
    end)
  end

  defp verify_all(signer, public_key, signed_records) do
    Enum.all?(signed_records, fn %Signed{payload: record, signature: sig} ->
      signer.verify(public_key, Signed.message(record), sig)
    end)
  end

  # O atacante reescreve o áudio do bloco @tamper_index e recalcula a
  # cadeia inteira a partir dali, mas reaproveita as assinaturas
  # originais — não tem a chave privada para gerar novas.
  defp tampered_but_resigned(original_signed, header) do
    tampered_records = chain(header, &forged_audio/1)

    original_signed
    |> Enum.zip(tampered_records)
    |> Enum.map(fn {%Signed{signature: old_signature}, tampered_record} ->
      %Signed{payload: tampered_record, signature: old_signature}
    end)
  end

  defp header do
    %SessionHeader{
      session_id: :crypto.strong_rand_bytes(16),
      alg_id: "test",
      public_key: <<>>,
      sample_rate: 16_000,
      channels: 1,
      bits_per_sample: 16,
      samples_per_chunk: 32_000,
      started_at_us: 0
    }
  end
end
