defmodule Hermex.Support.FakeAudioSource do
  @moduledoc """
  Fonte de áudio controlada pelo teste: em vez de um microfone, o teste
  empurra bytes mandando mensagens direto para o processo do recorder.

  Escrito à mão em vez de Mox porque esta fonte é *push-based* — o que
  importa não é "quantas vezes chamaram", é entregar bytes no tempo que o
  teste quiser.
  """

  @behaviour Hermex.Ports.AudioSource

  @impl true
  def open(opts), do: {:ok, Keyword.fetch!(opts, :ref)}

  @impl true
  def close(_ref), do: :ok

  @impl true
  def handle_message(ref, {:fake_audio, ref, bytes}), do: {:audio, bytes}
  def handle_message(ref, {:fake_eof, ref}), do: :eof
  def handle_message(_ref, _message), do: :ignore

  @doc "Empurra áudio para um recorder."
  def push(recorder, ref, bytes), do: send(recorder, {:fake_audio, ref, bytes})

  @doc "Sinaliza fim da fonte (equivalente ao ffmpeg morrer)."
  def eof(recorder, ref), do: send(recorder, {:fake_eof, ref})
end
