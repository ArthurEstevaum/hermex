defmodule Hermex.Adapters.Store.Fs do
  @moduledoc """
  Sessão em disco: `<root>/<session_id em hex>/` com `audio.raw` (PCM
  bruto, concatenado) e `manifest.jsonl` (uma linha JSON por peça
  assinada, campos binários em base64).

  O JSON é só envelope de transporte: a verdade é sempre a codificação
  binária canônica do core, carregada em `payload`. Ler o manifesto
  decodifica essas bases64 de volta para structs via `decode/1` de cada
  tipo — uma vez só, na fronteira, como manda o "parse, don't validate".

  Escreve append a cada bloco, para que uma gravação interrompida por
  crash sobreviva com tudo que já foi gravado.
  """

  @behaviour Hermex.Ports.Store

  alias Hermex.Core.{ChunkRecord, Seal, SessionHeader, Signed}

  @type handle :: %{dir: Path.t(), manifest: :file.io_device(), audio: :file.io_device()}

  @type session :: %{
          header: Signed.t(),
          records: [Signed.t()],
          audio_chunks: [binary()],
          seal: Signed.t() | nil,
          extra_audio_bytes: non_neg_integer()
        }

  @doc "Diretório de uma sessão. Público porque a CLI precisa mostrá-lo."
  @spec session_dir(Path.t(), binary()) :: Path.t()
  def session_dir(root, session_id) do
    Path.join(root, Base.encode16(session_id, case: :lower))
  end

  @impl true
  def open(session_id, opts) do
    dir = session_dir(Keyword.get(opts, :root, "sessions"), session_id)

    with :ok <- File.mkdir_p(dir),
         {:ok, manifest} <- File.open(Path.join(dir, "manifest.jsonl"), [:write, :binary]),
         {:ok, audio} <- File.open(Path.join(dir, "audio.raw"), [:write, :binary]) do
      {:ok, %{dir: dir, manifest: manifest, audio: audio}}
    end
  end

  @impl true
  def put_header(handle, %Signed{} = signed_header), do: append(handle, signed_header)

  @impl true
  def put_chunk(handle, %Signed{} = signed_record, audio) do
    :ok = IO.binwrite(handle.audio, audio)
    append(handle, signed_record)
  end

  @impl true
  def put_seal(handle, %Signed{} = signed_seal), do: append(handle, signed_seal)

  @impl true
  def close(handle) do
    :ok = File.close(handle.manifest)
    :ok = File.close(handle.audio)
    :ok
  end

  @doc """
  Lê uma sessão de `dir` no formato que `Hermex.Core.Verifier.verify_session/5`
  consome.

  O áudio é fatiado em `chunk_bytes` por registro. Se `audio.raw` for
  menor do que o manifesto exige, os blocos afetados recebem o que
  existe (e o verificador os reporta como `:audio_mismatch`, em vez de a
  leitura inteira falhar). Bytes sobrando no fim — áudio apensado que
  nenhum registro cobre — são contados em `:extra_audio_bytes`.
  """
  @spec read_session(Path.t()) :: {:ok, session()} | {:error, term()}
  def read_session(dir) do
    with {:ok, manifest} <- File.read(Path.join(dir, "manifest.jsonl")),
         {:ok, audio} <- File.read(Path.join(dir, "audio.raw")),
         {:ok, entries} <- decode_manifest(manifest),
         {:ok, header, records, seal} <- split_entries(entries) do
      chunk_bytes = SessionHeader.chunk_bytes(header.payload)
      covered = length(records) * chunk_bytes

      {:ok,
       %{
         header: header,
         records: records,
         audio_chunks: slice_audio(audio, length(records), chunk_bytes),
         seal: seal,
         extra_audio_bytes: max(byte_size(audio) - covered, 0)
       }}
    end
  end

  defp append(handle, %Signed{payload: payload, signature: signature}) do
    {kind, encoded} = encode_payload(payload)

    line =
      Jason.encode!(%{
        "kind" => kind,
        "payload" => Base.encode64(encoded),
        "signature" => Base.encode64(signature)
      })

    IO.binwrite(handle.manifest, [line, "\n"])
  end

  defp encode_payload(%SessionHeader{} = header), do: {"header", SessionHeader.encode(header)}
  defp encode_payload(%ChunkRecord{} = record), do: {"chunk", ChunkRecord.encode(record)}
  defp encode_payload(%Seal{} = seal), do: {"seal", Seal.encode(seal)}

  defp decode_manifest(manifest) do
    manifest
    |> String.split("\n", trim: true)
    |> Enum.reduce_while({:ok, []}, fn line, {:ok, acc} ->
      case decode_line(line) do
        {:ok, entry} -> {:cont, {:ok, [entry | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp decode_line(line) do
    with {:ok, %{"kind" => kind, "payload" => payload_b64, "signature" => signature_b64}} <-
           Jason.decode(line),
         {:ok, encoded} <- Base.decode64(payload_b64),
         {:ok, signature} <- Base.decode64(signature_b64),
         {:ok, payload} <- decode_payload(kind, encoded) do
      {:ok, %Signed{payload: payload, signature: signature}}
    else
      {:ok, _incomplete_json} -> {:error, :malformed_manifest_line}
      :error -> {:error, :malformed_base64}
      {:error, reason} -> {:error, reason}
    end
  end

  defp decode_payload("header", encoded), do: SessionHeader.decode(encoded)
  defp decode_payload("chunk", encoded), do: ChunkRecord.decode(encoded)
  defp decode_payload("seal", encoded), do: Seal.decode(encoded)
  defp decode_payload(_kind, _encoded), do: {:error, :unknown_kind}

  defp split_entries([%Signed{payload: %SessionHeader{}} = header | rest]) do
    {records, trailing} = Enum.split_with(rest, &match?(%Signed{payload: %ChunkRecord{}}, &1))

    case trailing do
      [] -> {:ok, header, records, nil}
      [%Signed{payload: %Seal{}} = seal] -> {:ok, header, records, seal}
      _ -> {:error, :malformed_manifest}
    end
  end

  defp split_entries(_entries), do: {:error, :missing_header}

  defp slice_audio(audio, count, chunk_bytes) do
    Enum.map(0..(count - 1)//1, fn index ->
      offset = index * chunk_bytes
      available = max(byte_size(audio) - offset, 0)
      binary_part(audio, min(offset, byte_size(audio)), min(chunk_bytes, available))
    end)
  end
end
