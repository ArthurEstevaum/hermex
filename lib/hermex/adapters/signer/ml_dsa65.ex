defmodule Hermex.Adapters.Signer.MlDsa65 do
  @moduledoc """
  Assinador ML-DSA-65 (FIPS 204), pós-quântico. Par de chaves persistido
  em arquivo, como o `Ed25519File`.

  Exige OTP 28.1+ compilado contra OpenSSL 3.5+ — ver seção Ambiente do
  CLAUDE.md. Chave pública: 1952 bytes; assinatura: 3309 bytes.
  """

  @behaviour Hermex.Ports.Signer

  alias Hermex.Adapters.Signer.KeyFile

  @type key :: {public :: binary(), private :: binary()}

  @impl true
  def alg_id, do: "mldsa65"

  @doc "Carrega o par de chaves de `path`, ou gera um novo e grava nele."
  @spec load_or_generate(Path.t()) :: key()
  def load_or_generate(path) do
    KeyFile.load_or_generate(path, fn -> :crypto.generate_key(:mldsa65, []) end)
  end

  @impl true
  def public_key({public, _private}), do: public

  @impl true
  def sign({_public, private}, message) do
    # A chave privada vai na forma documentada `{:seed | :expandedkey,
    # bytes}`. O OTP 28.5 aceita o binário cru, mas o 28.1 recusa com
    # "MLDSA key not 2-tuple" — só apareceu ao rodar o binário
    # standalone, que embute 28.1. `generate_key/2` devolve a chave
    # expandida (4032 bytes para ML-DSA-65), não a semente de 32.
    :crypto.sign(:mldsa65, :none, message, {:expandedkey, private})
  end

  @impl true
  def verify(public, message, signature) do
    :crypto.verify(:mldsa65, :none, message, signature, public)
  end
end
