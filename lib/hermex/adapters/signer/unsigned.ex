defmodule Hermex.Adapters.Signer.Unsigned do
  @moduledoc """
  Assinador que não assina: o modo só-hash do experimento comparativo.

  Mesmo pipeline dos adapters assinados — `sign/2` devolve `<<>>`,
  `verify/3` sempre aceita. Existe para demonstrar, com exatamente o
  mesmo código, o que a assinatura de fato compra: ver
  `Hermex.SignatureDemoTest`.
  """

  @behaviour Hermex.Ports.Signer

  @impl true
  def alg_id, do: "unsigned"

  @doc "Não há chave; existe só para uniformizar a API com os outros adapters."
  @spec new() :: :no_key
  def new, do: :no_key

  @impl true
  def public_key(:no_key), do: <<>>

  @impl true
  def sign(:no_key, _message), do: <<>>

  @impl true
  def verify(_public_key, _message, _signature), do: true
end
