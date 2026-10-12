defmodule Hermex.Adapters.Store.FsTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Hermex.Adapters.Signer.Unsigned
  alias Hermex.Adapters.Store.Fs
  alias Hermex.Core.{Chain, Seal, SessionHeader, Signed}

  @chunk_bytes 8

  test "roundtrip: o que foi escrito é lido de volta como structs", %{tmp_dir: tmp} do
    session = write_session(tmp, 3)

    assert {:ok, read} = Fs.read_session(session.dir)

    assert read.header == session.signed_header
    assert read.records == session.signed_records
    assert read.seal == session.signed_seal
    assert read.audio_chunks == session.audio_chunks
    assert read.extra_audio_bytes == 0
  end

  test "audio.raw é a concatenação exata dos blocos", %{tmp_dir: tmp} do
    session = write_session(tmp, 4)

    audio = File.read!(Path.join(session.dir, "audio.raw"))

    assert audio == Enum.join(session.audio_chunks)
    assert byte_size(audio) == 4 * @chunk_bytes
  end

  test "o manifesto tem uma linha por peça, na ordem de gravação", %{tmp_dir: tmp} do
    session = write_session(tmp, 2)

    kinds =
      Path.join(session.dir, "manifest.jsonl")
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(&(Jason.decode!(&1) |> Map.fetch!("kind")))

    assert kinds == ["header", "chunk", "chunk", "seal"]
  end

  test "sessão sem selo (crash) é lida com seal: nil", %{tmp_dir: tmp} do
    session = write_session(tmp, 2, seal?: false)

    assert {:ok, read} = Fs.read_session(session.dir)
    assert read.seal == nil
    assert length(read.records) == 2
  end

  test "áudio apensado é contado em extra_audio_bytes", %{tmp_dir: tmp} do
    session = write_session(tmp, 2)

    File.write!(Path.join(session.dir, "audio.raw"), "lixo apensado", [:append])

    assert {:ok, read} = Fs.read_session(session.dir)
    assert read.extra_audio_bytes == byte_size("lixo apensado")
    assert read.audio_chunks == session.audio_chunks
  end

  test "áudio truncado devolve os bytes que existem, sem falhar a leitura", %{tmp_dir: tmp} do
    session = write_session(tmp, 3)
    full = File.read!(Path.join(session.dir, "audio.raw"))
    File.write!(Path.join(session.dir, "audio.raw"), binary_part(full, 0, @chunk_bytes * 2 + 3))

    assert {:ok, read} = Fs.read_session(session.dir)
    assert [a, b, c] = read.audio_chunks
    assert byte_size(a) == @chunk_bytes
    assert byte_size(b) == @chunk_bytes
    assert byte_size(c) == 3
    assert read.extra_audio_bytes == 0
  end

  test "manifesto sem cabeçalho é rejeitado", %{tmp_dir: tmp} do
    dir = Path.join(tmp, "quebrada")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "manifest.jsonl"), "")
    File.write!(Path.join(dir, "audio.raw"), "")

    assert {:error, :missing_header} = Fs.read_session(dir)
  end

  test "linha de manifesto corrompida é rejeitada", %{tmp_dir: tmp} do
    session = write_session(tmp, 1)
    path = Path.join(session.dir, "manifest.jsonl")
    File.write!(path, "isso nao e json\n", [:append])

    assert {:error, _reason} = Fs.read_session(session.dir)
  end

  test "payload com base64 inválido é rejeitado", %{tmp_dir: tmp} do
    session = write_session(tmp, 1)
    path = Path.join(session.dir, "manifest.jsonl")
    line = Jason.encode!(%{"kind" => "chunk", "payload" => "!!!", "signature" => ""})
    File.write!(path, line <> "\n", [:append])

    assert {:error, :malformed_base64} = Fs.read_session(session.dir)
  end

  defp write_session(tmp, n, opts \\ []) do
    key = Unsigned.new()
    session_id = :crypto.strong_rand_bytes(16)
    header = header(session_id)

    {:ok, handle} = Fs.open(session_id, root: tmp)
    signed_header = sign(key, header)
    :ok = Fs.put_header(handle, signed_header)

    {signed_records, audio_chunks, last_hash} =
      Enum.reduce(0..(n - 1)//1, {[], [], Chain.genesis_prev_hash(header)}, fn i,
                                                                               {recs, auds,
                                                                                prev_hash} ->
        audio = :binary.copy(<<i>>, @chunk_bytes)
        record = Chain.build(session_id, i, i, audio, prev_hash)
        signed = sign(key, record)
        :ok = Fs.put_chunk(handle, signed, audio)
        {recs ++ [signed], auds ++ [audio], Chain.record_hash(record)}
      end)

    signed_seal =
      if Keyword.get(opts, :seal?, true) do
        seal = %Seal{
          session_id: session_id,
          total_chunks: n,
          last_record_hash: last_hash,
          sealed_at_us: 1
        }

        signed = sign(key, seal)
        :ok = Fs.put_seal(handle, signed)
        signed
      end

    :ok = Fs.close(handle)

    %{
      dir: Fs.session_dir(tmp, session_id),
      signed_header: signed_header,
      signed_records: signed_records,
      audio_chunks: audio_chunks,
      signed_seal: signed_seal
    }
  end

  defp sign(key, payload) do
    %Signed{payload: payload, signature: Unsigned.sign(key, Signed.message(payload))}
  end

  defp header(session_id) do
    %SessionHeader{
      session_id: session_id,
      alg_id: "unsigned",
      public_key: <<>>,
      sample_rate: 8,
      channels: 1,
      bits_per_sample: 16,
      samples_per_chunk: div(@chunk_bytes, 2),
      started_at_us: 0
    }
  end
end
