defmodule Hermex.CLI do
  @moduledoc """
  Entrada da linha de comando: `record`, `verify`, `clip` e `attack`.

  A escolha do assinador para verificar vem de `--alg`, nunca do
  `alg_id` lido do arquivo — ver `Hermex.Core.Verifier`. Sem `--alg` a
  CLI usa o que o arquivo declara e **avisa** que fez isso.
  """

  alias Hermex.Adapters.AudioSource.Ffmpeg
  alias Hermex.Adapters.Signer.{Composite, Ed25519File, MlDsa65, Unsigned}
  alias Hermex.Adapters.Store.Fs
  alias Hermex.CLI.{Attack, Render}
  alias Hermex.Core.{LevelMeter, Report, Verifier, Wav}

  @signers %{
    "ed25519" => Ed25519File,
    "mldsa65" => MlDsa65,
    "composite" => Composite,
    "ed25519+mldsa65" => Composite,
    "unsigned" => Unsigned
  }

  @usage """
  hermex — gravação de áudio assinada e verificável

    hermex record [--out DIR] [--key PATH] [--alg ALG] [--seconds N] [--device D]
                  [--rate HZ] [--chunk-seconds N] [--input-format FMT]
        Grava do microfone até ENTER (ou até --seconds).
        --input-format troca a fonte do ffmpeg (ex.: lavfi para um tom de teste);
        fontes que não são o microfone são lidas na taxa nativa (-re).

    hermex verify DIR [--alg ALG] [--pubkey HEX]
        Verifica uma sessão inteira.

    hermex clip DIR --from I --to J [--alg ALG] [--out FILE]
        Verifica os blocos I..J sem precisar do resto da sessão.
        --out grava o PCM cru: exatamente os bytes que foram verificados.

    hermex export DIR [--out FILE] [--from I --to J] [--alg ALG] [--force]
        Verifica e exporta como WAV, pronto para ouvir. Recusa exportar
        sessão adulterada, a menos que --force.

    hermex attack
        Roda os cenários de adulteração nos dois modos.

  ALG: ed25519 (padrão) | mldsa65 | composite | unsigned
  """

  @doc """
  Entrada do escript, que precisa subir a aplicação antes de rodar.

  O binário do Burrito não passa por aqui: lá a aplicação já está
  subindo, e `Application.ensure_all_started/1` de dentro do próprio
  `start/2` travaria. Esse caminho chama `run/1` direto.
  """
  @spec main([String.t()]) :: :ok
  def main(argv) do
    {:ok, _apps} = Application.ensure_all_started(:hermex)
    run(argv)
  end

  @spec run([String.t()]) :: :ok
  def run(argv) do
    # O stdout é o relatório; log vai para stderr. Sem isso, um relatório
    # canalizado para `head` ainda suja a tela com o Logger reclamando do
    # cano fechado.
    :logger.update_handler_config(:default, :config, %{type: :standard_error})

    case argv do
      ["record" | rest] -> record(rest)
      ["verify" | rest] -> verify(rest)
      ["clip" | rest] -> clip(rest)
      ["export" | rest] -> export(rest)
      ["attack" | _rest] -> attack()
      _ -> IO.puts(@usage)
    end
  rescue
    error in ErlangError ->
      # `hermex verify ... | head` fecha a saída no meio da escrita. Sair
      # quieto, como qualquer ferramenta de linha de comando faz com
      # SIGPIPE, em vez de despejar um stack trace do Erlang.
      if error.original == :terminated,
        do: System.halt(0),
        else: reraise(error, __STACKTRACE__)
  end

  defp record(argv) do
    {opts, _rest} =
      OptionParser.parse!(argv,
        strict: [
          out: :string,
          key: :string,
          alg: :string,
          seconds: :integer,
          device: :string,
          rate: :integer,
          chunk_seconds: :integer,
          input_format: :string
        ]
      )

    case signer_from(Keyword.get(opts, :alg, "ed25519")) do
      {:error, message} ->
        abort(message)

      {:ok, signer} ->
        record_with(signer, opts)
    end
  end

  defp record_with(signer, opts) do
    root = Keyword.get(opts, :out, "sessions")
    key = load_key(signer, Keyword.get(opts, :key, "hermex"))
    rate = Keyword.get(opts, :rate, 16_000)
    chunk_seconds = Keyword.get(opts, :chunk_seconds, 2)

    recorder =
      case Hermex.Recorder.start_link(
             signer: signer,
             signer_key: key,
             store: Fs,
             store_opts: [root: root],
             audio_source: Ffmpeg,
             audio_source_opts: audio_opts(opts),
             sample_rate: rate,
             chunk_seconds: chunk_seconds,
             subscriber: self()
           ) do
        {:ok, recorder} -> recorder
        {:error, reason} -> abort(reason)
      end

    receive do
      {:hermex_session, %{session_id: session_id}} ->
        dir = Fs.session_dir(root, session_id)

        IO.puts(
          "gravando em #{dir} (#{signer.alg_id()}, blocos de #{chunk_seconds}s) — ENTER para parar"
        )

        monitor = Process.monitor(recorder)
        owner = self()
        spawn_link(fn -> send(owner, wait_for_stop(Keyword.get(opts, :seconds))) end)

        case loop(chunk_seconds, monitor) do
          :stopped ->
            {:ok, %{total_chunks: total}} = Hermex.Recorder.stop(recorder)
            IO.puts("\n#{total} blocos em #{dir}")

          :source_ended ->
            IO.puts(
              "\na fonte de áudio terminou antes do pedido de parada; a sessão foi selada em #{dir}"
            )
        end
    end
  end

  defp loop(chunk_seconds, monitor) do
    receive do
      {:hermex_chunk, chunk} ->
        level = LevelMeter.rms(chunk.audio, 16)
        Render.recording_chunk(chunk.index, level, (chunk.index + 1) * chunk_seconds * 1.0)
        loop(chunk_seconds, monitor)

      :hermex_stop ->
        :stopped

      {:DOWN, ^monitor, :process, _pid, _reason} ->
        :source_ended
    end
  end

  # Só o microfone chega em tempo real. Qualquer outra fonte (um arquivo,
  # o gerador do lavfi) o ffmpeg despeja o mais rápido possível e inunda
  # o recorder, então pede-se a taxa nativa com -re.
  defp audio_opts(opts) do
    input_format = Keyword.get(opts, :input_format, "pulse")
    extra_args = if input_format == "pulse", do: [], else: ["-re"]

    [
      device: Keyword.get(opts, :device, "default"),
      input_format: input_format,
      extra_args: extra_args
    ]
  end

  defp wait_for_stop(nil) do
    IO.gets("")
    :hermex_stop
  end

  defp wait_for_stop(seconds) do
    Process.sleep(seconds * 1_000)
    :hermex_stop
  end

  defp verify(argv) do
    {opts, rest} = OptionParser.parse!(argv, strict: [alg: :string, pubkey: :string])

    with {:ok, dir} <- fetch_dir(rest),
         {:ok, session} <- Fs.read_session(dir),
         {:ok, signer} <- signer_from(Keyword.get(opts, :alg) || session.header.payload.alg_id),
         :ok <- check_pinned_pubkey(opts, session.header.payload) do
      report =
        Verifier.verify_session(
          session.header,
          session.records,
          session.audio_chunks,
          session.seal,
          signer
        )

      Render.verify_report(report, session, pinned_alg?: Keyword.has_key?(opts, :alg))
    else
      {:error, reason} -> abort(reason)
    end
  end

  defp clip(argv) do
    {opts, rest} =
      OptionParser.parse!(argv,
        strict: [from: :integer, to: :integer, alg: :string, out: :string]
      )

    with {:ok, dir} <- fetch_dir(rest),
         {:ok, from} <- fetch_bound(opts, :from),
         {:ok, to} <- fetch_bound(opts, :to),
         {:ok, session} <- Fs.read_session(dir),
         {:ok, signer} <- signer_from(Keyword.get(opts, :alg) || session.header.payload.alg_id),
         {:ok, records, audio} <- slice(session, from, to) do
      report =
        Verifier.verify_clip(
          session.header.payload.public_key,
          session.header.payload.session_id,
          records,
          audio,
          signer
        )

      Render.clip_report(report, from..to)
      write_clip(Keyword.get(opts, :out), audio)
    else
      {:error, reason} -> abort(reason)
    end
  end

  defp export(argv) do
    {opts, rest} =
      OptionParser.parse!(argv,
        strict: [out: :string, from: :integer, to: :integer, alg: :string, force: :boolean]
      )

    with {:ok, dir} <- fetch_dir(rest),
         {:ok, session} <- Fs.read_session(dir),
         {:ok, signer} <- signer_from(Keyword.get(opts, :alg) || session.header.payload.alg_id),
         {:ok, range} <- fetch_range(opts, session),
         {:ok, audio} <- export_audio(session, signer, range, opts) do
      header = session.header.payload
      path = Keyword.get(opts, :out) || default_wav_name(header.session_id, range)

      format = Map.take(header, [:sample_rate, :channels, :bits_per_sample])

      case check_wav_size(audio) do
        :ok ->
          File.write!(path, Wav.encode(audio, format))

          IO.puts(
            "\n#{path} — #{header.sample_rate} Hz, #{header.channels} canal(is), " <>
              "#{header.bits_per_sample} bits"
          )

        {:error, reason} ->
          abort(reason)
      end
    else
      {:error, reason} -> abort(reason)
    end
  end

  # Verifica antes de exportar: entregar áudio de uma sessão adulterada
  # sem dizer nada seria o oposto do que esta ferramenta existe para
  # fazer.
  defp export_audio(session, signer, range, opts) do
    with {:ok, records, audio} <- select(session, range) do
      report = verify_selection(session, signer, records, audio, range)
      render_export_report(report, session, range, opts)

      cond do
        records == [] ->
          {:error, "a sessão não tem nenhum bloco para exportar"}

        Report.no_findings?(report) ->
          {:ok, audio}

        Keyword.get(opts, :force, false) ->
          IO.puts("\nexportando mesmo assim por causa de --force")
          {:ok, audio}

        true ->
          {:error, "a verificação acusou adulteração; use --force para exportar assim mesmo"}
      end
    end
  end

  defp select(session, nil), do: {:ok, session.records, session.audio_chunks}
  defp select(session, from..to//_), do: slice(session, from, to)

  defp verify_selection(session, signer, _records, _audio, nil) do
    Verifier.verify_session(
      session.header,
      session.records,
      session.audio_chunks,
      session.seal,
      signer
    )
  end

  defp verify_selection(session, signer, records, audio, _range) do
    header = session.header.payload
    Verifier.verify_clip(header.public_key, header.session_id, records, audio, signer)
  end

  defp render_export_report(report, session, nil, opts) do
    Render.verify_report(report, session, pinned_alg?: Keyword.has_key?(opts, :alg))
  end

  defp render_export_report(report, _session, range, _opts) do
    Render.clip_report(report, range)
  end

  defp fetch_range(opts, session) do
    case {Keyword.get(opts, :from), Keyword.get(opts, :to)} do
      {nil, nil} -> {:ok, nil}
      {from, nil} -> {:ok, from..(length(session.records) - 1)}
      {nil, to} -> {:ok, 0..to}
      {from, to} -> {:ok, from..to}
    end
  end

  defp default_wav_name(session_id, nil), do: "#{Base.encode16(session_id, case: :lower)}.wav"

  defp default_wav_name(session_id, from..to//_),
    do: "#{Base.encode16(session_id, case: :lower)}_#{from}-#{to}.wav"

  defp check_wav_size(audio) do
    size = IO.iodata_length(audio)

    if size > Wav.max_data_size() do
      {:error, "áudio de #{size} bytes passa do limite de 4 GiB do formato WAV"}
    else
      :ok
    end
  end

  defp attack do
    IO.puts("""
    Cada cenário adultera uma sessão válida e roda o verificador nos dois modos.
    O atacante nunca tem a chave privada — é só isso que separa os dois.
    """)

    Attack.run() |> Render.attack_results()
  end

  defp slice(session, from, to) when from <= to do
    records = Enum.slice(session.records, from..to)

    if records == [] do
      {:error, "intervalo #{from}..#{to} está fora da sessão (#{length(session.records)} blocos)"}
    else
      {:ok, records, Enum.slice(session.audio_chunks, from..to)}
    end
  end

  defp slice(_session, from, to), do: {:error, "intervalo inválido: #{from}..#{to}"}

  defp write_clip(nil, _audio), do: :ok

  defp write_clip(path, audio) do
    File.write!(path, audio)
    IO.puts("\náudio do trecho em #{path} (#{byte_size(IO.iodata_to_binary(audio))} bytes)")
  end

  defp check_pinned_pubkey(opts, header) do
    case Keyword.get(opts, :pubkey) do
      nil ->
        :ok

      pinned ->
        if String.downcase(pinned) == Base.encode16(header.public_key, case: :lower) do
          :ok
        else
          {:error, "a chave pública do arquivo não é a que foi fixada em --pubkey"}
        end
    end
  end

  defp fetch_dir([dir | _rest]), do: {:ok, dir}
  defp fetch_dir([]), do: {:error, "faltou o diretório da sessão"}

  defp fetch_bound(opts, key) do
    case Keyword.get(opts, key) do
      nil -> {:error, "faltou --#{key}"}
      value when value >= 0 -> {:ok, value}
      _negative -> {:error, "--#{key} não pode ser negativo"}
    end
  end

  defp signer_from(alg) do
    case Map.fetch(@signers, alg) do
      {:ok, signer} -> {:ok, signer}
      :error -> {:error, "algoritmo desconhecido: #{alg}"}
    end
  end

  defp load_key(Unsigned, _path), do: Unsigned.new()

  defp load_key(Composite, path),
    do: Composite.load_or_generate(key_path(path, "ed25519"), key_path(path, "mldsa65"))

  defp load_key(signer, path), do: signer.load_or_generate(key_path(path, signer.alg_id()))

  # Arquivos de chave sempre terminam em .key, para que uma única regra
  # do .gitignore cubra qualquer algoritmo, presente ou futuro.
  defp key_path(path, alg_id), do: "#{path}.#{alg_id}.key"

  @spec abort(term()) :: no_return()
  defp abort(reason) do
    IO.puts(:stderr, "erro: #{inspect_reason(reason)}")
    System.halt(1)
  end

  defp inspect_reason(reason) when is_binary(reason), do: reason

  defp inspect_reason(:ffmpeg_not_found),
    do: "ffmpeg não encontrado no PATH — é ele que captura o áudio"

  defp inspect_reason(:enoent), do: "arquivo ou diretório não encontrado"
  defp inspect_reason(:eacces), do: "permissão negada"
  defp inspect_reason(reason), do: inspect(reason)
end
