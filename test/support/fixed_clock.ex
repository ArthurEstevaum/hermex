defmodule Hermex.Support.FixedClock do
  @moduledoc "Relógio determinístico para testes."

  @behaviour Hermex.Ports.Clock

  @now_us 1_700_000_000_000_000

  @impl true
  def now_us, do: @now_us

  @doc "O valor fixo devolvido por `now_us/0`, para asserções."
  def value, do: @now_us
end
