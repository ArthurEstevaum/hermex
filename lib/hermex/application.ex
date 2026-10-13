defmodule Hermex.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {DynamicSupervisor, name: Hermex.RecorderSupervisor, strategy: :one_for_one}
    ]

    {:ok, pid} = Supervisor.start_link(children, strategy: :one_for_one, name: Hermex.Supervisor)

    if standalone?(), do: run_cli_and_halt()

    {:ok, pid}
  end

  # O launcher do Burrito define `__BURRITO` e repassa os argumentos do
  # usuário como "plain arguments" do erl. Ler os dois direto evita
  # depender do burrito em tempo de execução — ele é dependência só de
  # build, e arrastá-lo para o release traria req/finch/mint sem motivo.
  defp standalone?, do: System.get_env("__BURRITO") == "1"

  # Num binário standalone não existe `main/1`: a aplicação é o programa.
  # A árvore de supervisão já subiu acima, então a CLI roda aqui mesmo e
  # derruba a VM no fim.
  @spec run_cli_and_halt() :: no_return()
  defp run_cli_and_halt do
    :init.get_plain_arguments()
    |> Enum.map(&to_string/1)
    |> Hermex.CLI.run()

    System.halt(0)
  end
end
