defmodule Hermex.Core.VerifierTest do
  use ExUnit.Case, async: true
  use ExUnitProperties
  @moduletag :tmp_dir

  alias Hermex.Adapters.Signer.{Ed25519File, Unsigned}
  alias Hermex.Core.{Chain, Seal, SessionHeader, Signed, Verifier}

  describe "sessão válida" do
    test "cabeçalho, todos os blocos e o selo válidos", %{tmp_dir: tmp} do
      key = key(tmp)
      s = build_session(Ed25519File, key, 5)

      report =
        Verifier.verify_session(
          s.signed_header,
          s.signed_records,
          s.audio_chunks,
          s.signed_seal,
          Ed25519File
        )

      assert report.header_valid?
      assert report.session_status == :sealed
      assert Enum.all?(report.blocks, fn {_index, status} -> status == :ok end)
    end

    property "todo trecho contíguo de uma sessão válida é aceito", %{tmp_dir: tmp} do
      key = key(tmp)
      public_key = Ed25519File.public_key(key)

      check all(
              n <- StreamData.integer(1..10),
              i <- StreamData.integer(0..(n - 1)),
              j <- StreamData.integer(i..(n - 1))
            ) do
        s = build_session(Ed25519File, key, n)

        clip_records = Enum.slice(s.signed_records, i..j)
        clip_audio = Enum.slice(s.audio_chunks, i..j)

        report =
          Verifier.verify_clip(
            public_key,
            s.header.session_id,
            clip_records,
            clip_audio,
            Ed25519File
          )

        assert Enum.all?(report.blocks, fn {_index, status} -> status == :ok end)
      end
    end
  end

  describe "selo" do
    property "sem selo a sessão é :unsealed, mas os blocos continuam válidos", %{tmp_dir: tmp} do
      key = key(tmp)

      check all(n <- StreamData.integer(0..10)) do
        s = build_session(Ed25519File, key, n)

        report =
          Verifier.verify_session(
            s.signed_header,
            s.signed_records,
            s.audio_chunks,
            nil,
            Ed25519File
          )

        assert report.session_status == :unsealed
        assert Enum.all?(report.blocks, fn {_index, status} -> status == :ok end)
      end
    end

    property "com selo, remover blocos do final é detectado como :truncated", %{tmp_dir: tmp} do
      key = key(tmp)

      check all(
              n <- StreamData.integer(2..8),
              keep <- StreamData.integer(0..(n - 2))
            ) do
        s = build_session(Ed25519File, key, n)

        records = Enum.take(s.signed_records, keep)
        audio = Enum.take(s.audio_chunks, keep)

        report =
          Verifier.verify_session(s.signed_header, records, audio, s.signed_seal, Ed25519File)

        assert report.session_status == :truncated
      end
    end

    test "selo com assinatura inválida é :seal_mismatch", %{tmp_dir: tmp} do
      key = key(tmp)
      s = build_session(Ed25519File, key, 3)

      forged_seal = %{s.signed_seal | signature: :crypto.strong_rand_bytes(64)}

      report =
        Verifier.verify_session(
          s.signed_header,
          s.signed_records,
          s.audio_chunks,
          forged_seal,
          Ed25519File
        )

      assert report.session_status == :seal_mismatch
    end
  end

  describe "detecção de adulteração" do
    property "mutar o áudio de um bloco é detectado como :audio_mismatch", %{tmp_dir: tmp} do
      key = key(tmp)

      check all(
              n <- StreamData.integer(1..8),
              target <- StreamData.integer(0..(n - 1))
            ) do
        s = build_session(Ed25519File, key, n)
        tampered_audio = List.update_at(s.audio_chunks, target, &(&1 <> "!"))

        report =
          Verifier.verify_session(
            s.signed_header,
            s.signed_records,
            tampered_audio,
            nil,
            Ed25519File
          )

        assert {^target, :audio_mismatch} = Enum.at(report.blocks, target)
      end
    end

    test "adulterar um campo do registro quebra a assinatura", %{tmp_dir: tmp} do
      key = key(tmp)
      s = build_session(Ed25519File, key, 3)

      [first | rest] = s.signed_records

      tampered = %{
        first
        | payload: %{first.payload | captured_at_us: first.payload.captured_at_us + 1}
      }

      report =
        Verifier.verify_session(
          s.signed_header,
          [tampered | rest],
          s.audio_chunks,
          nil,
          Ed25519File
        )

      assert {_index, :bad_signature} = hd(report.blocks)
    end

    property "remover um bloco do meio é detectado (nunca como :ok)", %{tmp_dir: tmp} do
      key = key(tmp)

      check all(
              n <- StreamData.integer(2..8),
              removed <- StreamData.integer(0..(n - 2))
            ) do
        s = build_session(Ed25519File, key, n)

        records = List.delete_at(s.signed_records, removed)
        audio = List.delete_at(s.audio_chunks, removed)

        report =
          Verifier.verify_session(s.signed_header, records, audio, nil, Ed25519File)

        assert {_index, :out_of_order} = Enum.at(report.blocks, removed)
      end
    end

    property "trocar dois blocos adjacentes de posição é detectado", %{tmp_dir: tmp} do
      key = key(tmp)

      check all(
              n <- StreamData.integer(3..8),
              pos <- StreamData.integer(0..(n - 2))
            ) do
        s = build_session(Ed25519File, key, n)

        records = swap(s.signed_records, pos, pos + 1)
        audio = swap(s.audio_chunks, pos, pos + 1)

        report =
          Verifier.verify_session(s.signed_header, records, audio, nil, Ed25519File)

        refute Enum.all?(report.blocks, fn {_index, status} -> status == :ok end)
      end
    end
  end

  describe "ataque de downgrade" do
    test "verificar com Unsigned uma sessão ed25519 falha no cabeçalho", %{tmp_dir: tmp} do
      key = key(tmp)
      s = build_session(Ed25519File, key, 2)

      report =
        Verifier.verify_session(s.signed_header, s.signed_records, s.audio_chunks, nil, Unsigned)

      refute report.header_valid?
    end
  end

  describe "verify_clip" do
    test "chave pública errada rejeita todos os blocos", %{tmp_dir: tmp} do
      key = key(tmp, "a")
      other_key = key(tmp, "b")
      s = build_session(Ed25519File, key, 3)

      report =
        Verifier.verify_clip(
          Ed25519File.public_key(other_key),
          s.header.session_id,
          s.signed_records,
          s.audio_chunks,
          Ed25519File
        )

      assert Enum.all?(report.blocks, fn {_index, status} -> status == :bad_signature end)
    end

    test "session_id errado rejeita todos os blocos", %{tmp_dir: tmp} do
      key = key(tmp)
      s = build_session(Ed25519File, key, 3)
      wrong_session_id = :crypto.strong_rand_bytes(16)

      report =
        Verifier.verify_clip(
          Ed25519File.public_key(key),
          wrong_session_id,
          s.signed_records,
          s.audio_chunks,
          Ed25519File
        )

      assert Enum.all?(report.blocks, fn {_index, status} -> status == :wrong_session end)
    end
  end

  defp key(tmp, name \\ "key"), do: Ed25519File.load_or_generate(Path.join(tmp, name))

  defp build_session(signer, key, n) do
    public_key = signer.public_key(key)
    session_id = :crypto.strong_rand_bytes(16)

    header = %SessionHeader{
      session_id: session_id,
      alg_id: signer.alg_id(),
      public_key: public_key,
      sample_rate: 16_000,
      channels: 1,
      bits_per_sample: 16,
      samples_per_chunk: 32_000,
      started_at_us: 0
    }

    genesis = Chain.genesis_prev_hash(header)

    {records, audio_chunks} =
      Enum.reduce(0..(n - 1)//1, {genesis, [], []}, fn i, {prev_hash, recs, auds} ->
        audio = "audio #{i}"
        record = Chain.build(session_id, i, i, audio, prev_hash)
        {Chain.record_hash(record), [record | recs], [audio | auds]}
      end)
      |> then(fn {_prev_hash, recs, auds} -> {Enum.reverse(recs), Enum.reverse(auds)} end)

    last_hash = if records == [], do: genesis, else: Chain.record_hash(List.last(records))

    seal = %Seal{
      session_id: session_id,
      total_chunks: n,
      last_record_hash: last_hash,
      sealed_at_us: n
    }

    %{
      header: header,
      signed_header: sign(signer, key, header),
      signed_records: Enum.map(records, &sign(signer, key, &1)),
      audio_chunks: audio_chunks,
      signed_seal: sign(signer, key, seal)
    }
  end

  defp sign(signer, key, payload) do
    %Signed{payload: payload, signature: signer.sign(key, Signed.message(payload))}
  end

  defp swap(list, i, j) do
    a = Enum.at(list, i)
    b = Enum.at(list, j)
    list |> List.replace_at(i, b) |> List.replace_at(j, a)
  end
end
