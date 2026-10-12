defmodule Hermex.Adapters.Clock.System do
  @moduledoc "Relógio do sistema operacional."

  @behaviour Hermex.Ports.Clock

  @impl true
  def now_us, do: System.os_time(:microsecond)
end
