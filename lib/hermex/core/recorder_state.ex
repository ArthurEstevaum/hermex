defmodule Hermex.Core.RecorderState do
  @moduledoc """
  Reducer puro da gravação: `(estado, evento, agora) -> {estado, [comando]}`.

  Os comandos são **dados**, não efeitos — quem interpreta é o
  `Hermex.Recorder`, que é só um GenServer magro. É por isso que toda a
  lógica de fatiar, encadear e selar pode ser testada sem processo, sem
  microfone e sem disco.

  O tempo entra como argumento (`now_us`), nunca via `DateTime.utc_now/0`.
  Um único evento `{:audio, bytes}` pode completar vários blocos de uma
  vez; todos recebem o mesmo `now_us`, o que é honesto porque o timestamp
  é autodeclarado de qualquer forma.

  O rabo parcial (bytes que não completam um bloco) **nunca** vira
  registro nem é gravado: isso mantém a invariante
  `byte_size(audio.raw) == total_chunks * chunk_bytes`, que o verificador
  usa para detectar áudio apensado.
  """

  alias Hermex.Core.{Chain, Chunker, ChunkRecord, Seal, SessionHeader}

  @enforce_keys [:session_id, :chunker, :prev_hash]
  defstruct @enforce_keys ++ [next_index: 0, stopped?: false]

  @type t :: %__MODULE__{
          session_id: <<_::128>>,
          chunker: Chunker.t(),
          prev_hash: <<_::256>>,
          next_index: non_neg_integer(),
          stopped?: boolean()
        }

  @type event :: {:audio, binary()} | :stop

  @type command ::
          {:sign_and_store, ChunkRecord.t(), audio :: binary()}
          | {:seal, Seal.t()}

  @doc """
  Estado inicial a partir do cabeçalho já fixado pelo shell.

  O cabeçalho não é criado aqui porque depende de tempo, de aleatoriedade
  e da chave pública do assinador — tudo efeito. O reducer só cuida do
  encadeamento a partir dele.
  """
  @spec new(SessionHeader.t()) :: t()
  def new(%SessionHeader{} = header) do
    %__MODULE__{
      session_id: header.session_id,
      chunker: Chunker.new(SessionHeader.chunk_bytes(header)),
      prev_hash: Chain.genesis_prev_hash(header)
    }
  end

  @doc """
  Aplica um evento. Depois de `:stop`, todo evento é ignorado sem gerar
  comando — isso impede selar duas vezes e descarta áudio que chegue
  atrasado.
  """
  @spec handle(t(), event(), non_neg_integer()) :: {t(), [command()]}
  def handle(%__MODULE__{stopped?: true} = state, _event, _now_us), do: {state, []}

  def handle(%__MODULE__{} = state, {:audio, bytes}, now_us) do
    {chunker, chunks} = Chunker.push(state.chunker, bytes)

    {state, commands} =
      Enum.reduce(chunks, {%{state | chunker: chunker}, []}, fn audio, {state, commands} ->
        record =
          Chain.build(state.session_id, state.next_index, now_us, audio, state.prev_hash)

        state = %{
          state
          | next_index: state.next_index + 1,
            prev_hash: Chain.record_hash(record)
        }

        {state, [{:sign_and_store, record, audio} | commands]}
      end)

    {state, Enum.reverse(commands)}
  end

  def handle(%__MODULE__{} = state, :stop, now_us) do
    seal = %Seal{
      session_id: state.session_id,
      total_chunks: state.next_index,
      last_record_hash: state.prev_hash,
      sealed_at_us: now_us
    }

    {%{state | stopped?: true}, [{:seal, seal}]}
  end
end
