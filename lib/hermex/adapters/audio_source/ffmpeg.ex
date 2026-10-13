defmodule Hermex.Adapters.AudioSource.Ffmpeg do
  @moduledoc """
  Captura do microfone via ffmpeg num `Port`, entregando PCM bruto
  (`s16le` por padrão) ao processo que abriu.

  Equivalente a:

      ffmpeg -f pulse -i default -ac 1 -ar 16000 -f s16le -

  O formato pedido aqui tem que ser o mesmo declarado no cabeçalho de
  sessão — quem garante isso é o `Hermex.Recorder`, que deriva os dois
  das mesmas opções.

  O microfone é limitado pelo clock do hardware, então chega áudio em
  tempo real. Fontes sintéticas ou de arquivo (`-f lavfi`, um WAV) não
  são: o ffmpeg as gera o mais rápido possível e inunda o recorder
  (medido: ~25 mil blocos de 2s em 5s de relógio). Para essas, passe
  `extra_args: ["-re"]`, que lê a entrada na taxa nativa.
  """

  @behaviour Hermex.Ports.AudioSource

  @impl true
  def open(opts) do
    case System.find_executable("ffmpeg") do
      nil ->
        {:error, :ffmpeg_not_found}

      executable ->
        port =
          Port.open({:spawn_executable, executable}, [
            :binary,
            :stream,
            :exit_status,
            args: args(opts)
          ])

        {:ok, port}
    end
  end

  @impl true
  def close(port) do
    # O ffmpeg sai limpo ao receber "q" na entrada padrão. Fechar o Port
    # direto arranca o cano debaixo dele e enche o terminal de "Broken
    # pipe" — barulho que faz uma gravação normal parecer um erro.
    if Port.info(port) do
      Port.command(port, "q")
      await_exit(port, 500)
      if Port.info(port), do: Port.close(port)
    end

    :ok
  end

  defp await_exit(port, timeout) do
    receive do
      {^port, {:exit_status, _status}} -> :ok
      {^port, {:data, _bytes}} -> await_exit(port, timeout)
    after
      timeout -> :timeout
    end
  end

  @impl true
  def handle_message(port, {port, {:data, bytes}}), do: {:audio, bytes}
  def handle_message(port, {port, {:exit_status, _status}}), do: :eof
  def handle_message(_port, _message), do: :ignore

  defp args(opts) do
    sample_rate = Keyword.get(opts, :sample_rate, 16_000)
    channels = Keyword.get(opts, :channels, 1)
    input_format = Keyword.get(opts, :input_format, "pulse")
    device = Keyword.get(opts, :device, "default")

    [
      "-hide_banner",
      "-loglevel",
      "error"
    ] ++
      Keyword.get(opts, :extra_args, []) ++
      [
        "-f",
        input_format,
        "-i",
        device,
        "-ac",
        to_string(channels),
        "-ar",
        to_string(sample_rate),
        "-f",
        sample_format(Keyword.get(opts, :bits_per_sample, 16)),
        "-"
      ]
  end

  defp sample_format(8), do: "u8"
  defp sample_format(16), do: "s16le"
  defp sample_format(24), do: "s24le"
  defp sample_format(32), do: "s32le"
end
