defmodule Hermex.RecorderTest do
  @moduledoc """
  End-to-end do shell: grava com uma fonte de áudio falsa, lê a sessão de
  volta do disco e passa no verificador. Nenhum microfone envolvido.
  """

  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Hermex.Adapters.Signer.Ed25519File
  alias Hermex.Adapters.Store.Fs
  alias Hermex.Core.Verifier
  alias Hermex.Recorder
  alias Hermex.Support.{FakeAudioSource, FixedClock}

  @chunk_bytes 64_000

  test "gravar, ler do disco e verificar: sessão válida e selada", %{tmp_dir: tmp} do
    {recorder, ref, key} = start_recorder(tmp)

    FakeAudioSource.push(recorder, ref, :binary.copy(<<1>>, @chunk_bytes * 2))
    FakeAudioSource.push(recorder, ref, :binary.copy(<<2>>, @chunk_bytes))

    assert {:ok, %{session_id: session_id, total_chunks: 3}} = Recorder.stop(recorder)

    {:ok, session} = Fs.read_session(Fs.session_dir(sessions_root(tmp), session_id))

    report =
      Verifier.verify_session(
        session.header,
        session.records,
        session.audio_chunks,
        session.seal,
        Ed25519File
      )

    assert report.header_valid?
    assert report.session_status == :sealed
    assert Enum.all?(report.blocks, fn {_index, status} -> status == :ok end)
    assert session.extra_audio_bytes == 0
    assert Ed25519File.public_key(key) == session.header.payload.public_key
  end

  test "o cabeçalho declara os parâmetros pedidos à fonte", %{tmp_dir: tmp} do
    {recorder, _ref, _key} = start_recorder(tmp, sample_rate: 8_000, chunk_seconds: 1)

    assert {:ok, %{session_id: session_id}} = Recorder.stop(recorder)

    {:ok, session} = Fs.read_session(Fs.session_dir(sessions_root(tmp), session_id))
    header = session.header.payload

    assert header.sample_rate == 8_000
    assert header.samples_per_chunk == 8_000
    assert header.started_at_us == FixedClock.value()
  end

  test "áudio que não completa um bloco não é gravado", %{tmp_dir: tmp} do
    {recorder, ref, _key} = start_recorder(tmp)

    FakeAudioSource.push(recorder, ref, :binary.copy(<<3>>, @chunk_bytes - 1))

    assert {:ok, %{session_id: session_id, total_chunks: 0}} = Recorder.stop(recorder)

    dir = Fs.session_dir(sessions_root(tmp), session_id)
    assert File.read!(Path.join(dir, "audio.raw")) == <<>>

    {:ok, session} = Fs.read_session(dir)
    assert session.records == []
    assert session.seal != nil
  end

  test "fonte que termina sozinha (eof) sela e para o processo", %{tmp_dir: tmp} do
    {recorder, ref, _key} = start_recorder(tmp)
    monitor = Process.monitor(recorder)

    FakeAudioSource.push(recorder, ref, :binary.copy(<<4>>, @chunk_bytes))
    FakeAudioSource.eof(recorder, ref)

    assert_receive {:DOWN, ^monitor, :process, ^recorder, :normal}

    [dir] = Path.wildcard(Path.join(sessions_root(tmp), "*"))
    {:ok, session} = Fs.read_session(dir)

    report =
      Verifier.verify_session(
        session.header,
        session.records,
        session.audio_chunks,
        session.seal,
        Ed25519File
      )

    assert report.session_status == :sealed
    assert length(session.records) == 1
  end

  test "gravação interrompida sem selo é verificada como :unsealed", %{tmp_dir: tmp} do
    Process.flag(:trap_exit, true)
    {recorder, ref, _key} = start_recorder(tmp)
    monitor = Process.monitor(recorder)

    FakeAudioSource.push(recorder, ref, :binary.copy(<<5>>, @chunk_bytes))
    # Espera o bloco ser gravado antes de matar o processo, para simular
    # um crash no meio da gravação em vez de uma corrida.
    :sys.get_state(recorder)
    Process.exit(recorder, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^recorder, :killed}

    [dir] = Path.wildcard(Path.join(sessions_root(tmp), "*"))
    {:ok, session} = Fs.read_session(dir)

    report =
      Verifier.verify_session(
        session.header,
        session.records,
        session.audio_chunks,
        session.seal,
        Ed25519File
      )

    assert report.session_status == :unsealed
    assert report.header_valid?
    assert Enum.all?(report.blocks, fn {_index, status} -> status == :ok end)
  end

  defp sessions_root(tmp), do: Path.join(tmp, "sessions")

  defp start_recorder(tmp, extra_opts \\ []) do
    key = Ed25519File.load_or_generate(Path.join(tmp, "signer.key"))
    ref = make_ref()

    opts =
      Keyword.merge(
        [
          signer: Ed25519File,
          signer_key: key,
          clock: FixedClock,
          store: Fs,
          store_opts: [root: sessions_root(tmp)],
          audio_source: FakeAudioSource,
          audio_source_opts: [ref: ref]
        ],
        extra_opts
      )

    {:ok, recorder} = Recorder.start_link(opts)
    {recorder, ref, key}
  end
end
