defmodule Hermex.Recorder do
  @moduledoc """
  GenServer dono da fonte de áudio. Deliberadamente magro: toda decisão
  está em `Hermex.Core.RecorderState`, e este processo só interpreta os
  comandos que o reducer devolve (assinar, gravar, selar).

  É `restart: :temporary` de propósito. Reiniciar uma gravação que caiu
  criaria uma sessão nova e silenciosa no lugar da que morreu; a sessão
  interrompida fica no disco sem selo e é reportada na verificação como
  `:unsealed` — que é exatamente para isso que esse status existe.
  """

  use GenServer, restart: :temporary

  alias Hermex.Core.{RecorderState, SessionHeader, Signed}

  @type option ::
          {:signer, module()}
          | {:signer_key, term()}
          | {:store, module()}
          | {:store_opts, keyword()}
          | {:audio_source, module()}
          | {:audio_source_opts, keyword()}
          | {:clock, module()}
          | {:subscriber, pid()}
          | {:sample_rate, pos_integer()}
          | {:channels, pos_integer()}
          | {:bits_per_sample, 8 | 16 | 24 | 32}
          | {:chunk_seconds, pos_integer()}

  @spec start_link([option()]) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @doc "Inicia um recorder sob o `DynamicSupervisor` da aplicação."
  @spec start_child([option()]) :: DynamicSupervisor.on_start_child()
  def start_child(opts) do
    DynamicSupervisor.start_child(Hermex.RecorderSupervisor, {__MODULE__, opts})
  end

  @doc """
  Encerra a gravação: sela a sessão, fecha a fonte e o store, e para o
  processo.
  """
  @spec stop(GenServer.server()) ::
          {:ok, %{session_id: binary(), total_chunks: non_neg_integer()}}
  def stop(recorder), do: GenServer.call(recorder, :stop)

  @typedoc """
  Notificação enviada ao `:subscriber` a cada bloco gravado, para a UI.

  Carrega o áudio bruto em vez de um nível já calculado: medir é decisão
  de apresentação, e o recorder não tem por que conhecer o medidor.
  """
  @type notification ::
          {:hermex_session, %{session_id: binary()}}
          | {:hermex_chunk,
             %{index: non_neg_integer(), audio: binary(), captured_at_us: integer()}}

  @impl true
  def init(opts) do
    signer = Keyword.fetch!(opts, :signer)
    signer_key = Keyword.fetch!(opts, :signer_key)
    store = Keyword.get(opts, :store, Hermex.Adapters.Store.Fs)
    audio_source = Keyword.get(opts, :audio_source, Hermex.Adapters.AudioSource.Ffmpeg)
    clock = Keyword.get(opts, :clock, Hermex.Adapters.Clock.System)

    session_id = :crypto.strong_rand_bytes(16)
    header = build_header(session_id, signer, signer_key, clock, opts)

    with {:ok, store_handle} <- store.open(session_id, Keyword.get(opts, :store_opts, [])),
         :ok <- store.put_header(store_handle, sign(signer, signer_key, header)),
         {:ok, source_handle} <- audio_source.open(audio_source_opts(header, opts)) do
      # Avisa o session_id já na partida: quem está na UI precisa saber
      # onde a sessão está sendo escrita antes do fim, e se a fonte de
      # áudio morrer no meio não há mais ninguém para perguntar.
      subscriber = Keyword.get(opts, :subscriber)
      if subscriber, do: send(subscriber, {:hermex_session, %{session_id: session_id}})

      {:ok,
       %{
         signer: signer,
         signer_key: signer_key,
         store: store,
         store_handle: store_handle,
         audio_source: audio_source,
         source_handle: source_handle,
         clock: clock,
         subscriber: subscriber,
         session_id: session_id,
         recorder_state: RecorderState.new(header)
       }}
    else
      {:error, reason} -> {:stop, reason}
    end
  end

  @impl true
  def handle_info(message, state) do
    case state.audio_source.handle_message(state.source_handle, message) do
      {:audio, bytes} -> {:noreply, apply_event(state, {:audio, bytes})}
      :eof -> {:stop, :normal, apply_event(state, :stop)}
      :ignore -> {:noreply, state}
    end
  end

  @impl true
  def handle_call(:stop, _from, state) do
    state = apply_event(state, :stop)
    :ok = state.audio_source.close(state.source_handle)
    :ok = state.store.close(state.store_handle)

    reply = %{
      session_id: state.session_id,
      total_chunks: state.recorder_state.next_index
    }

    {:stop, :normal, {:ok, reply}, state}
  end

  defp apply_event(state, event) do
    {recorder_state, commands} =
      RecorderState.handle(state.recorder_state, event, state.clock.now_us())

    Enum.reduce(commands, %{state | recorder_state: recorder_state}, &run_command(&1, &2))
  end

  defp run_command({:sign_and_store, record, audio}, state) do
    signed = sign(state.signer, state.signer_key, record)
    :ok = state.store.put_chunk(state.store_handle, signed, audio)

    notify(
      state,
      {:hermex_chunk, %{index: record.index, audio: audio, captured_at_us: record.captured_at_us}}
    )

    state
  end

  defp run_command({:seal, seal}, state) do
    signed = sign(state.signer, state.signer_key, seal)
    :ok = state.store.put_seal(state.store_handle, signed)
    state
  end

  defp notify(%{subscriber: nil}, _notification), do: :ok
  defp notify(%{subscriber: pid}, notification), do: send(pid, notification)

  defp sign(signer, signer_key, payload) do
    %Signed{payload: payload, signature: signer.sign(signer_key, Signed.message(payload))}
  end

  defp build_header(session_id, signer, signer_key, clock, opts) do
    sample_rate = Keyword.get(opts, :sample_rate, 16_000)
    channels = Keyword.get(opts, :channels, 1)
    chunk_seconds = Keyword.get(opts, :chunk_seconds, 2)

    %SessionHeader{
      session_id: session_id,
      alg_id: signer.alg_id(),
      public_key: signer.public_key(signer_key),
      sample_rate: sample_rate,
      channels: channels,
      bits_per_sample: Keyword.get(opts, :bits_per_sample, 16),
      samples_per_chunk: sample_rate * chunk_seconds,
      started_at_us: clock.now_us()
    }
  end

  # O formato pedido à fonte vem do cabeçalho já construído: se os dois
  # divergirem, o áudio gravado não corresponde ao que a sessão declara
  # (e assinou).
  defp audio_source_opts(header, opts) do
    Keyword.merge(
      [
        sample_rate: header.sample_rate,
        channels: header.channels,
        bits_per_sample: header.bits_per_sample
      ],
      Keyword.get(opts, :audio_source_opts, [])
    )
  end
end
