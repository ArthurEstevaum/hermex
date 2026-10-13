defmodule Hermex.Adapters.Signer.Ed25519File do
  @moduledoc """
  Assinador Ed25519 com par de chaves persistido em arquivo.

  Ed25519 é determinístico e sem efeitos — poderia morar no core. Fica
  atrás deste adapter porque a Fase 3 troca a implementação por uma
  chamada de hardware (TPM/StrongBox); ver CLAUDE.md.
  """

  @behaviour Hermex.Ports.Signer

  alias Hermex.Adapters.Signer.KeyFile

  @type key :: {public :: <<_::256>>, private :: <<_::256>>}

  @impl true
  def alg_id, do: "ed25519"

  @doc "Carrega o par de chaves de `path`, ou gera um novo e grava nele."
  @spec load_or_generate(Path.t()) :: key()
  def load_or_generate(path) do
    KeyFile.load_or_generate(path, fn -> generate() end)
  end

  @doc "Gera um par efêmero, sem tocar no disco (usado pela demonstração de ataques)."
  @spec generate() :: key()
  def generate, do: :crypto.generate_key(:eddsa, :ed25519)

  @impl true
  def public_key({public, _private}), do: public

  @impl true
  def sign({_public, private}, message) do
    :crypto.sign(:eddsa, :none, message, [private, :ed25519])
  end

  @impl true
  def verify(public, message, signature) do
    :crypto.verify(:eddsa, :none, message, signature, [public, :ed25519])
  end
end
