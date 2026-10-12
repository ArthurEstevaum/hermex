defmodule Hermex.Ports.AudioSource do
  @moduledoc """
  Efeito de capturar áudio bruto (PCM), entregue de forma assíncrona ao
  processo que chamou `open/1`.

  A fonte empurra bytes como mensagens de processo, cujo formato é
  específico do adapter (um `Port` do ffmpeg manda `{port, {:data, _}}`,
  um fake de teste manda o que quiser). `handle_message/2` traduz essas
  mensagens no vocabulário do `Hermex.Core.RecorderState`, de forma que o
  `Hermex.Recorder` não precise conhecer nenhum adapter.
  """

  @typedoc "Identificador opaco da fonte aberta, específico de cada adapter."
  @type handle :: term()

  @doc """
  Abre a fonte e começa a entregar áudio ao processo chamador.

  Opções de formato que todo adapter entende: `:sample_rate`,
  `:channels`, `:bits_per_sample`.
  """
  @callback open(opts :: keyword()) :: {:ok, handle()} | {:error, term()}

  @doc "Fecha a fonte e libera o recurso subjacente."
  @callback close(handle()) :: :ok

  @doc """
  Traduz uma mensagem recebida pelo processo dono em um evento de áudio.

  `:ignore` é para mensagens que não vêm desta fonte — o dono do processo
  pode receber outras coisas.
  """
  @callback handle_message(handle(), message :: term()) ::
              {:audio, binary()} | :eof | :ignore
end
