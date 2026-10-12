defmodule Hermex.Ports.Store do
  @moduledoc """
  Efeito de persistir uma sessão: o cabeçalho, cada bloco (registro
  assinado + áudio bruto) e o selo final.

  A escrita é append a cada bloco, nunca um despejo no final: uma sessão
  interrompida por crash tem que sobreviver com tudo que já foi gravado,
  e ser verificada depois como `:unsealed`.
  """

  @typedoc "Identificador opaco da sessão aberta, específico de cada adapter."
  @type handle :: term()

  @callback open(session_id :: binary(), opts :: keyword()) :: {:ok, handle()} | {:error, term()}

  @callback put_header(handle(), Hermex.Core.Signed.t()) :: :ok
  @callback put_chunk(handle(), Hermex.Core.Signed.t(), audio :: binary()) :: :ok
  @callback put_seal(handle(), Hermex.Core.Signed.t()) :: :ok

  @callback close(handle()) :: :ok
end
